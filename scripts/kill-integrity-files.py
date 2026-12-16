#!/usr/bin/env python3
"""The file side of scripts/kill-integrity-test.sh.

  kill-integrity-files.py write  VOLUME LOG   write and rewrite files on VOLUME until killed
  kill-integrity-files.py verify VOLUME LOG   check VOLUME's files against LOG

`write` keeps 40 files on the volume. Each step either replaces a whole file or overwrites a few
ranges inside one, then forces it to the disk (F_FULLFSYNC) and reads it back. LOG (kept off
the volume, and synced) gets "start N" before a file is touched and "done N SIZE SHA256" once
the file is on the disk. So a file whose last line is "done" was acknowledged as stored, and
must read back with that size and hash whatever was killed afterwards; a file whose last line
is "start" was being written and is not checked. `verify` exits 1 if a "done" file differs.
"""
import fcntl
import hashlib
import os
import random
import sys

FILES = 40


def path(volume, n):
    return os.path.join(volume, "f%02d.bin" % n)


def sha(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def write(volume, log_path):
    rnd = random.Random()
    with open(log_path, "a") as log:
        def record(line):
            log.write(line + "\n")
            log.flush()
            os.fsync(log.fileno())

        while True:
            n = rnd.randrange(FILES)
            p = path(volume, n)
            record("start %d" % n)
            if os.path.exists(p) and rnd.random() < 0.6:
                # Overwrite ranges inside the file: the case a disk image's bands are in.
                size = os.path.getsize(p)
                with open(p, "r+b") as f:
                    for _ in range(rnd.randrange(1, 6)):
                        length = rnd.randrange(4096, 512 * 1024)
                        f.seek(rnd.randrange(0, max(1, size - length)))
                        f.write(os.urandom(length))
                    f.flush()
                    fcntl.fcntl(f.fileno(), fcntl.F_FULLFSYNC)
            else:
                with open(p, "wb") as f:
                    f.write(os.urandom(rnd.randrange(1, 25) << 20))
                    f.flush()
                    fcntl.fcntl(f.fileno(), fcntl.F_FULLFSYNC)
            record("done %d %d %s" % (n, os.path.getsize(p), sha(p)))


def verify(volume, log_path):
    last = {}
    with open(log_path) as log:
        for line in log:
            parts = line.split()
            if len(parts) == 2 and parts[0] == "start":
                last[int(parts[1])] = None
            elif len(parts) == 4 and parts[0] == "done":
                last[int(parts[1])] = (int(parts[2]), parts[3])
    checked = skipped = 0
    bad = []
    for n, want in sorted(last.items()):
        if want is None:
            skipped += 1
            continue
        p = path(volume, n)
        try:
            got = (os.path.getsize(p), sha(p))
        except OSError as e:
            bad.append("f%02d: %s" % (n, e))
            continue
        checked += 1
        if got != want:
            bad.append("f%02d: stored as %d bytes %s, reads as %d bytes %s"
                       % (n, want[0], want[1][:12], got[0], got[1][:12]))
    print("%d stored files checked, %d being written at the kill (not checked), %d wrong"
          % (checked, skipped, len(bad)))
    for b in bad:
        print("  " + b)
    return 1 if bad else 0


if __name__ == "__main__":
    mode, volume, log_path = sys.argv[1:4]
    sys.exit(write(volume, log_path) if mode == "write" else verify(volume, log_path))
