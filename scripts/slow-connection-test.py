#!/usr/bin/env python3
"""Does a program that reads from the drive get its data in time while uploads fill a very slow
connection? If not, the Mac takes the backup disk for dead (Time Machine RESULT 26, 2026-12-24).

    scripts/slow-connection-test.py RCLONE [--rate 200000] [--limit 45]

Real and local: `RCLONE serve s3` over a temporary folder, scripts/slow-relay.py in front of it,
and `RCLONE nfsmount` with the app's cache options and 8 transfers. Writes 24 files of 8 MB so that
uploads take the whole connection, waits until they run, then reads a 2 MB file that is only in the
bucket. Passes when the read is right and takes at most --limit seconds; then lifts the limit and
checks that every written file arrives whole, so nothing is lost by holding uploads back.
Exit 0 = both. On 2026-12-25 the read took 123 s with patches 1-10 and 36 s with patches 11 and 12.
Touches only what it made itself.
"""
import argparse
import hashlib
import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import time

p = argparse.ArgumentParser()
p.add_argument("rclone")
p.add_argument("--rate", type=int, default=200_000)
p.add_argument("--limit", type=float, default=45)
o = p.parse_args()
here = os.path.dirname(os.path.abspath(__file__))
work = tempfile.mkdtemp(prefix="hd-slow")
bucket, mnt = f"{work}/remote/bucket", f"{work}/mnt"
os.makedirs(bucket)
os.mkdir(mnt)


def port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def say(*x):
    print(time.strftime("%T"), *x, flush=True)


def digest(path):
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def wait(what, seconds, done):
    end = time.time() + seconds
    while not done():
        if time.time() > end:
            raise SystemExit(f"{what}: not within {seconds} s")
        time.sleep(0.5)


def answers(number):
    with socket.socket() as s:
        return s.connect_ex(("127.0.0.1", number)) == 0


s3, relay, rc = port(), port(), port()
key, secret = "test", os.urandom(12).hex()
env = dict(os.environ, RCLONE_RC_USER="test", RCLONE_RC_PASS=secret, RCLONE_USER="test", RCLONE_PASS=secret,
           RCLONE_S3_PROVIDER="Rclone", RCLONE_S3_ACCESS_KEY_ID=key, RCLONE_S3_SECRET_ACCESS_KEY=secret,
           RCLONE_S3_ENDPOINT=f"http://127.0.0.1:{relay}", RCLONE_S3_FORCE_PATH_STYLE="true")
server_env = {k: v for k, v in env.items() if k not in ("RCLONE_USER", "RCLONE_PASS")}


def stats():
    out = subprocess.run([o.rclone, "rc", "--url", f"http://127.0.0.1:{rc}", "vfs/stats"],
                         env=env, capture_output=True, text=True).stdout
    return json.loads(out)["diskCache"] if out.strip().startswith("{") else {}


started = []
ok = False
try:
    with open(f"{bucket}/wanted", "wb") as f:
        f.write(os.urandom(2 << 20))
    wanted = digest(f"{bucket}/wanted")
    log = open(f"{work}/out.log", "w")
    started.append(subprocess.Popen([o.rclone, "serve", "s3", f":local:{work}/remote", "--addr", f"127.0.0.1:{s3}",
                                     "--auth-key", f"{key},{secret}"], env=server_env, stdout=log, stderr=log))
    slow = subprocess.Popen([sys.executable, f"{here}/slow-relay.py", str(relay), str(s3)],
                            stdin=subprocess.PIPE, text=True)
    started.append(slow)
    wait("server", 30, lambda: answers(s3) and answers(relay))
    started.append(subprocess.Popen(
        [o.rclone, "nfsmount", ":s3:bucket", mnt, "-o", "locallocks", "-o", "rsize=1048576", "-o", "wsize=1048576",
         "--vfs-cache-mode", "full", "--vfs-write-back", "1s", "--transfers", "8", "--dir-cache-time", "87600h",
         "--vfs-fast-fingerprint", "--use-server-modtime", "--nfs-cache-type", "disk", "--cache-dir", f"{work}/cache",
         "--rc", "--rc-addr", f"127.0.0.1:{rc}", "--log-file", f"{work}/rclone.log", "--log-level", "INFO"],
        env=env, stdout=log, stderr=log))
    wait("mount", 90, lambda: os.path.ismount(mnt))
    os.listdir(mnt)
    written = {}
    slow.stdin.write(f"{o.rate}\n")
    slow.stdin.flush()
    for i in range(24):
        data = os.urandom(8 << 20)
        written[f"band{i}"] = hashlib.sha256(data).hexdigest()
        with open(f"{mnt}/band{i}", "wb") as f:
            f.write(data)
    wait("uploads", 60, lambda: stats().get("uploadsInProgress", 0) >= 1)
    time.sleep(10)
    now = stats()
    say(f"{now.get('uploadsInProgress')} uploads running, {now.get('uploadsQueued')} waiting; reading 2 MB")
    began = time.time()
    right = digest(f"{mnt}/wanted") == wanted
    took = time.time() - began
    say(f"read took {took:.1f} s (limit {o.limit:g}), content {'right' if right else 'WRONG'}")
    slow.stdin.write("0\n")
    slow.stdin.flush()

    def whole():
        return all(os.path.exists(f"{bucket}/{n}") and digest(f"{bucket}/{n}") == h for n, h in written.items())
    wait("written files whole in the bucket", 300, whole)
    say(f"all {len(written)} written files whole in the bucket {time.time() - began - took:.0f} s after the limit was lifted")
    ok = right and took <= o.limit
finally:
    if os.path.ismount(mnt):
        subprocess.run(["/sbin/umount", "-f", mnt], timeout=60)
    for x in reversed(started):
        x.terminate()
        try:
            x.wait(20)
        except subprocess.TimeoutExpired:
            x.kill()
    if ok:
        shutil.rmtree(work, ignore_errors=True)
    else:
        say("logs kept in", work)
say("PASS" if ok else "FAIL")
sys.exit(0 if ok else 1)
