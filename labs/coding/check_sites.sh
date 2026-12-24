#!/bin/bash
# Usage: check_sites.sh https://a.com https://b.com
down=0
for url in "$@"; do
  code=$(curl -s -o /dev/null -m 5 -w '%{http_code}' "$url")
  if [ "$code" -ge 200 ] && [ "$code" -lt 400 ]; then
    echo "UP    $code  $url"
  else
    echo "DOWN  $code  $url"
    down=$((down + 1))
  fi
done
[ "$down" -eq 0 ]      # the exit code: 0 only if all are up
