#!/bin/bash
# How fast a disk image on a drive takes writes, to compare two builds of rclone.
#
#   scripts/nfs-write-speed.sh RCLONE WORKDIR
#
# A local folder is the "bucket"; the image has 8 MiB bands, as a backup's has. Prints MB/s for
# 1.5 GB written with a flush (F_FULLFSYNC) every 64 MB, then for 400 files of 256 kB with a flush
# each. Touches only WORKDIR and what it made there. Not to be run during a backup.
set -u
rclone=$1; work=$2; mnt=$work/mnt; vol=$work/vol; pid=""
mkdir -p "$work/remote" "$work/cache" "$mnt" "$vol"
cleanup() {
    hdiutil detach -force "$vol" >/dev/null 2>&1
    umount -f "$mnt" >/dev/null 2>&1
    [ -z "$pid" ] || kill -9 "$pid" 2>/dev/null
}
trap cleanup EXIT
"$rclone" nfsmount ":local:$work/remote" "$mnt" -o locallocks -o rsize=1048576 -o wsize=1048576 \
    --vfs-cache-mode full --vfs-cache-max-size 20G --vfs-write-back 2s --cache-dir "$work/cache" \
    --log-file "$work/rclone.log" --log-level INFO >/dev/null 2>&1 &
pid=$!
n=0
until mount | grep -q " on $mnt (nfs"; do
    sleep 1; n=$((n + 1)); [ $n -lt 60 ] || { echo "no mount"; exit 2; }
done
hdiutil create -size 4g -type SPARSEBUNDLE -fs APFS -volname speed -imagekey sparse-band-size=16384 \
    "$mnt/speed.sparsebundle" >/dev/null || exit 2
hdiutil attach -nobrowse -noverify -mountpoint "$vol" "$mnt/speed.sparsebundle" >/dev/null || exit 2
python3 -I - "$vol" <<'PY'
import fcntl, os, sys, time
vol = sys.argv[1]
def flush(f): fcntl.fcntl(f, fcntl.F_FULLFSYNC)
block = os.urandom(1 << 20)
start = time.time(); slowest = 0
f = os.open(vol + "/big", os.O_CREAT | os.O_WRONLY)
for i in range(1536):
    os.write(f, block)
    if i % 64 == 63:
        t = time.time(); flush(f); slowest = max(slowest, time.time() - t)
os.close(f)
print("large: %.0f MB/s, slowest flush %.2f s" % (1536 / (time.time() - start), slowest))
start = time.time(); slowest = 0
for i in range(400):
    f = os.open(vol + "/small%d" % i, os.O_CREAT | os.O_WRONLY)
    os.write(f, block[:1 << 18]); t = time.time(); flush(f); slowest = max(slowest, time.time() - t); os.close(f)
print("small: %.1f MB/s, slowest flush %.2f s" % (100 / (time.time() - start), slowest))
PY
