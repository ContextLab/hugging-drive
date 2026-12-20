#!/bin/bash
# Read-only check of the Time Machine backup volume inside the bucket's disk image.
#
#   sudo scripts/verify-backup-volume.sh            attach the image read-only without mounting it,
#                                                   run `fsck_apfs -n` on its container, detach
#   scripts/verify-backup-volume.sh --attach-only   (no sudo) only attach and detach, to see that
#                                                   the image opens; checks nothing
#
# It changes nothing on the backup: the image is attached read-only and fsck_apfs runs with -n
# (report only, never repair). It refuses to start while a Time Machine backup runs. While it runs,
# a backup that Time Machine starts will find the image in use and fail once; the app retries.
# The check reads the volume's metadata through the mount, so it can take a long time (hours).
# Output goes to the terminal and to ~/Library/Logs/HuggingDrive/verify-DATE.log of the user who
# called sudo. Reads no secrets.
set -euo pipefail

image="${HD_IMAGE:-/Volumes/hypernet-backup Backup/TimeMachine/hypernet.sparsebundle}"
mode="${1:-check}"

if [ "$mode" != "--attach-only" ] && [ "$(id -u)" != 0 ]; then
    echo "fsck_apfs needs root: run it as  sudo $0" >&2
    exit 2
fi
if [ ! -f "$image/Info.plist" ]; then
    echo "no disk image at $image (is the drive mounted in Hugging Drive?)" >&2
    exit 2
fi
if tmutil status | grep -q 'Running = 1'; then
    echo "a Time Machine backup is running; start this when it is idle" >&2
    exit 3
fi
if hdiutil info | grep -qF "$image"; then
    echo "the image is attached already (a backup starting or ending?); try again in a minute" >&2
    exit 3
fi

# The log is in the calling user's folder, so it is written AS that user, never as root: a root
# write there would follow a link planted in a folder the user (or their programs) controls.
user="${SUDO_USER:-$(id -un)}"
home=$(dscl . -read "/Users/$user" NFSHomeDirectory | awk '{print $2}')
log="$home/Library/Logs/HuggingDrive/verify-$(date +%Y-%m-%d-%H%M%S).log"
as_user() { if [ "$(id -u)" = 0 ]; then sudo -u "$user" "$@"; else "$@"; fi; }
# Created new by the user; fails if anything (a link included) already has that name.
as_user /bin/sh -c 'set -C; : > "$1"' sh "$log" || { echo "cannot create $log" >&2; exit 1; }
wlog() { as_user tee -a "$log"; }              # copy stdin to the terminal and the log
qlog() { as_user tee -a "$log" > /dev/null; }  # copy stdin to the log only
say() { echo "$(date '+%F %T') $*" | wlog; }

say "attaching read-only, not mounting: $image"
out=$(hdiutil attach -nomount -readonly -noverify "$image")
echo "$out" | qlog
dev=$(echo "$out" | awk 'NR==1 {print $1}')
if [ -z "$dev" ]; then
    say "attach gave no device"
    exit 1
fi
trap 'say "detaching $dev"; hdiutil detach "$dev" 2>&1 | qlog; [ "${PIPESTATUS[0]}" = 0 ] || say "detach failed: run  hdiutil detach $dev"' EXIT

# The APFS container is the synthesized disk whose physical store is the image's device.
container=$(echo "$out" | awk '$2 ~ /^EF57347C/ || $2 == "Apple_APFS_Container" {print $1}' | tail -1)
[ -n "$container" ] || container="$dev"
say "image device $dev, container $container"

if [ "$mode" = "--attach-only" ]; then
    say "attach only: nothing checked"
    exit 0
fi

say "fsck_apfs -n $container (report only)"
set +e
fsck_apfs -n "$container" 2>&1 | wlog
rc=${PIPESTATUS[0]}
set -e
say "fsck_apfs exit status $rc (0 = no problems found)"
exit "$rc"
