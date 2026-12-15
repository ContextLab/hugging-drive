"""List the cache records marked dirty (not yet uploaded): path, size, bytes present.
Usage: dirty.py CACHE_DIR"""
import json
import os
import sys

meta = os.path.join(sys.argv[1], "vfsMeta")
for d, _, fs in os.walk(meta):
    for f in fs:
        p = os.path.join(d, f)
        try:
            with open(p) as fh:
                j = json.load(fh)
        except (OSError, ValueError):
            continue
        if j.get("Dirty"):
            rel = os.path.relpath(p, meta).split("hypernet-backup/", 1)[-1]
            print(rel, j.get("Size", 0), sum(r["Size"] for r in j.get("Rs") or []))
