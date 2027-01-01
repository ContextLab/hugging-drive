#!/usr/bin/env bash
# Changes the number of parallel uploads of a running rclone with the speed they get.
#
#   scripts/adapt-transfers.sh RCLONE-PID [LOWEST] [HIGHEST]      # defaults 1 and 8
#
# A stopgap until rclone's uploader does this itself. When the connection gives little, 8 uploads
# leave nothing for the downloads that Time Machine's reads wait for; the share then times out and
# the backup fails (2026-12-24 19:29 and 20:27). Every 15 s: under 100 KB/s for each upload, half
# as many; over 400 KB/s, one more. Unchanged while nothing is uploading. Prints one line per
# change. Ends when rclone does.

set -u
pid="${1:?rclone pid}"; low="${2:-1}"; high="${3:-8}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
rc() { "$here/rclone-rc.sh" "$pid" "$@" 2>/dev/null; }
field() { sed -n "s/.*\"$1\": \([0-9][0-9]*\).*/\1/p" | head -1; }

now="$(rc options/get | field Transfers)"; now="${now:-4}"
last=""; before="$(date +%s)"
printf '%s started at %s uploads\n' "$(date '+%F %T')" "$now"
while kill -0 "$pid" 2>/dev/null; do
  sleep 15
  sent="$(rc core/stats | field bytes)"; busy="$(rc vfs/stats | field uploadsInProgress)"
  at="$(date +%s)"
  if [ -n "$sent" ] && [ -n "$last" ] && [ "${busy:-0}" -gt 0 ] && [ "$at" -gt "$before" ]; then
    each=$(( (sent - last) / (at - before) / busy ))
    want="$now"
    [ "$each" -lt 100000 ] && want=$(( now / 2 ))
    [ "$each" -gt 400000 ] && want=$(( now + 1 ))
    [ "$want" -lt "$low" ] && want="$low"
    [ "$want" -gt "$high" ] && want="$high"
    if [ "$want" != "$now" ] && rc options/set "{\"main\":{\"Transfers\":$want}}" >/dev/null; then
      printf '%s %s KB/s for each of %s: %s -> %s uploads\n' "$(date '+%F %T')" "$((each / 1000))" "$busy" "$now" "$want"
      now="$want"
    fi
  fi
  [ -n "$sent" ] && { last="$sent"; before="$at"; }
done
printf '%s rclone %s ended\n' "$(date '+%F %T')" "$pid"
