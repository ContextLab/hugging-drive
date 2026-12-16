#!/bin/bash
# Does a short --timeout make rclone give up a silent, dead connection (what a download is left
# holding after the Mac wakes from sleep) and carry on reading over a new one?
#
#   scripts/stalled-connection-test.sh RCLONE WORKDIR [TIMEOUT_FLAG_VALUE]     (default 15s)
#
# Everything is real and local: `RCLONE serve s3` over a folder in WORKDIR holding one 300 MB
# random file, scripts/stall-relay.py in front of it, and `RCLONE nfsmount` of the bucket through
# the relay with the cache in full mode and the app's mount options, held to 2 MB/s so the
# download is still running when the relay is told to freeze. Each run: `dd` the file from the
# mount, after 10 s send the relay SIGUSR1 (every connection open at that moment goes silent but
# stays open; new ones work), then watch the copy grow. The stall is the longest time after the
# freeze in which the copy got no new bytes; watching stops after 120 s without any.
#
# Run 1 has no --timeout (rclone's default, 5m); run 2 has --timeout TIMEOUT_FLAG_VALUE.
# Exit 0 only if run 2 picked up again within the timeout plus 15 s, finished with the right
# SHA-256, and run 1 stalled for longer than run 2. Prints the numbers either way.
# rclone's -vv logs are left in WORKDIR (rclone-default.log, rclone-short.log), the relay's too.
# Touches only WORKDIR, and stops only the processes and mounts it made itself.
set -u
[ $# -ge 2 ] || { sed -n '2,20p' "$0"; exit 2; }
rclone=$1; value=${3:-15s}
mkdir -p "$2" || exit 2
work=$(cd "$2" && pwd -P)
here="$(cd "$(dirname "$0")" && pwd)"
seconds=${value%s}
case "$seconds" in ''|*[!0-9]*) echo "TIMEOUT_FLAG_VALUE must be whole seconds, like 15s"; exit 2;; esac
[ -x "$rclone" ] || { echo "no rclone at $rclone"; exit 2; }

megabytes=300; freeze_after=10; cap=120; grace=15
remote=$work/remote; file=$remote/bucket/big.bin; conf=$work/rclone.conf
server=""; relay=""; mounter=""; reader=""; mnt=""

mounted() { mount | grep -q " on $1 (nfs"; }
stop() {   # stop PID: ask, wait up to 5 s, then kill
    [ -n "$1" ] || return 0
    kill "$1" 2>/dev/null || return 0
    local n=0
    while kill -0 "$1" 2>/dev/null && [ $n -lt 50 ]; do /bin/sleep 0.1; n=$((n + 1)); done
    kill -9 "$1" 2>/dev/null
    wait "$1" 2>/dev/null
}
end_run() {
    [ -z "$reader" ] || { kill -9 "$reader" 2>/dev/null; }
    [ -z "$mnt" ] || { mounted "$mnt" && umount -f "$mnt" >/dev/null 2>&1; }
    [ -z "$reader" ] || wait "$reader" 2>/dev/null
    stop "$mounter"; stop "$relay"
    reader=""; mounter=""; relay=""
}
cleanup() { end_run; stop "$server"; server=""; rm -f "$conf"; }
trap cleanup EXIT
trap 'exit 130' INT TERM
free_port() { python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])'; }
listening() { python3 -c 'import socket,sys; socket.create_connection(("127.0.0.1",int(sys.argv[1])),1)' "$1" 2>/dev/null; }
size_of() { stat -f %z "$1" 2>/dev/null || echo 0; }
sha_of() { shasum -a 256 "$1" | cut -d' ' -f1; }

# The file, the keys (made for this run, never printed) and the S3 server. rclone reads the
# variable as a comma-separated list of pairs, so the one pair is quoted.
mkdir -p "$remote/bucket"
if [ "$(size_of "$file")" != $((megabytes * 1048576)) ]; then
    dd if=/dev/urandom of="$file" bs=1m count=$megabytes 2>/dev/null || exit 2
fi
want=$(sha_of "$file")
key=$(openssl rand -hex 10); secret=$(openssl rand -hex 20)
s3_port=$(free_port); relay_port=$(free_port)
RCLONE_CONFIG=/dev/null RCLONE_AUTH_KEY="\"$key,$secret\"" "$rclone" serve s3 "$remote" \
    --addr "127.0.0.1:$s3_port" --log-file "$work/serve-s3.log" >/dev/null 2>&1 &
server=$!
n=0
until listening "$s3_port"; do
    /bin/sleep 0.5; n=$((n + 1))
    kill -0 "$server" 2>/dev/null || { echo "serve s3 exited at start (see $work/serve-s3.log)"; exit 2; }
    [ $n -lt 60 ] || { echo "serve s3 not listening after 30 s"; exit 2; }
done
# The mount's keys go in a config file only it reads: at -vv rclone logs what it takes from
# its environment.
( umask 077; printf '[stall]\ntype = s3\nprovider = Rclone\nendpoint = http://127.0.0.1:%s\naccess_key_id = %s\nsecret_access_key = %s\n' \
    "$relay_port" "$key" "$secret" > "$conf" )

# run NAME [extra rclone flags]: sets stall, finished (yes/no), hash (ok/wrong/none), frozen_at
run() {
    local name=$1; shift
    local cache=$work/cache-$name log=$work/rclone-$name.log out=$work/out-$name.bin n
    mnt=$work/mnt-$name
    stall=0; finished=no; hash=none; frozen_at=""
    rm -rf "$cache" "$out"; rm -f "$log"; mkdir -p "$cache" "$mnt"
    python3 "$here/stall-relay.py" "$relay_port" 127.0.0.1 "$s3_port" 2>"$work/relay-$name.log" &
    relay=$!
    n=0
    until listening "$relay_port"; do
        /bin/sleep 0.2; n=$((n + 1))
        [ $n -lt 50 ] || { echo "$name: relay not listening"; return 2; }
    done
    RCLONE_CONFIG="$conf" "$rclone" nfsmount stall:bucket "$mnt" -o locallocks \
        -o rsize=1048576 -o wsize=1048576 --vfs-cache-mode full --vfs-cache-max-age 87600h \
        --vfs-fast-fingerprint --use-server-modtime --nfs-cache-type disk --cache-dir "$cache" \
        --retries 10 --low-level-retries 20 --bwlimit 2M --log-file "$log" -vv "$@" >/dev/null 2>&1 &
    mounter=$!
    n=0
    until mounted "$mnt"; do
        /bin/sleep 1; n=$((n + 1))
        kill -0 "$mounter" 2>/dev/null || { echo "$name: rclone exited at start (see $log)"; return 2; }
        [ $n -lt 90 ] || { echo "$name: mount did not appear in 90 s"; return 2; }
    done
    dd if="$mnt/big.bin" of="$out" bs=1m 2>/dev/null &
    reader=$!
    /bin/sleep $freeze_after
    local before; before=$(size_of "$out")
    if [ "$before" -le 0 ] || [ "$before" -ge $((megabytes * 1048576)) ]; then
        echo "$name: the read was not under way at the freeze ($before bytes copied)"; return 2
    fi
    kill -USR1 "$relay"; frozen_at=$(date '+%H:%M:%S')
    local last=$before changed now size gap
    changed=$(date +%s)
    while :; do
        /bin/sleep 1
        size=$(size_of "$out"); now=$(date +%s)
        if [ "$size" != "$last" ]; then last=$size; changed=$now; fi
        gap=$((now - changed))
        [ $gap -le $stall ] || stall=$gap
        if ! kill -0 "$reader" 2>/dev/null; then
            wait "$reader"; [ $? -eq 0 ] && finished=yes
            reader=""; break
        fi
        [ $gap -lt $cap ] || break
    done
    copied=$(size_of "$out")
    if [ $finished = yes ]; then
        if [ "$(sha_of "$out")" = "$want" ]; then hash=ok; else hash=wrong; fi
    fi
    end_run
    rm -f "$out"
    return 0
}
report() {   # report NAME
    local log=$work/rclone-$1.log
    if [ $finished = yes ]; then
        echo "$1: frozen at $frozen_at; longest time with no progress ${stall} s; read finished, $copied bytes, SHA-256 $hash"
    elif [ $stall -ge $cap ]; then
        echo "$1: frozen at $frozen_at; still stalled after $cap s ($copied of $((megabytes * 1048576)) bytes read)"
    else
        echo "$1: frozen at $frozen_at; read failed after ${stall} s without progress ($copied bytes read)"
    fi
    echo "  rclone log: $(grep -c 'failed to download' "$log") 'failed to download', $(grep -c 'i/o timeout\|timed out' "$log") timeout lines; first:"
    grep -m 2 'failed to download\|i/o timeout\|timed out' "$log" | cut -c1-260 | sed 's/^/    /'
}

run default || exit 2
report default
default_stall=$stall
run short --timeout "$value" || exit 2
report short
short_stall=$stall; short_finished=$finished; short_hash=$hash

leaks=$(cat "$work"/rclone-default.log "$work"/rclone-short.log "$work"/serve-s3.log "$work"/relay-default.log "$work"/relay-short.log 2>/dev/null | grep -c -F "$secret")
[ "$leaks" = 0 ] || echo "warning: the run's secret key appears $leaks time(s) in the logs in $work"

echo "default --timeout: stalled ${default_stall} s$([ "$default_stall" -ge $cap ] && echo ' (gave up watching)'); --timeout $value: stalled ${short_stall} s, finished $short_finished, hash $short_hash"
if [ "$short_finished" = yes ] && [ "$short_hash" = ok ] && [ "$short_stall" -le $((seconds + grace)) ] \
    && [ "$default_stall" -gt "$short_stall" ]; then
    echo "PASS: --timeout $value ends the stall within $((seconds + grace)) s"
    exit 0
fi
echo "FAIL"
exit 1
