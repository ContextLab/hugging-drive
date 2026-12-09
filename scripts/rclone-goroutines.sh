#!/bin/bash
# usage: scripts/rclone-goroutines.sh PID COUNT OUTDIR
# Poor man's profiler for the app's rclone: takes COUNT goroutine dumps from its control port
# (debug/pprof/goroutine?debug=2) one second apart. The control login is read from rclone's own
# environment into variables and never printed; nothing else from the environment is kept.
PID="$1"; N="$2"; OUT="$3"
mkdir -p "$OUT"
ENVLINE=$(ps -wwEo command= -p "$PID")
PASS=$(printf '%s' "$ENVLINE" | tr ' ' '\n' | grep '^RCLONE_RC_PASS=' | head -1 | cut -d= -f2-)
USER_=$(printf '%s' "$ENVLINE" | tr ' ' '\n' | grep '^RCLONE_RC_USER=' | head -1 | cut -d= -f2-)
ADDR=$(printf '%s' "$ENVLINE" | tr ' ' '\n' | grep -A1 '^--rc-addr$' | tail -1)
unset ENVLINE
[ -n "$PASS" ] && [ -n "$ADDR" ] || { echo "control port login not found"; exit 1; }
for i in $(seq "$N"); do
  curl -s -u "$USER_:$PASS" "http://$ADDR/debug/pprof/goroutine?debug=2" -o "$OUT/g$i.txt"
  sleep 1
done
ls -la "$OUT" | tail -3
