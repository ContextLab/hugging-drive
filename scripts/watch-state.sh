#!/bin/bash
# Log the app, its commit, rclone, the drive and share mounts, Time Machine's phase and free disk space every 5 s,
# to follow an in-app update or a restart. Usage: scripts/watch-state.sh > watch.log &
# Show only changes: awk '{k=$0; sub(/^[^ ]+ /,"",k); if (k!=prev) print; prev=k}' watch.log
# Used for the update test of 2026-12-13 21:10 (notes/2026-12-12-monitoring.md).
while true; do
  app=$(pgrep -f '/Applications/Hugging Drive.app/Contents/MacOS/' | head -1)
  commit=$(/usr/libexec/PlistBuddy -c 'Print :HDCommit' '/Applications/Hugging Drive.app/Contents/Info.plist' 2>/dev/null)
  rc=$(pgrep -x rclone | tr '\n' ' ')
  nfs=$(mount | grep -c 'HuggingDrive/hypernet-backup')
  smb=$(mount | grep -c '@127.0.0.1:4455/hd4455')
  tm=$(tmutil status 2>/dev/null | tr -d '\n' | sed -E 's/.*BackupPhase = ([A-Za-z]+);.*/\1/; s/.*Running = 0.*/idle/')
  free=$(df -k /System/Volumes/Data | awk 'NR==2 {printf "%.1f", $4*1024/1e9}')
  echo "$(date +%T) app=${app:-none} commit=$commit rclone=${rc:-none} nfs=$nfs smb=$smb tm=$tm free=${free}GB"
  sleep 5
done
