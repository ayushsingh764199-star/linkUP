# LinkUp backend image (syllabus: Docker).
# Build:  docker build -t linkup-backend backend
# Run:    docker run -p 8000:8000 -v linkup-data:/data linkup-backend
FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    LINKUP_ENV=production \
    PYTHONUNBUFFERED=1 \
    DATABASE_URL=sqlite:////data/linkup.db \
    MEDIA_DIR=/data/media

WORKDIR /app

# Install packages first so this layer is cached when only code changes.
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY app ./app

# Never run as root inside the container.
RUN useradd --system --uid 10001 linkup \
 && mkdir -p /data/media \
 && chown -R linkup /data
USER linkup

# The database and uploaded photos live here; mount a volume so they survive restarts.
VOLUME ["/data"]
EXPOSE 8000

HEALTHCHECK --interval=30s --timeout=5s --retries=3 \
  CMD python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health')"

# --proxy-headers: trust X-Forwarded-For from the Nginx container in front,
# so rate limits see the real visitor IP.
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000", "--proxy-headers", "--forwarded-allow-ips", "*"]
