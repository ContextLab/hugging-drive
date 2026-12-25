#!/usr/bin/env python3
"""Write hard to a private Samba share set up as the app's, stalling the server now and then, to
see whether the Mac's connection to it breaks as in the backup failures of 2026-12-14
("ignore NBT[0x72] msg" in smbd's log, then a reconnect). Real smbd, real macOS mount.

  scripts/smb-stress.py [--seconds 180] [--stall 20] [--every 30] [--option 'server multi channel support = no']

--stall  seconds the serving smbd is frozen (SIGSTOP), as when the disk under the share does not answer.
         Do not use it during a backup: a frozen share holds up the Mac's other disks and shares too
         (2026-12-14 16:06 and 16:09: the real backup stood still until the test server ran again).
The share has the app's limits (128 credits, 1 MB writes), with which stalls of 6.5, 9 and 20 s gave
no error on 2026-12-20; for the failure add --option 'smb2 max credits = 8192' --option 'smb2 max write = 8388608'
(6.5 s stalls every 12 s: "ignore NBT" and a replaced connection in each of three runs).
The share also has the app's receive buffer of 7 MB (9 s stalls every 16 s, 90 s: no error in 5 runs on
2026-12-25); for the failure of that day add --option 'socket options = TCP_NODELAY SO_RCVBUF=1277120'
(the size macOS gave the live share; the connection broke in 3 of 5 runs).
Uses its own port (4555), a temporary folder (about 0.6 GB) and a throwaway password; removes all of it.
"""
import argparse
import base64
import getpass
import os
import random
import re
import secrets
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time

parser = argparse.ArgumentParser()
parser.add_argument("--seconds", type=int, default=180)
parser.add_argument("--stall", type=float, default=0)
parser.add_argument("--every", type=float, default=30)
parser.add_argument("--writers", type=int, default=8)
parser.add_argument("--port", type=int, default=4555)
parser.add_argument("--option", action="append", default=[])
parser.add_argument("--loglevel", default="1")
o = parser.parse_args()

if o.stall and "Running = 1" in subprocess.run(["tmutil", "status"], capture_output=True, text=True).stdout:
    sys.exit("A backup is running, and --stall would hold it up. Run this when Time Machine is idle.")

user, account, password = getpass.getuser(), f"hd{o.port}", secrets.token_hex(12)
d = tempfile.mkdtemp(prefix="hds", dir="/tmp")          # short: Samba's sockets live here
share = tempfile.mkdtemp(prefix="hd-share")
mnt = f"{d}/mnt"
for name in ("private", "state", "lock", "pid", "cache", "rpc", "mnt"):
    os.mkdir(f"{d}/{name}", 0o700)
extra = "\n".join("  " + x for x in o.option)
with open(f"{d}/usermap", "w") as f:
    f.write(f"{user} = {account}\n")
# As ShareServer.configuration, with --option lines added.
with open(f"{d}/smb.conf", "w") as f:
    f.write(f"""[global]
  smb ports = {o.port}
  bind interfaces only = yes
  interfaces = lo0
  hosts allow = 127.0.0.1 ::1
  hosts deny = ALL
  private dir = {d}/private
  state directory = {d}/state
  lock directory = {d}/lock
  pid directory = {d}/pid
  cache directory = {d}/cache
  ncalrpc dir = {d}/rpc
  log file = {d}/log
  max log size = 0
  log level = {o.loglevel}
  security = user
  username map = {d}/usermap
  map to guest = never
  server role = standalone server
  server min protocol = SMB3
  smb2 max credits = 128
  smb2 max write = 1048576
  socket options = TCP_NODELAY SO_RCVBUF=7340032
  vfs objects = catia fruit streams_xattr
  fruit:metadata = stream
  fruit:model = MacSamba
  fruit:aapl = yes
  ea support = yes
  nt acl support = no
  store dos attributes = no
  map archive = no
  map readonly = no
  disable spoolss = yes
  load printers = no
{extra}
[{account}]
  path = {share}
  read only = no
  valid users = {user}
  force user = {user}
  fruit:time machine = yes
""")

smbd = None
stop = threading.Event()
errors = []
done = [0] * o.writers
slowest = [0.0]


def say(*x):
    print(time.strftime("%T"), *x, flush=True)


def run(*args, **kw):
    return subprocess.run(args, capture_output=True, text=True, **kw)


def children():
    return [int(p) for p in run("pgrep", "-P", str(smbd.pid)).stdout.split()]


def serving():
    out = run("lsof", "-nP", f"-iTCP:{o.port}", "-sTCP:ESTABLISHED", "-Fpc").stdout
    return {int(p) for p, c in re.findall(r"p(\d+)\nc(\S+)", out) if "smbd" in c or "samba" in c}


def difference(got, want):
    """How data read differs from the data written there: a short read, zeros or other bytes, and where."""
    if got == want:
        return "right"
    if want.startswith(got):
        return f"short: {len(got)} of {len(want)} bytes"
    off = [k for k in range(0, len(want), 4096) if got[k:k + 4096] != want[k:k + 4096]]
    zeros = sum(not any(got[k:k + 4096]) for k in off)
    return f"{len(got)} of {len(want)} bytes, {len(off)} pages differ ({zeros} zero), first at +{off[0]}, last at +{off[-1]}"


def stored(path, at, n):
    with open(f"{share}/{os.path.basename(path)}", "rb") as f:
        return os.pread(f.fileno(), n, at)


def writer(i):
    rng = random.Random(i)
    text = base64.b64encode(os.urandom(6 << 20))        # 8 MiB of printable text
    while not stop.is_set():
        path = f"{mnt}/band{i}-{rng.randrange(8)}"
        began = time.time()
        try:
            fd = os.open(path, os.O_RDWR | os.O_CREAT)
            try:
                for _ in range(6):
                    n = rng.choice([4096, 65536, 1 << 20, 4 << 20])
                    at = rng.randrange(0, (8 << 20) - n + 1, 4096)
                    os.pwrite(fd, text[at:at + n], at)
                    done[i] += n
                os.fsync(fd)
                got = os.pread(fd, n, at)
                if got != text[at:at + n]:
                    errors.append((time.time(), i, "read back differs"))
                    say(f"read back differs: {path} at {at}, {difference(got, text[at:at + n])};",
                        "again, same handle:", difference(os.pread(fd, n, at), text[at:at + n]) + ";",
                        "in the shared folder:", difference(stored(path, at, n), text[at:at + n]))
            finally:
                os.close(fd)
        except OSError as e:
            errors.append((time.time(), i, f"{type(e).__name__} errno {e.errno}"))
            time.sleep(1)
        slowest[0] = max(slowest[0], time.time() - began)


def wake(pids):
    for p in pids:
        try:
            os.kill(p, signal.SIGCONT)
        except ProcessLookupError:
            pass


try:
    run("/opt/homebrew/bin/pdbedit", "-s", f"{d}/smb.conf", "-a", "-t", "-u", user,
        input=f"{password}\n{password}\n", check=True)
    smbd = subprocess.Popen(["/opt/homebrew/sbin/samba-dot-org-smbd", "-s", f"{d}/smb.conf", "-F",
                             "--no-process-group", "-l", d],
                            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                            start_new_session=True)     # smbd signals its whole group when it ends
    time.sleep(3)
    subprocess.run(["/sbin/mount_smbfs", "-o", "nobrowse",
                    f"//{account}:{password}@127.0.0.1:{o.port}/{account}", mnt], check=True)
    say("mounted; serving", sorted(serving()), "options", o.option, "stall", o.stall)
    shares = run("smbutil", "statshares", "-m", mnt).stdout.splitlines()
    say("; ".join(" ".join(x.split()) for x in shares if re.search("SMB_VERSION|SIGNING_ON|MULTICHANNEL|ENCRYPT", x)))
    threads = [threading.Thread(target=writer, args=(i,), daemon=True) for i in range(o.writers)]
    for t in threads:
        t.start()
    end, next_stall, before = time.time() + o.seconds, time.time() + 10, serving()
    while time.time() < end:
        time.sleep(1)
        now = serving()
        if now != before:
            say("connection changed:", sorted(before), "->", sorted(now))
            before = now
        if o.stall and time.time() >= next_stall:
            for p in now:
                os.kill(p, signal.SIGSTOP)
            say("stalled", sorted(now))
            try:
                time.sleep(o.stall)
            finally:
                wake(now)       # before anything else: starting a program can wait on the frozen mount
            say("resumed")
            next_stall = time.time() + o.every
    stop.set()
    for t in threads:
        t.join(60)
finally:
    stop.set()
    log = ""
    for name in os.listdir(d):
        if name.startswith("log"):
            with open(f"{d}/{name}", errors="replace") as f:
                log += f.read()
    say(f"wrote {sum(done) / 1e9:.1f} GB, slowest round {slowest[0]:.1f} s, errors {len(errors)}",
        sorted({e[2] for e in errors}))
    say("ignore NBT:", re.findall(r"ignore NBT\[\w+\] msg", log), "scavenger:", log.count("scavenger_timer"))
    slow = re.findall(r'VFS call "(\w+)" took unexpectedly long \(([\d.]+) seconds\)', log)     # vfs time_audit, when it is loaded
    if slow:
        worst = sorted(slow, key=lambda x: -float(x[1]))[:5]
        say(f"slow file operations (time_audit): {len(slow)}, slowest:", ", ".join(f"{c} {t} s" for c, t in worst))
    if smbd:
        wake(children())
        for flags in ([], ["-f"]):
            try:
                run("/sbin/umount", *flags, mnt, timeout=60)
            except subprocess.TimeoutExpired:
                pass
        smbd.terminate()
        try:
            smbd.wait(15)
        except subprocess.TimeoutExpired:
            smbd.kill()
    if os.path.ismount(mnt):
        say("still mounted, left in place:", d, share)
    else:
        shutil.rmtree(d, ignore_errors=True)
        shutil.rmtree(share, ignore_errors=True)
