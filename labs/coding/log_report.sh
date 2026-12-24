#!/bin/bash
# Usage: log_report.sh access.log
log="${1:?Give me a log file}"
echo "Requests: $(wc -l < "$log")"
echo "Top 3 visitors:"
awk '{print $1}' "$log" | sort | uniq -c | sort -rn | head -3
echo "Status codes:"
awk '{print $9}' "$log" | sort | uniq -c | sort -rn
echo "Pages that failed (5xx):"
awk '$9 >= 500 {print $7}' "$log" | sort | uniq -c | sort -rn
