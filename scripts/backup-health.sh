#!/bin/bash
# usage: scripts/backup-health.sh [SINCE]   (SINCE: "YYYY-MM-DD HH:MM:SS", default 1 hour ago)
# One look at a Hugging Drive Time Machine setup: the app and its mount, Time Machine's state and
# last result per destination, backups completed to the bucket, Time Machine errors about the
# bucket's share since SINCE, rclone errors since SINCE, and what is waiting to upload.
# Prints "ISSUES: none" or "ISSUES: <list>" as its last line. Reads no secrets (the upload queue
# comes through scripts/rclone-rc.sh, which keeps the control login in variables).
set -u
here="$(cd "$(dirname "$0")" && pwd)"
since="${1:-$(date -v-1H '+%Y-%m-%d %H:%M:%S')}"
plist=/Library/Preferences/com.apple.TimeMachine.plist
app="/Applications/Hugging Drive.app"
issues=()

echo "== $(date '+%F %T') (since $since)"

# App, version, mount
pid=$(pgrep -x HuggingDrive | head -1)
echo "app: ${pid:-NOT RUNNING} commit $(defaults read "$app/Contents/Info" HDCommit 2>/dev/null | cut -c1-7)"
[ -n "$pid" ] || issues+=("app not running")
# The app's own rclone (its child), not any other rclone on the Mac (a test's, 2026-12-16).
rpid=$([ -n "$pid" ] && ps -axo pid=,ppid=,comm= | awk -v p="$pid" '$2==p && /\/rclone$/{print $1; exit}')
mountline=$(mount | grep ' on /Users/[^ ]*/HuggingDrive/' | head -3)
echo "mounts: ${mountline:-NONE}"
[ -n "$mountline" ] || issues+=("drive not mounted")
[ -n "$rpid" ] && echo "rclone: pid $rpid $(ps -o command= -p "$rpid" | grep -o -- '--vfs-cache-max-age [^ ]*')"

# Time Machine now
echo "tmutil: $(tmutil status 2>/dev/null | grep -E 'Running|BackupPhase|"_raw_Percent"|bytes =' | tr -s ' \n' ' ')"

# Last result and completed backups per destination
n=$(plutil -extract Destinations raw -o - "$plist" 2>/dev/null || echo 0)
for ((i = 0; i < n; i++)); do
    name=$(plutil -extract "Destinations.$i.LastKnownVolumeName" raw -o - "$plist" 2>/dev/null)
    result=$(plutil -extract "Destinations.$i.RESULT" raw -o - "$plist" 2>/dev/null)
    last=$(plutil -extract "Destinations.$i.SnapshotDates" xml1 -o - "$plist" 2>/dev/null \
           | grep -o '<date>[^<]*' | sed 's/<date>//' | tail -3 \
           | while read -r d; do date -j -f '%Y-%m-%dT%H:%M:%SZ' -v-0H "$d" '+%m-%d %H:%M' 2>/dev/null \
               || echo "$d"; done | tr '\n' ' ')
    echo "destination $name: RESULT ${result:-?}; last completed (UTC): $last"
    if [ "$name" = "hd4455" ] && [ "${result:-0}" != "0" ]; then issues+=("bucket RESULT $result"); fi
done

# Time Machine errors about the bucket's share since SINCE (other destinations are left out)
tm=$(/usr/bin/log show --start "$since" --style compact \
     --predicate 'process == "backupd" AND messageType == error AND NOT eventMessage CONTAINS "xpc: connection invalid" AND NOT eventMessage CONTAINS "sticky exclusion"' 2>/dev/null \
     | grep -E 'hd4455|127\.0\.0\.1|Backup failed|damaged|missing band' | grep -vE 'TMBackup|ChamNAS|Bonjour' | cut -c1-200)
if [ -n "$tm" ]; then
    echo "time machine errors:"; printf '%s\n' "$tm" | tail -8
    printf '%s\n' "$tm" | grep -qE 'Backup failed|damaged|missing band' && issues+=("time machine reported a failure")
fi

# The errors and finished uploads since SINCE in a live log and in the parts of it that were
# rotated away since then, oldest first (an hour that spans a rotation is in two files).
stamp=$(printf '%s' "$since" | tr '-' '/')
log_lines() {
    local part
    for part in "${1%.log}"-20??-*.log "$1"; do
        [ -f "$part" ] || continue
        if [ "$part" != "$1" ] && [ -z "$(find "$part" -newermt "$since")" ]; then continue; fi
        awk -v s="$stamp" 'substr($0,1,19) >= s && (/ ERROR / || /upload succeeded/)' "$part"
    done
}
last_upload_line() { grep -F " $1: " | grep -E 'upload succeeded|Failed to copy' | tail -1; }

# rclone errors since SINCE
unsent=(); unsent_log=()
for log in "$HOME"/Library/Logs/HuggingDrive/*.log; do
    case "$log" in *-20??-*|*/update.log|*/backup-pace.log) continue ;; esac   # rotated parts are read with their live log
    lines=$(log_lines "$log")
    # rclone cancels an upload when the file changes during it ("context canceled") and sends
    # it again: that is an issue only if no later upload of the file succeeded.
    errs=$(printf '%s\n' "$lines" | awk '/ ERROR / && !/context canceled/' | cut -c1-200)
    count=$(printf '%s' "$errs" | grep -c . )
    canceled=$(printf '%s\n' "$lines" | awk '/ ERROR / && /context canceled/' \
               | sed -E 's/^[0-9\/: ]+ERROR : ([^:]+): .*/\1/' | sort -u)
    resent=0; lost=()
    while read -r f; do
        [ -n "$f" ] || continue
        last=$(printf '%s\n' "$lines" | last_upload_line "$f")
        case "$last" in *succeeded*) resent=$((resent + 1)) ;; *) lost+=("$f"); unsent+=("$f"); unsent_log+=("$log") ;; esac
    done <<< "$canceled"
    echo "rclone errors in $(basename "$log"): $count; uploads cancelled and sent again: $resent; not sent yet: ${#lost[@]}"
    if [ "$count" -gt 0 ]; then printf '%s\n' "$errs" | tail -5; issues+=("rclone errors: $count"); fi
    # A piece still in the upload queue is on its way; one that is not is an issue.
    if [ ${#lost[@]} -gt 0 ]; then echo "cancelled, no later upload: ${lost[*]:0:5}"; fi
done

# Waiting to upload
if [ -n "$rpid" ]; then
    "$here/rclone-rc.sh" "$rpid" vfs/queue 2>/dev/null | python3 -c '
import json, sys
try: q = json.load(sys.stdin).get("queue", [])
except Exception: print("upload queue: no answer"); sys.exit()
print("upload queue: %d files, %.2f GB" % (len(q), sum(i.get("size", 0) for i in q) / 1e9))'
    queued=$("$here/rclone-rc.sh" "$rpid" vfs/queue 2>/dev/null | python3 -c '
import json, sys
try: print("\n".join(i.get("name", "") for i in json.load(sys.stdin).get("queue", [])))
except Exception: pass')
    for ((i = 0; i < ${#unsent[@]}; i++)); do
        f=${unsent[$i]}
        printf '%s\n' "$queued" | grep -qxF "$f" && continue
        # The log was read before the queue: an upload that finished in between has left the
        # queue and is logged now (2026-12-13 05:38, bands/2463).
        last=$(log_lines "${unsent_log[$i]}" | last_upload_line "$f")
        case "$last" in *succeeded*) continue ;; esac
        issues+=("upload of $f cancelled and not queued again")
    done
fi

if [ ${#issues[@]} -eq 0 ]; then echo "ISSUES: none"; else echo "ISSUES: $(IFS=';'; echo "${issues[*]}")"; fi
