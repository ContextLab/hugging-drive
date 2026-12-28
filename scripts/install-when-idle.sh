#!/bin/bash
# Install dist/Hugging Drive.app once Time Machine is idle. Never stops a backup, never force-quits.
repo="$(cd "$(dirname "$0")/.." && pwd)"
new="$repo/dist/Hugging Drive.app"
app="/Applications/Hugging Drive.app"
say() { echo "$(date '+%F %T') $*"; }
idle() { tmutil status | grep -q 'Running = 0'; }
pid() { pgrep -f '/Applications/Hugging Drive.app/Contents/MacOS/HuggingDrive' | head -1; }

deadline=$((SECONDS + 12 * 3600))
# Idle has to hold for 40 s: tmutil says "Running = 0" while backupd still closes the disk, and quitting
# the app then ended a stopped backup with RESULT 70 instead of 22 (2026-12-14 17:47).
since=$SECONDS
until [ $((SECONDS - since)) -ge 40 ]; do
  [ $SECONDS -gt $deadline ] && { say "still busy after 12 h, nothing installed"; exit 1; }
  sleep 3
  idle || since=$SECONDS
done
say "Time Machine idle; asking the app to quit"
old=$(pid)
[ -z "$old" ] || osascript -e 'tell application id "'"$(defaults read "$app/Contents/Info" CFBundleIdentifier)"'" to quit' 2>&1
began=$SECONDS
while [ -n "$old" ] && kill -0 "$old" 2>/dev/null; do
  [ $((SECONDS - began)) -gt 900 ] && { say "the app has not quit after 15 min, nothing installed"; exit 1; }
  sleep 2
done
say "app quit after $((SECONDS - began)) s"
ditto "$new" "$app" || { say "copy failed"; open -g -a "$app" --args --background; exit 1; }
codesign --verify --deep "$app" && say "signature ok"
open -g -a "$app" --args --background
began=$SECONDS
until nc -z 127.0.0.1 4455 2>/dev/null; do
  [ $((SECONDS - began)) -gt 600 ] && { say "the share is not up after 10 min"; exit 1; }
  sleep 2
done
say "installed and running (pid $(pid)), share up after $((SECONDS - began)) s"
