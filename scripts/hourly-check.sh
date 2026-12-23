#!/bin/bash
# One hourly check of the drive during a Time Machine backup. Only reads; changes nothing.
# Usage: scripts/hourly-check.sh DRIVE-ID SHARE-NAME
# Needs monitoring/monitor-state.env (LAST_CHECK, RCLONE_PID) and the logs written by
# watch-state.sh, stall-capture.sh, load-log.sh and the kernel log stream.
set -u
ID=${1:?drive id}; SHARE=${2:?share name}
cd "$(dirname "$0")/.." || exit 1
D=~/Library/Logs/HuggingDrive; M=$D/monitoring
source "$M/monitor-state.env"
S=$LAST_CHECK
since() { awk -v s="$S" '$0 >= s' "$1"; }
part() { printf '%s\n' "--- $1"; }

date '+%F %T'; echo "FINAL_DONE=$FINAL_DONE CLOCK_START=$CLOCK_START since=$S"
part health; HEALTH=$(scripts/backup-health.sh "$S"); grep -vE 'TMBackup|array|offline-test' <<<"$HEALTH"
part 'cancelled uploads: 1 = in the queue'
QUEUE=$(scripts/rclone-rc.sh "$RCLONE_PID" vfs/queue)
for f in $(grep '^cancelled, no later upload:' <<<"$HEALTH" | cut -d: -f2-); do
  echo "$f $(grep -c "$f\"" <<<"$QUEUE")"
done
part stalls; since "$M/stall-capture.log"; tail -1 "$M/stall-capture.log"
part 'watcher: last line, states, lowest and highest free GB'; tail -1 "$M/watch.log"
since "$M/watch.log" | grep -oE '(app|rclone|nfs|smb|tm)=[^ ]+' | sort | uniq -c
since "$M/watch.log" | grep -oE 'free=[0-9.]+' | cut -d= -f2 | sort -n | sed -n '1p;$p'
part 'kernel log: last line, APFS errors (all), smbfs timeouts (since)'; tail -1 "$M/kstream.log" | cut -c1-120
grep -cE 'error verifying checksum|Failed to set bits|spaceman_alloc\(\) FAILED' "$M/kstream.log"
since "$M/kstream.log" | grep -c 'smb_iod_sendall: Timed out'
part cache; scripts/rclone-rc.sh "$RCLONE_PID" vfs/stats | grep -E 'bytesUsed|errored|outOfSpace|uploads|CacheMaxSize'
part pace; grep -vE ' keep: ' "$D/backup-pace.log" | tail -1; tail -1 "$D/backup-pace.log"
part 'samba: ignore NBT (all)'; LC_ALL=C grep -ac 'ignore NBT' "$D/$SHARE/log.samba-dot-org-smbd"
part progress
/usr/bin/log show --last 6m --style compact --info --predicate 'process == "backupd" AND category == "CopyProgress"' |
  grep -E 'Progress:|ByPhysicalSize|ByItemCount|Current' | tail -4 | cut -c1-260
part 'backup failed (since)'
/usr/bin/log show --start "$S" --style compact --predicate 'process == "backupd" AND eventMessage CONTAINS "Backup failed"' |
  grep -v '^Timestamp' | tail -3 | cut -c1-200
part 'load against uploads: minutes under 30 uploads, then averages'
since "$M/load.log" | awk '{ split($3,l,"="); split($4,v,"="); split($5,u,"="); split($6,c,"=")
  g = l[2] >= 30 ? "load >= 30" : l[2] >= 15 ? "load 15-30" : "load < 15"
  n[g]++; U[g] += u[2]; V[g] += v[2]; C[g] += c[2]; if (u[2] < 30) print }
  END { for (g in n) printf "%s: minutes %d, uploads %.0f, vpn cpu %.0f, connect %.2f\n", g, n[g], U[g]/n[g], V[g]/n[g], C[g]/n[g] }'
part system; route -n get default | grep interface; tmutil listlocalsnapshots /; uptime
