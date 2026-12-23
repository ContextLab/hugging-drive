#!/bin/bash
# Once a minute: the Mac's load, the busiest program, the VPN program's processor use, the
# uploads rclone finished in that minute, and the time to connect to the bucket's endpoint by
# the default route and by Wi-Fi. To see whether uploads slow down with the load or the network.
# Usage: load-log.sh DRIVE-ID [ENDPOINT-URL]
set -u
log="$HOME/Library/Logs/HuggingDrive/${1:?drive id}.log"; url=${2:-https://contextlab.s3.hf.co/}
connect() { curl -s -o /dev/null --max-time 20 -w '%{time_connect}' "$@" "$url" || true; }
while :; do
    minute=$(date -v-1M '+%Y/%m/%d %H:%M')
    done_=$(tail -n 20000 "$log" | grep -F "$minute" | grep -c 'upload succeeded')
    load=$(sysctl -n vm.loadavg | awk '{print $2}')
    top=$(ps -Aro %cpu=,comm= | head -1 | awk '{c=$1; $1=""; n=split($0,p,"/"); sub(/^ /,"",p[n]); print c"% "p[n]}')
    vpn=$(ps -Ao %cpu=,comm= | awk '/PanGPS/{s+=$1} END{print s+0}')
    echo "$(date '+%Y-%m-%d %H:%M:%S') load=$load vpn_cpu=$vpn uploads=$done_ connect=$(connect) connect_wifi=$(connect --interface en0) top=$top"
    sleep $((60 - $(date +%s) % 60))
done
