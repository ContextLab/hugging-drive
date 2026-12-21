#!/bin/bash
# End-to-end kill test for the patched rclone, away from the real drive and bucket.
#
#   scripts/kill-integrity-test.sh RCLONE WORKDIR ROUNDS [kill|stop|force]
#
# Serves a local folder (WORKDIR/remote) through `RCLONE nfsmount` with the cache in full
# mode and the app's mount options; makes an APFS sparse bundle with 8 MiB bands on the mount;
# then, each round: scripts/kill-integrity-files.py rewrites files inside the image, forcing
# each to the disk and logging it as stored; rclone is killed with `kill -9` in the middle and
# started again on the same cache; once nothing is left to upload the image is attached
# read-only through the new rclone and checked twice: `fsck_apfs -n`, and every file that was
# logged as stored must read back with the logged size and hash.
#
# To put bands in the state the damage of 2026-12-16 needs (partly in the cache, with the
# uploader fetching the rest while writes go on), the cache is small, so uploaded bands are
# dropped from it, and downloads are much slower than uploads (--bwlimit UP:DOWN).
# With `stop` as the fourth argument, rclone is not killed: each round takes the layers down in
# the order the app uses when it quits (writer stops, image ejected with a 30 s limit then by
# force, mount unmounted with a 5 s limit then by force, rclone stopped last).
# `force` is the same order without the two waits: the image and the mount are taken by force
# at once, as the app does when its limits run out.
# Prints one line per round and exits 1 at the first round that fails either check.
# Touches only WORKDIR and the processes and mounts it made itself.
set -u
rclone=$1; work=$2; rounds=$3; mode=${4:-kill}
here="$(cd "$(dirname "$0")" && pwd)"
remote=$work/remote; cache=$work/cache; mnt=$work/mnt; vol=$work/vol; log=$work/rclone.log
mkdir -p "$remote" "$cache" "$mnt" "$vol"
image=$mnt/kill.sparsebundle
pid=""; dev=""; container=""; writer=""

start_rclone() {
    "$rclone" nfsmount ":local:$remote" "$mnt" -o locallocks -o rsize=1048576 -o wsize=1048576 \
        --vfs-cache-mode full --vfs-cache-max-size 48M --vfs-cache-poll-interval 5s \
        --vfs-cache-max-age 87600h --vfs-write-back 2s --cache-dir "$cache" --bwlimit 12M:400k \
        --log-file "$log" --log-level INFO --dir-cache-time 5s >/dev/null 2>&1 &
    pid=$!
    local n=0
    until mount | grep -q " on $mnt (nfs"; do
        sleep 1; n=$((n + 1))
        kill -0 "$pid" 2>/dev/null || { echo "rclone exited at start (see $log)"; return 1; }
        [ $n -lt 90 ] || { echo "mount did not appear in 90 s"; return 1; }
    done
}
drop_image() { [ -z "$dev" ] || hdiutil detach -force "$dev" >/dev/null 2>&1; dev=""; }
drop_mount() { mount | grep -q " on $mnt (nfs" && umount -f "$mnt" >/dev/null 2>&1; }
cleanup() {
    [ -z "$writer" ] || kill -9 "$writer" 2>/dev/null
    drop_image
    [ -z "$pid" ] || kill -9 "$pid" 2>/dev/null
    drop_mount
}
trap cleanup EXIT
attach() {   # attach MODE... ; sets dev to the image's whole-disk device
    local out
    out=$(perl -e 'alarm 300; exec @ARGV' hdiutil attach "$@" "$image" 2>>"$work/hdiutil.log")
    dev=$(echo "$out" | awk 'NR==1{print $1}')
    # The APFS container is the line whose content type is the APFS container's (EF57347C-...).
    container=$(echo "$out" | awk '$2 ~ /^EF57347C/{print $1}' | head -1)
    [ -n "$dev" ]
}
dirty() { python3 "$here/cache-dirty.py" "$cache" 2>/dev/null | wc -l | tr -d ' '; }

start_rclone || exit 2
perl -e 'alarm 300; exec @ARGV' hdiutil create -size 3g -type SPARSEBUNDLE -fs APFS -volname killtest \
    -imagekey sparse-band-size=16384 "$image" >>"$work/hdiutil.log" 2>&1 || { echo "could not create the image"; exit 2; }

round=0
while [ $round -lt "$rounds" ]; do
    round=$((round + 1))
    attach -nobrowse -noverify -noautofsck -mountpoint "$vol" || { echo "round $round: could not attach read-write"; exit 2; }
    python3 "$here/kill-integrity-files.py" write "$vol" "$work/files.log" >>"$work/writer.err" 2>&1 &
    writer=$!
    sleep $((25 + RANDOM % 20))
    before=$(dirty)
    if [ "$mode" = stop ] || [ "$mode" = force ]; then
        # The app's own order when it quits or is replaced (Engine.releaseBackup, unmountDirectly):
        # the writer stops, the image is ejected (30 s, then by force), the mount is unmounted
        # (5 s, then by force), and only then rclone is stopped.
        kill -9 "$writer" 2>/dev/null; killed=$(date '+%H:%M:%S')
        how=""
        { [ "$mode" = stop ] && perl -e 'alarm 30; exec @ARGV' hdiutil detach "$vol" >/dev/null 2>&1; } || { hdiutil detach "$vol" -force >/dev/null 2>&1; how="$how forced-detach"; }
        dev=""
        [ "$mode" != stop ] || perl -e 'alarm 5; exec @ARGV' /sbin/umount "$mnt" >/dev/null 2>&1
        if mount | grep -q " on $mnt (nfs"; then perl -e 'alarm 20; exec @ARGV' /sbin/umount -f "$mnt" >/dev/null 2>&1; how="$how forced-umount"; fi
        kill -TERM "$pid" 2>/dev/null; sleep 2; kill -9 "$pid" 2>/dev/null
        killed="$killed (${how:- no force})"
    else
        kill -9 "$pid"; killed=$(date '+%H:%M:%S')
        kill -9 "$writer" 2>/dev/null
        drop_image
        drop_mount
    fi
    wait "$writer" 2>/dev/null; writer=""
    start_rclone || exit 2
    n=0
    until [ "$(dirty)" = 0 ]; do
        sleep 2; n=$((n + 1))
        [ $n -lt 600 ] || { echo "round $round: uploads not finished after 20 min"; exit 2; }
    done
    attach -readonly -nomount -noverify -noautofsck || { echo "round $round: could not attach read-only"; exit 2; }
    [ -n "$container" ] || { echo "round $round: no APFS container on the attached image"; exit 2; }
    out=$(perl -e 'alarm 900; exec @ARGV' /sbin/fsck_apfs -n "${container/disk/rdisk}" 2>&1); status=$?
    drop_image
    head="round $round: $mode at $killed with $before unsent files"
    if [ $status -ne 0 ]; then
        echo "$head: fsck_apfs exit $status"
        echo "$out" | grep -E 'error|warning|corrupt|invalid' | head -8
        exit 1
    fi
    attach -readonly -nobrowse -noverify -noautofsck -mountpoint "$vol" || { echo "$head: file system clean, but could not mount read-only"; exit 1; }
    files=$(python3 "$here/kill-integrity-files.py" verify "$vol" "$work/files.log"); status=$?
    drop_image
    echo "$head: file system clean; $(echo "$files" | head -1)"
    if [ $status -ne 0 ]; then echo "$files" | tail -n +2 | head -12; exit 1; fi
done
echo "all $rounds rounds clean"
