"""Usage: python log_count.py access.log"""
import re
import sys
from collections import Counter

LINE = re.compile(r'^(\S+) .*?"(\S+) (\S+)[^"]*" (\d{3})')


def report(lines):
    visitors, codes = Counter(), Counter()
    for line in lines:
        found = LINE.match(line)
        if not found:          # a broken line must not stop the program
            continue
        ip, _method, _page, code = found.groups()
        visitors[ip] += 1
        codes[code] += 1
    return visitors, codes


if __name__ == "__main__":
    with open(sys.argv[1]) as f:   # reads line by line, so big files are fine
        visitors, codes = report(f)
    print("Top visitors:", visitors.most_common(3))
    print("Codes:", dict(codes))
