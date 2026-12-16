#!/bin/bash
# Log the app, its commit, rclone, the drive and share mounts, Time Machine's phase, open files on the whole Mac
# (limit: sysctl kern.maxfiles; they ran out on 2026-12-14 15:31) and free disk space every 5 s,
# to follow an in-app update or a restart. Usage: scripts/watch-state.sh > watch.log &
# Show only changes: awk '{k=$0; sub(/^[^ ]+ [^ ]+ /,"",k); sub(/ files=.*/,"",k); if (k!=prev) print; prev=k}' watch.log
# Used for the update test of 2026-12-13 21:10 (notes/2026-12-12-monitoring.md).
while true; do
  app=$(pgrep -f '/Applications/Hugging Drive.app/Contents/MacOS/' | head -1)
  commit=$(/usr/libexec/PlistBuddy -c 'Print :HDCommit' '/Applications/Hugging Drive.app/Contents/Info.plist' 2>/dev/null)
  # The app's own rclone only: a second rclone (a test's) added a field and shifted the columns.
  rc=$([ -n "$app" ] && ps -axo pid=,ppid=,comm= | awk -v p="$app" '$2==p && /\/rclone$/{print $1; exit}')
  nfs=$(mount | grep -c 'HuggingDrive/hypernet-backup')
  smb=$(mount | grep -c '@127.0.0.1:4455/hd4455')
  tm=$(tmutil status 2>/dev/null | tr -d '\n' | sed -E 's/.*BackupPhase = ([A-Za-z]+);.*/\1/; s/.*Running = 0.*/idle/')
  free=$(df -k /System/Volumes/Data | awk 'NR==2 {printf "%.1f", $4*1024/1e9}')
  files=$(sysctl -n kern.num_files)
  echo "$(date '+%F %T') app=${app:-none} commit=$commit rclone=${rc:-none} nfs=$nfs smb=$smb tm=$tm files=$files free=${free}GB"
  if [ "$files" -gt 150000 ] && [ $((SECONDS - ${last:--600})) -gt 60 ]; then
    last=$SECONDS
    lsof -nP 2>/dev/null | awk 'NR>1 {n[$1" "$2]++} END {for (k in n) print n[k], k}' | sort -rn | head -5 | sed 's/^/  holds files: /'
  fi
  sleep 5
done
