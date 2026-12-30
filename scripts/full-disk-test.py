#!/usr/bin/env python3
"""Fills the disk that holds rclone's cache while files wait to upload, then makes room again.

    scripts/full-disk-test.py RCLONE [SECONDS_FULL]

Serves a local folder through `RCLONE nfsmount`, its cache on a small disk image of its own, so
the Mac's disk is never filled. Files that the "remote" already holds are changed in part, as Time
Machine changes the pieces of its disk image; the uploader has to download the rest of each one.
Then the small disk is filled up for a while and emptied. Afterwards every file must have been
uploaded with its changes, and the drive must still answer. Exit 0: all of that. 1: not.

On 2026-12-30 12:03 the Mac's disk was full: all uploads hung for good and the backup disk with
them (patches/rclone/16-vfs-full-disk-keeps-changes.patch).
"""
import os, random, shutil, subprocess, sys, tempfile, time

MB = 1 << 20
rclone = os.path.abspath(sys.argv[1])
full_for = float(sys.argv[2]) if len(sys.argv) > 2 else 45
count, size = 24, 8 * MB
work = tempfile.mkdtemp(prefix="hd-full-disk-")
remote, mount = work + "/remote", work + "/mnt"
image, disk, log = work + "/small.dmg", work + "/disk", work + "/rclone.log"
for d in (remote, mount, disk):
    os.mkdir(d)
names = [f"band{i:02d}" for i in range(count)]
want, server, ok = {}, None, True


def say(text):
    print(time.strftime("%H:%M:%S"), text, flush=True)


def call(args, seconds=60):
    return subprocess.run(args, timeout=seconds, capture_output=True, text=True)


def uploaded():
    done = 0
    for n in names:
        with open(f"{remote}/{n}", "rb") as f:
            done += f.read() == want[n]
    return done


def answers():
    """Whether the drive reads and writes within 20 s."""
    code = f"open({mount + '/probe'!r}, 'wb').write(b'x' * 100000); print(len(open({mount + '/band00'!r}, 'rb').read()))"
    try:
        return call([sys.executable, "-c", code], 20).stdout.strip() == str(size)
    except subprocess.TimeoutExpired:
        return False


try:
    for n in names:
        want[n] = random.randbytes(size)
        with open(f"{remote}/{n}", "wb") as f:
            f.write(want[n])
    call(["hdiutil", "create", "-size", "600m", "-fs", "APFS", "-volname", "hdfull", image], 120).check_returncode()
    call(["hdiutil", "attach", "-nobrowse", "-mountpoint", disk, image], 120).check_returncode()
    server = subprocess.Popen(
        [rclone, "nfsmount", ":local:" + remote, mount, "-o", "locallocks", "--vfs-cache-mode", "full",
         "--vfs-cache-max-size", "400M", "--vfs-cache-poll-interval", "5s", "--vfs-write-back", "2s",
         "--vfs-write-backlog", "256M", "--transfers", "8", "--bwlimit", "2M:4M", "--cache-dir", disk + "/cache",
         "--log-level", "INFO", "--log-file", log, "--config", "/dev/null"], stdin=subprocess.DEVNULL)
    until = time.time() + 60
    while mount not in call(["mount"]).stdout:
        if time.time() > until:
            raise SystemExit("the drive did not mount: " + open(log).read()[-1500:])
        time.sleep(0.5)
    for n in names:
        at = random.randrange(1, size // MB - 1) * MB
        part = random.randbytes(200_000)
        fd = os.open(f"{mount}/{n}", os.O_RDWR)
        os.pwrite(fd, part, at)
        os.fsync(fd)
        os.close(fd)
        want[n] = want[n][:at] + part + want[n][at + len(part):]
    say(f"{count} files changed in part; {uploaded()} uploaded so far")
    filler = open(disk + "/filler", "wb", buffering=0)
    began, stop = time.time(), time.time() + full_for
    while time.time() < stop:                   # keeps the disk full: takes what is freed too
        step = MB
        while step >= 4096:
            try:
                filler.write(b"\1" * step)
            except OSError:
                step //= 4
        time.sleep(0.05)
    before = uploaded()
    filler.close()
    os.remove(disk + "/filler")
    say(f"disk full for {time.time() - began:.0f} s, room again; {before} uploaded")
    until = time.time() + 300
    while uploaded() < count and time.time() < until:
        time.sleep(2)
    done = uploaded()
    good = answers()
    refused = open(log).read().count("no space left on device")
    say(f"{done} of {count} uploaded with their changes; the drive {'answers' if good else 'DOES NOT ANSWER'}; "
        f"'no space left' {refused} times in the log")
    if refused == 0:
        say("the disk was never full for rclone: this run proves nothing")
    ok = done == count and good and refused > 0
finally:
    if server:
        server.terminate()
        try:
            server.wait(30)
        except subprocess.TimeoutExpired:
            server.kill()
    subprocess.run(["umount", "-f", mount], capture_output=True)
    subprocess.run(["hdiutil", "detach", "-force", disk], capture_output=True)
    if ok:
        shutil.rmtree(work, ignore_errors=True)
    else:
        say(f"kept for a look: {work}")
say("PASSED" if ok else "FAILED")
sys.exit(0 if ok else 1)
