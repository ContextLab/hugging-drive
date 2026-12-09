import os, sys, time, fcntl
# usage: python3 scripts/flush-timing.py DIR MEGABYTES  -- write MEGABYTES in 8 MB pieces without syncing, then
# time one fsync and one F_FULLFSYNC: how long a flush of that much dirty data takes.
d, mb = sys.argv[1], int(sys.argv[2])
p = os.path.join(d, ".hd-bigflush-probe")
block = os.urandom(8 << 20)
fd = os.open(p, os.O_CREAT | os.O_WRONLY | os.O_TRUNC, 0o600)
t = time.time()
for _ in range(mb // 8):
    os.write(fd, block)
w = time.time() - t
t = time.time(); os.fsync(fd); a = time.time() - t
t = time.time(); fcntl.fcntl(fd, 51); b = time.time() - t
os.close(fd)
os.unlink(p)
print(f"{mb} MB: write {w:.1f}s ({mb / max(w, 1e-6):.0f} MB/s), fsync {a:.1f}s, F_FULLFSYNC {b:.1f}s", flush=True)
