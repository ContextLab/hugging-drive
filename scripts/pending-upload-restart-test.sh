#!/bin/bash
# Are files that were still waiting to upload when rclone stopped known to the restarted rclone
# as existing files, before and after they are uploaded? Away from the real drive and bucket.
#
#   scripts/pending-upload-restart-test.sh RCLONE WORKDIR
#
# Serves a local folder (WORKDIR/remote) through `RCLONE nfsmount` with the app's options for a
# backup drive (cache full, --dir-cache-time 87600h, disk handle cache, write-back). Steps:
#   1. write 24 files of 1 MiB through the mount with uploads held back (--vfs-write-back 1h), record
#      their hashes, unmount and stop rclone while they are unsent;
#   2. start rclone again, uploads starting only after 60 s: each file must be listed and read back whole AT ONCE;
#   3. let the uploads finish: each file must be in the remote folder,
#      listed, and read back whole;
#   4. shrink the cache (rc vfs/cache-max-size, the app's own patch) so the uploaded copies are
#      dropped: each file must still be listed and read back whole;
#   5. overwrite 4 KiB in the middle of each file through the mount, wait for the upload: the
#      remote file must be the old content with only those 4 KiB changed.
# With QUIET=1 in the environment nothing touches the files through the mount between the
# restart and step 5 (as with bands that Time Machine does not use again for hours).
# With QUIET=list the folder is listed right after the restart, while the files are unsent, but
# no file is opened until the uploads are done and the cache is emptied (step 4 reads them).
# Prints one line per step and exits 1 at the first step that fails. The damage of 2026-12-20
# looked like step 5 failing: bands left unsent by a restart were later uploaded as new files.
# Touches only WORKDIR and the processes and mounts it made itself.
set -u
rclone=$1; work=$2
here="$(cd "$(dirname "$0")" && pwd)"
remote=$work/remote; cache=$work/cache; mnt=$work/mnt; log=$work/rclone.log
mkdir -p "$remote/bands" "$cache" "$mnt"
pid=""; port=$((20000 + RANDOM % 20000))
# The control port takes a password made for this run, given to rclone in its environment
# (not on a command line, where other users of the Mac could read it).
export RCLONE_RC_USER=test RCLONE_RC_PASS="$(uuidgen)"

start_rclone() {   # start_rclone WRITE_BACK: how long a written file waits before it is uploaded
    "$rclone" nfsmount ":local:$remote" "$mnt" -o locallocks -o rsize=1048576 -o wsize=1048576 \
        --vfs-cache-mode full --vfs-cache-max-size 1G --vfs-cache-poll-interval 5s \
        --vfs-cache-max-age 87600h --dir-cache-time 87600h --vfs-fast-fingerprint \
        --use-server-modtime --nfs-cache-type disk --vfs-write-back "$1" --cache-dir "$cache" \
        --rc --rc-addr "127.0.0.1:$port" \
        --log-file "$log" --log-level INFO >/dev/null 2>&1 &
    pid=$!
    local n=0
    until mount | grep -q " on $mnt (nfs"; do
        sleep 1; n=$((n + 1))
        kill -0 "$pid" 2>/dev/null || { echo "rclone exited at start (see $log)"; return 1; }
        [ $n -lt 90 ] || { echo "mount did not appear in 90 s"; return 1; }
    done
}
stop_rclone() {    # the app's order: unmount with the system's tool, then stop rclone
    perl -e 'alarm 5; exec @ARGV' /sbin/umount "$mnt" >/dev/null 2>&1
    mount | grep -q " on $mnt (nfs" && perl -e 'alarm 20; exec @ARGV' /sbin/umount -f "$mnt" >/dev/null 2>&1
    kill -TERM "$pid" 2>/dev/null; sleep 2; kill -9 "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; pid=""
}
cleanup() {
    mount | grep -q " on $mnt (nfs" && umount -f "$mnt" >/dev/null 2>&1
    [ -z "$pid" ] || kill -9 "$pid" 2>/dev/null
}
trap cleanup EXIT
dirty() { python3 "$here/cache-dirty.py" "$cache" 2>/dev/null | wc -l | tr -d ' '; }
rc() { RCLONE_USER=$RCLONE_RC_USER RCLONE_PASS=$RCLONE_RC_PASS "$rclone" rc --url "http://127.0.0.1:$port" "$@" >/dev/null 2>&1; }
wait_uploaded() {
    local n=0
    until [ "$(dirty)" = 0 ]; do
        sleep 2; n=$((n + 1)); [ $n -lt 300 ] || { echo "uploads not finished after 10 min"; exit 2; }
    done
}
# check WHERE LABEL: every file listed in WHERE/bands and equal to its recorded hash
check() {
    python3 - "$1/bands" "$work/hashes" "$2" <<'EOF'
import hashlib, os, sys
folder, hashes, label = sys.argv[1:]
try:
    listed = set(os.listdir(folder))
except OSError as e:
    print("%s: cannot list: %s" % (label, e)); sys.exit(1)
missing = unreadable = wrong = 0; first = ""
for line in open(hashes):
    name, want = line.split()
    if name not in listed:
        missing += 1; first = first or name + " not listed"
    try:
        got = hashlib.sha256(open(os.path.join(folder, name), "rb").read()).hexdigest()
    except OSError as e:
        unreadable += 1; first = first or "%s: %s" % (name, e.strerror); continue
    if got != want:
        wrong += 1; first = first or name + " differs"
bad = missing or unreadable or wrong
print("%s: %d not listed, %d unreadable, %d with wrong content%s" % (label, missing, unreadable, wrong, " (first: %s)" % first if bad else ""))
sys.exit(1 if bad else 0)
EOF
}

# 1. write with uploads held back, stop while unsent
start_rclone 1h || exit 2
python3 - "$mnt/bands" "$work/hashes" <<'EOF'
import hashlib, os, sys
folder, hashes = sys.argv[1:]
with open(hashes, "w") as h:
    for n in range(24):
        data = os.urandom(1 << 20)
        with open(os.path.join(folder, "%x" % (0x2d900 + n)), "wb") as f:
            f.write(data); f.flush(); os.fsync(f.fileno())
        h.write("%x %s\n" % (0x2d900 + n, hashlib.sha256(data).hexdigest()))
EOF
sleep 4
unsent=$(dirty)
stop_rclone
echo "step 1: wrote 24 files, stopped rclone with $unsent unsent"
[ "$unsent" -ge 20 ] || { echo "too few files were unsent at the stop to test anything"; exit 2; }

# 2. restart, uploads start after 60 s: files must be there at once
start_rclone 60s || exit 2
[ "${QUIET:-}" != list ] || { ls -l "$mnt/bands" >/dev/null; echo "step 2: listed the folder with $(dirty) unsent, opened nothing"; }
[ -n "${QUIET:-}" ] || check "$mnt" "step 2 (restarted, $(dirty) still unsent, through the mount)" || exit 1

# 3. uploads finish
wait_uploaded
check "$remote" "step 3 (uploads finished, remote folder)" || exit 1
[ -n "${QUIET:-}" ] || check "$mnt" "step 3 (uploads finished, through the mount)" || exit 1

# 4. uploaded copies dropped from the cache
rc vfs/cache-max-size size=1 || { echo "step 4: vfs/cache-max-size refused"; exit 2; }
sleep 12
left=$(find "$cache/vfs" -type f | wc -l | tr -d ' ')
[ "${QUIET:-}" = 1 ] || check "$mnt" "step 4 (cache emptied to $left files, through the mount)" || exit 1
rc vfs/cache-max-size size=1G

# 5. small overwrite keeps the rest
python3 - "$mnt/bands" "$work/hashes" "$work/hashes5" <<'EOF'
import hashlib, os, sys
folder, hashes, out = sys.argv[1:]
with open(out, "w") as h:
    for line in open(hashes):
        name = line.split()[0]
        p = os.path.join(folder, name)
        patch = os.urandom(4096)
        with open(p, "r+b") as f:
            f.seek(512 * 1024); f.write(patch); f.flush(); os.fsync(f.fileno())
        h.write(name + " " + patch.hex() + "\n")
EOF
sleep 4
wait_uploaded
python3 - "$remote/bands" "$work/hashes5" <<'EOF'
import os, sys
folder, patches = sys.argv[1:]
bad = 0; first = ""
for line in open(patches):
    name, patch = line.split()
    b = open(os.path.join(folder, name), "rb").read()
    zeros = b.count(0)
    ok = len(b) == 1 << 20 and b[512 * 1024:512 * 1024 + 4096] == bytes.fromhex(patch) and zeros < 8192
    if not ok:
        bad += 1; first = first or "%s: size %d, %d zero bytes" % (name, len(b), zeros)
print("step 5 (4 KiB overwritten in each file, remote folder): %d of 24 lost the rest of their content%s" % (bad, " (first: %s)" % first if bad else ""))
sys.exit(1 if bad else 0)
EOF
[ $? -eq 0 ] || exit 1
news=$(grep 'Copied (new)' "$log" | grep -vc '/\._'); echo "rclone log: $news uploads as new (24 expected), $(grep 'Copied (replaced existing)' "$log" | grep -vc '/\._') as replacements (24 expected)"
echo "all steps passed"
