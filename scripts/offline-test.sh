#!/bin/zsh
# Turns Wi-Fi off for a while during a Time Machine backup, turns it back on, and records what the
# app, rclone, the share and Time Machine did. It needs nothing from a Claude session: Wi-Fi comes
# back by itself, also if this script is stopped.
#   scripts/offline-test.sh [MINUTES_OFF=10] [DELAY_SECONDS=60]      DRY=1: do not touch Wi-Fi
# Start it detached:  nohup scripts/offline-test.sh 10 60 >/dev/null 2>&1 &
# If it ever leaves Wi-Fi off:  networksetup -setairportpower en0 on
MIN=${1:-10}; DELAY=${2:-60}; DEV=${HD_WIFI:-en0}
LOG=~/Library/Logs/HuggingDrive/offline-test.log
say() { print -r -- "$(date '+%Y-%m-%d %H:%M:%S') $*" >> $LOG }
wifi() { [[ -n $DRY ]] && { say "DRY: would turn Wi-Fi $1"; return }; networksetup -setairportpower $DEV $1 }
state() {
  local tm=$(tmutil status | awk -F'= ' '/BackupPhase/{gsub(/;/,"",$2);print $2}')
  local run=$(tmutil status | awk -F'= ' '/Running/{gsub(/;/,"",$2);print $2}')
  local nfs=$(mount | grep -c 'HuggingDrive/.* (nfs')
  nc -z -G 2 127.0.0.1 4455 >/dev/null 2>&1 && local smb=1 || local smb=0
  nc -z -G 3 huggingface.co 443 >/dev/null 2>&1 && local net=1 || local net=0
  say "$1 net=$net app=$(pgrep -f 'Hugging Drive.app/Contents/MacOS/' | head -1) rclone=$(pgrep -x rclone | head -1) nfs=$nfs smb=$smb tm_running=$run phase=${tm:-none} free=$(df -g ~ | awk 'NR==2{print $4}')GB"
}
trap 'wifi on; say "Wi-Fi on (exit)"' EXIT
trap 'exit 1' INT TERM HUP
say "=== offline test: Wi-Fi ($DEV) off for $MIN min, starting in $DELAY s"
state before
sleep $DELAY
state before
wifi off; say "Wi-Fi OFF"
end=$(( SECONDS + MIN * 60 ))
while (( SECONDS < end )); do state off; sleep 20; done
wifi on; say "Wi-Fi ON"
for i in {1..90}; do state after; sleep 20; done      # 30 minutes of recovery
say "latest completed backup: $(tmutil latestbackup 2>&1 | tail -1)"
say "=== done"
