"""Print the silent stretches (over 2 s) in a Samba log: where the share stopped answering.

  scripts/samba-log-gaps.py ~/Library/Logs/HuggingDrive/hd4455/log.samba-dot-org-smbd
"""
import re
import sys

t = open(sys.argv[1], errors='replace').read()
r = re.findall(r'\[\d{4}/\d\d/\d\d (\d\d):(\d\d):([\d.]+),\s+\d+\]', t)
ts = sorted(int(h) * 3600 + int(m) * 60 + float(s) for h, m, s in r)


def f(x):
    return "%02d:%02d:%04.1f" % (x // 3600, x % 3600 // 60, x % 60)


print("log covers", f(ts[0]), "-", f(ts[-1]), "lines", len(ts))
for a, b in zip(ts, ts[1:]):
    if b - a > 2:
        print("  silent", f(a), "->", f(b), "%.1f s" % (b - a))
