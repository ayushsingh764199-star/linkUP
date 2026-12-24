#!/bin/bash
# Safe backup of LinkUp's database. Usage: backup.sh [database] [backup folder]
set -euo pipefail

DB="${1:-/srv/linkup/data/linkup.db}"
DEST="${2:-/var/backups/linkup}"
KEEP_DAYS=14

if [ ! -f "$DB" ]; then
  echo "Database not found: $DB" >&2
  exit 1
fi

mkdir -p "$DEST"
FILE="$DEST/linkup-$(date +%F-%H%M%S).db"

# .backup is safe while the app is running; a plain cp can catch a half-written file.
sqlite3 "$DB" ".backup '$FILE'"

# A backup you never checked is not a backup.
if [ "$(sqlite3 "$FILE" 'PRAGMA integrity_check;')" != "ok" ]; then
  echo "Backup is damaged: $FILE" >&2
  exit 1
fi

gzip "$FILE"
find "$DEST" -name 'linkup-*.db.gz' -mtime +"$KEEP_DAYS" -delete
echo "Saved $FILE.gz ($(du -h "$FILE.gz" | cut -f1))"
