#!/bin/bash
# ─────────────────────────────────────────────────────────────────────────────
# LinkUp server setup for Oracle Cloud "Always Free" (Ubuntu 22.04 / 24.04).
#
# How to use: when creating the VM, paste this whole file into
#   "Show advanced options → Management → Paste cloud-init script".
# The VM then sets itself up on first boot (about 5–10 minutes).
#
# What it does:
#   1. Adds 2 GB swap (the free AMD VM only has 1 GB RAM)
#   2. Installs Python, Git, Nginx, SQLite
#   3. Downloads LinkUp from GitHub into /opt/linkup
#   4. Runs the backend as a background service that restarts if it crashes
#   5. Puts Nginx in front on port 80 (handles uploads + live chat WebSockets)
#   6. Opens port 80 in the VM's own firewall
#   7. Backs up the database every night (keeps 14 days)
#   8. Checks GitHub every 5 minutes and auto-deploys new code (continuous deployment)
#
# Logs of this setup: /var/log/linkup-setup.log
# ─────────────────────────────────────────────────────────────────────────────
set -euxo pipefail
exec > >(tee -a /var/log/linkup-setup.log) 2>&1

# Private repo? Put a GitHub fine-grained token (read-only "Contents" on linkUP) here.
# Public repo? Leave it empty.
GITHUB_TOKEN=""
REPO="ayushsingh764199-star/linkUP"

APP_DIR=/opt/linkup
DATA_DIR=/var/lib/linkup
export DEBIAN_FRONTEND=noninteractive

# 1. Swap — gives the small VM breathing room when installing packages.
if [ ! -f /swapfile ]; then
  fallocate -l 2G /swapfile && chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile
  echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi

# 2. Packages.
apt-get update -y
apt-get install -y python3 python3-venv python3-pip git nginx sqlite3 iptables-persistent unattended-upgrades
# Install Ubuntu security patches automatically every day.
dpkg-reconfigure -f noninteractive unattended-upgrades

# 3. A dedicated user with no login shell runs the app (least privilege).
id linkup >/dev/null 2>&1 || useradd --system --home "$DATA_DIR" --shell /usr/sbin/nologin linkup
mkdir -p "$DATA_DIR/media" "$DATA_DIR/backups"

if [ -n "$GITHUB_TOKEN" ]; then
  URL="https://x-access-token:${GITHUB_TOKEN}@github.com/${REPO}.git"
else
  URL="https://github.com/${REPO}.git"
fi
if [ ! -d "$APP_DIR/.git" ]; then
  git clone --depth 1 "$URL" "$APP_DIR"
fi
python3 -m venv "$APP_DIR/backend/.venv"
"$APP_DIR/backend/.venv/bin/pip" install --upgrade pip
"$APP_DIR/backend/.venv/bin/pip" install -r "$APP_DIR/backend/requirements.txt"
# Web version (built by GitHub Actions into the web-build branch).
WEB_DIR=/opt/linkup-web
if [ ! -d "$WEB_DIR/.git" ]; then
  git clone --depth 1 --branch web-build "$URL" "$WEB_DIR" || mkdir -p "$WEB_DIR"
fi
chown -R linkup:linkup "$APP_DIR" "$DATA_DIR" "$WEB_DIR"

# Secrets live in a root-only file, never in GitHub.
if [ ! -f /etc/linkup.env ]; then
  cat > /etc/linkup.env <<EOF
SECRET_KEY=$(openssl rand -hex 32)
DATABASE_URL=sqlite:///${DATA_DIR}/linkup.db
MEDIA_DIR=${DATA_DIR}/media
EOF
  chmod 600 /etc/linkup.env
fi

# 4. The backend as a systemd service.
cat > /etc/systemd/system/linkup.service <<EOF
[Unit]
Description=LinkUp API
After=network-online.target
Wants=network-online.target

[Service]
User=linkup
Group=linkup
WorkingDirectory=${APP_DIR}/backend
EnvironmentFile=/etc/linkup.env
# One worker: live chat keeps connections in memory (Step 6 adds Redis to scale out).
ExecStart=${APP_DIR}/backend/.venv/bin/uvicorn app.main:app --host 127.0.0.1 --port 8000 --proxy-headers
Restart=always
RestartSec=3
NoNewPrivileges=true
ProtectSystem=full
PrivateTmp=true

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable --now linkup

# 5. Nginx reverse proxy on port 80.
cat > /etc/nginx/sites-available/linkup <<'EOF'
# ── Flood protection (per visitor IP) ──
# API: 20 requests/second steady, short bursts of 40 allowed.
limit_req_zone $binary_remote_addr zone=api:10m rate=20r/s;
# Login & sign-up: 10 per minute — enough for humans, useless for password-guessing bots.
limit_req_zone $binary_remote_addr zone=media:10m rate=100r/s;
limit_req_zone $binary_remote_addr zone=auth:10m rate=10r/m;
# At most 40 open connections per IP (stops one machine hogging the server).
limit_conn_zone $binary_remote_addr zone=perip:10m;

server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    client_max_body_size 110m;          # big enough for a 100 MB video
    server_tokens off;                  # don't advertise the Nginx version
    limit_conn perip 40;
    limit_req_status 429;
    limit_conn_status 429;
    client_body_timeout 30s;            # drop clients that send data painfully slowly
    client_header_timeout 15s;

    location ~ ^/auth/(login|signup)$ {   # only login/sign-up get the strict limit
        limit_req zone=auth burst=5 nodelay;
        proxy_pass http://127.0.0.1:8000;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }

    # Web version of the app (iPhones / any browser): http://<server>/app/
    location /app/ {
        alias /opt/linkup-web/;
        try_files $uri $uri/ /app/index.html;
    }

    # Photos: one album can load 50+ pictures at once, so they get a higher limit.
    location /media/ {
        limit_req zone=media burst=300 nodelay;
        proxy_pass http://127.0.0.1:8000;
    }

    location / {
        limit_req zone=api burst=40 nodelay;
        proxy_pass http://127.0.0.1:8000;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;     # WebSockets (live chat)
        proxy_set_header Connection "upgrade";
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_read_timeout 3600s;                   # keep chat sockets open
    }
}
EOF
ln -sf /etc/nginx/sites-available/linkup /etc/nginx/sites-enabled/linkup
rm -f /etc/nginx/sites-enabled/default
nginx -t && systemctl enable nginx && systemctl restart nginx

# 6. Oracle's Ubuntu images block everything except SSH in iptables. Open 80 and 443.
for PORT in 80 443; do
  iptables -C INPUT -p tcp --dport $PORT -j ACCEPT 2>/dev/null || iptables -I INPUT 5 -p tcp --dport $PORT -j ACCEPT
done
netfilter-persistent save

# 7. Nightly database backup at 03:00, keep 14 days.
cat > /usr/local/bin/linkup-backup <<EOF
#!/bin/bash
set -e
STAMP=\$(date +%F)
sqlite3 ${DATA_DIR}/linkup.db ".backup '${DATA_DIR}/backups/linkup-\$STAMP.db'"
find ${DATA_DIR}/backups -name 'linkup-*.db' -mtime +14 -delete
EOF
chmod +x /usr/local/bin/linkup-backup
echo "0 3 * * * root /usr/local/bin/linkup-backup" > /etc/cron.d/linkup-backup

# 8. Auto-deploy: every 5 minutes, if GitHub has new commits, pull + reinstall + restart.
cat > /usr/local/bin/linkup-update <<EOF
#!/bin/bash
set -e
cd ${APP_DIR}
sudo -u linkup git fetch --depth 1 origin main
if [ "\$(git rev-parse HEAD)" != "\$(git rev-parse origin/main)" ]; then
  sudo -u linkup git reset --hard origin/main
  sudo -u linkup ${APP_DIR}/backend/.venv/bin/pip install -q -r ${APP_DIR}/backend/requirements.txt
  systemctl restart linkup
  echo "\$(date) deployed \$(git rev-parse --short HEAD)" >> /var/log/linkup-deploys.log
fi
# Web version
if [ -d /opt/linkup-web/.git ]; then
  cd /opt/linkup-web && sudo -u linkup git fetch --depth 1 origin web-build && sudo -u linkup git reset --hard origin/web-build
else
  rm -rf /opt/linkup-web && git clone --depth 1 --branch web-build "\$(git -C ${APP_DIR} remote get-url origin)" /opt/linkup-web && chown -R linkup:linkup /opt/linkup-web || true
fi
EOF
chmod +x /usr/local/bin/linkup-update
git config --system --add safe.directory "$APP_DIR"
echo "*/5 * * * * root /usr/local/bin/linkup-update >> /var/log/linkup-update.log 2>&1" > /etc/cron.d/linkup-update

# Done — quick self-check.
sleep 3
curl -fsS http://127.0.0.1/health && echo " ← LinkUp is up"
