#!/bin/bash
# Run the app against a local test server with two sample drives, without touching
# your real drives, keys or Hugging Face. Used for trying the interface and for the
# README screenshots.
#
#   scripts/demo.sh [DIR [--show-add | --show-backup | --show-about]]
#
# DIR defaults to a new temporary folder. The flags open a sheet or the About window at launch.

set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
app="$root/dist/Hugging Drive.app"
[ -d "$app" ] || "$root/scripts/build-app.sh"
dir="${1:-$(mktemp -d "${TMPDIR:-/tmp}/hugging-drive-demo.XXXXXX")}"
mkdir -p "$dir/store/backups" "$dir/store/lab-data"

rclone serve s3 --addr 127.0.0.1:18555 --auth-key demokey,demosecret12345 "$dir/store" \
  > "$dir/server.log" 2>&1 &
server=$!
trap 'kill "$server" 2>/dev/null || true' EXIT
sleep 1

echo "Demo data in $dir. Quit the app to stop."
# Opened through LaunchServices (not run from this shell), so macOS treats the app as
# itself for privacy permissions such as Full Disk Access.
open -W -n -a "$app" --args --demo "$dir" "${@:2}"
