#!/usr/bin/env python3
"""How often rclone queued each file for upload, from its log (or a slice of it), and how many
uploads a longer --vfs-write-back would ask for: one per file, plus one for each gap between two
queuings of the same file that is longer than the wait.  Usage: upload-repeats.py RCLONE_LOG"""
import re, sys, datetime
last = {}; gaps = []; bands = set()
for l in open(sys.argv[1]):
    if 'queuing for upload' not in l:
        continue
    m = re.match(r'(\S+ \S+) INFO  : ([^:]+):', l)
    if not m:
        continue
    t = datetime.datetime.strptime(m.group(1), '%Y/%m/%d %H:%M:%S').timestamp(); b = m.group(2)
    bands.add(b)
    if b in last:
        gaps.append(t - last[b])
    last[b] = t
print('pieces', len(bands), 'queuings', len(gaps) + len(bands))
for w in (5, 15, 30, 60, 120, 300, 600, 1800):
    print(f'write-back {w:5d}s -> about {len(bands) + sum(1 for g in gaps if g > w)} uploads in the hour')
