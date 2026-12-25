#!/bin/bash
# Bring the backup and the app to a stop before the Mac is suspended, or before tests:
#   scripts/stop-backup-and-quit.sh
# Stops the running Time Machine backup (whatever its destination), waits until Time Machine is idle,
# then quits Hugging Drive, which would otherwise start the backup again after a minute. Never
# force-quits. Files not uploaded yet stay in the cache and go up when the app is opened again.
# Exit 0: Time Machine idle and app, rclone, share and backup images gone. 1: says what is left.
say() { echo "$(date '+%F %T') $*"; }
idle() { tmutil status | grep -q 'Running = 0'; }
idle || { say "stopping the backup"; tmutil stopbackup; }
began=$SECONDS
until idle; do [ $((SECONDS - began)) -gt 900 ] && { say "the backup still runs after 15 min"; exit 1; }; sleep 2; done
say "Time Machine idle after $((SECONDS - began)) s"
pid=$(pgrep -x HuggingDrive | head -1)
if [ -n "$pid" ]; then
  # backupd still closes the disk for a while after it says idle (see install-when-idle.sh).
  sleep 30
  idle || { say "a backup started again; the app was not quit"; exit 1; }
  osascript -e 'tell application id "com.contextlab.hugging-drive" to quit' 2>&1
  began=$SECONDS
  while kill -0 "$pid" 2>/dev/null; do [ $((SECONDS - began)) -gt 600 ] && { say "the app is still there after 10 min"; exit 1; }; sleep 2; done
  say "app quit after $((SECONDS - began)) s"
fi
left=$(ps -axo pid,command | grep -E 'Hugging Drive\.app/Contents/|[s]amba-dot-org-smbd' | grep -v grep | cut -c1-100
       mount | grep -E 'hd4455|HuggingDrive'; hdiutil info | grep -E 'image-path.*sparsebundle')
if [ -n "$left" ] || ! idle; then say "still there:"; echo "$left"; exit 1; fi
say "all stopped"
