#!/bin/bash
# Catches what rclone waits for when uploads stop. Every 10 s it counts finished uploads in the
# drive's log; after 40 s with none and files queued all that time, it saves (at most every 30 s, 12
# times per stall) rclone's goroutines, its queue and listing counters, the time a stat through
# the mount takes, and the time the bucket's endpoint takes by the default route and by Wi-Fi.
# Reads only; prints no keys.
# Usage: scripts/stall-capture.sh RCLONE-PID DRIVE-ID MOUNT OUTPUT-FOLDER [ENDPOINT-URL] [QUIET-SECONDS]
set -uo pipefail
pid=$1 id=$2 mount=$3 out=$4 url=${5:-https://contextlab.s3.hf.co/} quiet=${6:-40}
here=$(cd "$(dirname "$0")" && pwd)
log="$HOME/Library/Logs/HuggingDrive/$id.log"
mkdir -p "$out"
now() { date '+%Y-%m-%d %H:%M:%S'; }
rc() { "$here/rclone-rc.sh" "$pid" "$@"; }
probe() { curl -s -o /dev/null -m 15 "$@" -w 'http %{http_code} connect %{time_connect} total %{time_total}' "$url" || printf ' (curl exit %s)' $?; }
last=$(grep -c 'upload succeeded' "$log"); since=$(date +%s); shots=0; shot_at=0
echo "$(now) watching rclone $pid"
while kill -0 "$pid" 2>/dev/null; do
  sleep 10
  t=$(date +%s); n=$(grep -c 'upload succeeded' "$log")
  if [ "$n" != "$last" ]; then
    [ "$shots" -gt 0 ] && echo "$(now) uploads go on after $((t - since)) s"
    last=$n; since=$t; shots=0; continue
  fi
  # The time counts only while files wait: an empty queue starts it again. No answer is not empty.
  queued=$(rc vfs/stats | grep -oE '"uploads(Queued|InProgress)": [0-9]+' | grep -oE '[0-9]+' | paste -sd+ - | bc)
  [ "$queued" = 0 ] && { since=$t; shots=0; continue; }
  [ $((t - since)) -ge "$quiet" ] && [ $((t - shot_at)) -ge 30 ] && [ "$shots" -lt 12 ] || continue
  shots=$((shots + 1)); shot_at=$t; f="$out/stall-$(date +%Y%m%d-%H%M%S)"
  rc 'debug/pprof/goroutine?debug=2' > "$f.goroutines.txt"
  { now; echo "no upload finished for $((t - since)) s, queued ${queued:-unknown (no answer)}"
    rc core/stats | grep -E '"(listed|errors|bytes|speed|name)"'
    echo "default route: $(probe)"; echo "wi-fi: $(probe --interface en0)"
    uptime; } > "$f.txt"
  s=$(date +%s); stat "$mount" >/dev/null & sp=$!
  for _ in 1 2 3 4 5 6 7 8 9 10; do kill -0 $sp 2>/dev/null || break; sleep 1; done
  if kill -0 $sp 2>/dev/null; then echo "stat of the mount: not back after 10 s" >> "$f.txt"; else echo "stat of the mount: $(( $(date +%s) - s )) s" >> "$f.txt"; fi
  echo "$(now) STALL $((t - since)) s, queued ${queued:-unknown (no answer)}: $f"
done
echo "$(now) rclone $pid has gone"
