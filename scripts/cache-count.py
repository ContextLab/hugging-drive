"""Compare what the cache folder holds on disk with what rclone's records count.
Usage: cachecount.py CACHE_DIR"""
import json
import os
import sys

root = sys.argv[1]
vfs, meta = os.path.join(root, "vfs"), os.path.join(root, "vfsMeta")
disk = {}
for d, _, fs in os.walk(vfs):
    for f in fs:
        p = os.path.join(d, f)
        try:
            st = os.lstat(p)
        except OSError:
            continue
        disk[os.path.relpath(p, vfs)] = (st.st_blocks * 512, st.st_size)
rec = {}
for d, _, fs in os.walk(meta):
    for f in fs:
        p = os.path.join(d, f)
        try:
            with open(p) as fh:
                j = json.load(fh)
        except (OSError, ValueError):
            continue
        ranges = sum(r["Size"] for r in j.get("Rs") or [])
        rec[os.path.relpath(p, meta)] = (ranges, j.get("Size", 0), j.get("Dirty", False))
G = 1e9
both = set(disk) & set(rec)
print(f"files on disk {len(disk)}, records {len(rec)}, in both {len(both)}")
print(f"on disk: allocated {sum(v[0] for v in disk.values())/G:.2f} GB, "
      f"apparent {sum(v[1] for v in disk.values())/G:.2f} GB")
print(f"records: ranges {sum(v[0] for v in rec.values())/G:.2f} GB, "
      f"sizes {sum(v[1] for v in rec.values())/G:.2f} GB, "
      f"dirty {sum(1 for v in rec.values() if v[2])}")
only = set(disk) - set(rec)
print(f"on disk with no record: {len(only)} files, {sum(disk[k][0] for k in only)/G:.2f} GB")
norec = set(rec) - set(disk)
print(f"record with no file: {len(norec)}")
over = [(disk[k][0] - rec[k][0], k) for k in both if disk[k][0] > rec[k][0] + 65536]
print(f"allocated more than the record's ranges: {len(over)} files, "
      f"{sum(o[0] for o in over)/G:.2f} GB extra")
under = [(rec[k][0] - disk[k][0], k) for k in both if rec[k][0] > disk[k][0] + 65536]
print(f"allocated less than the record's ranges: {len(under)} files, "
      f"{sum(u[0] for u in under)/G:.2f} GB less")
for extra, k in sorted(over, reverse=True)[:5]:
    print(f"  {k}: allocated {disk[k][0]}, apparent {disk[k][1]}, "
          f"ranges {rec[k][0]}, size {rec[k][1]}, dirty {rec[k][2]}")
