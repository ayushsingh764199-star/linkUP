#!/bin/bash
# Usage: disk_alert.sh 80
limit="${1:-80}"
status=0
while read -r used mount; do
  used="${used%\%}"                 # cut the % sign
  if [ "$used" -ge "$limit" ]; then
    echo "WARNING: $mount is ${used}% full"
    status=1
  fi
done < <(df -P -x tmpfs -x devtmpfs -x overlay | awk 'NR>1 {print $5, $6}')
exit "$status"
