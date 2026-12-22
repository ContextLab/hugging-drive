#!/bin/bash
# usage: scripts/rclone-rc.sh PID COMMAND [JSON]
# Calls the app's rclone control port (e.g. vfs/stats, vfs/queue) and prints the JSON answer.
# The control login is read from rclone's own environment into variables and never printed.
PID="$1"; CMD="$2"; BODY="${3:-}"; [ -n "$BODY" ] || BODY="{}"
ENVLINE=$(ps -wwEo command= -p "$PID")
PASS=$(printf '%s' "$ENVLINE" | tr ' ' '\n' | grep '^RCLONE_RC_PASS=' | head -1 | cut -d= -f2-)
USER_=$(printf '%s' "$ENVLINE" | tr ' ' '\n' | grep '^RCLONE_RC_USER=' | head -1 | cut -d= -f2-)
ADDR=$(printf '%s' "$ENVLINE" | tr ' ' '\n' | grep -A1 '^--rc-addr$' | tail -1)
unset ENVLINE
[ -n "$PASS" ] && [ -n "$ADDR" ] || { echo "control port login not found"; exit 1; }
case "$CMD" in
  debug/*) curl -s -m 60 -u "$USER_:$PASS" "http://$ADDR/$CMD" ;;   # Go's debug pages answer GET only
  *) curl -s -u "$USER_:$PASS" -H 'Content-Type: application/json' -d "$BODY" "http://$ADDR/$CMD" ;;
esac
