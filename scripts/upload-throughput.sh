#!/bin/bash
# usage: scripts/upload-throughput.sh PID COUNT TRANSFERS...
# Measures how fast the bucket takes Time Machine-sized objects (8 MB bands) at each number of
# parallel uploads. Reads the S3 settings of the app's running rclone (PID) from its environment
# into variables, never printing them. Uploads COUNT random 8 MB files under _hd_speedtest/ in
# the same bucket for each TRANSFERS value, prints MB/s, then deletes _hd_speedtest/.
PID="$1"; N="$2"; shift 2
ENVLINE=$(ps -wwEo command= -p "$PID")
for v in TYPE PROVIDER ENDPOINT ACCESS_KEY_ID SECRET_ACCESS_KEY REGION FORCE_PATH_STYLE LIST_VERSION; do
  val=$(printf '%s' "$ENVLINE" | tr ' ' '\n' | grep "^RCLONE_CONFIG_HD_$v=" | head -1 | cut -d= -f2-)
  export "RCLONE_CONFIG_HD_$v=$val"
done
BUCKET=$(printf '%s' "$ENVLINE" | tr ' ' '\n' | grep -m1 '^HD:' | cut -d: -f2)
unset ENVLINE
[ -n "$RCLONE_CONFIG_HD_SECRET_ACCESS_KEY" ] && [ -n "$BUCKET" ] || { echo "rclone settings not found"; exit 1; }
export RCLONE_CONFIG=/dev/null
SRC=$(mktemp -d); trap 'rm -rf "$SRC"' EXIT
for i in $(seq "$N"); do head -c 8388608 /dev/urandom > "$SRC/b$i"; done
for T in "$@"; do
  t0=$(python3 -c 'import time;print(time.time())')
  /opt/homebrew/bin/rclone copy "$SRC" "HD:$BUCKET/_hd_speedtest/t$T" --transfers "$T" \
    --retries 1 --low-level-retries 3 --no-check-dest 2>&1 | tail -2
  t1=$(python3 -c 'import time;print(time.time())')
  python3 -c "print(f'transfers=$T: {$N*8/($t1-$t0):.1f} MB/s ({$t1-$t0:.1f} s for $N x 8 MB)')"
done
/opt/homebrew/bin/rclone purge "HD:$BUCKET/_hd_speedtest" 2>&1 | tail -2
echo "test objects removed"
