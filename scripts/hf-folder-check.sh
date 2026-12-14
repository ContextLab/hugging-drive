#!/bin/bash
# Real Hugging Face check of a folder drive: list a new folder, mount it, write, read back,
# unmount, list again, delete the folder. Keys come from the drive's keychain entries, into
# rclone's environment only; never printed.
# Usage: scripts/hf-folder-check.sh DRIVE-ID OWNER BUCKET FOLDER
# Run 2026-12-13 21:29 against contextlab/hypernet-backup: all steps passed (notes/2026-12-13-folder-drives.md).
set -uo pipefail
id=$1 namespace=$2 bucket=$3 folder=$4   # drive id (drives.json), owner, bucket, a folder name not in use
R='/Applications/Hugging Drive.app/Contents/Helpers/rclone'
endpoint="https://$(printf %s "$namespace" | tr '[:upper:]' '[:lower:]').s3.hf.co"
export RCLONE_CONFIG_HD_TYPE=s3 RCLONE_CONFIG_HD_PROVIDER=Other RCLONE_CONFIG_HD_ENDPOINT="$endpoint" \
  RCLONE_CONFIG_HD_REGION=us-east-1 RCLONE_CONFIG_HD_FORCE_PATH_STYLE=true RCLONE_CONFIG_HD_LIST_VERSION=2
RCLONE_CONFIG_HD_ACCESS_KEY_ID=$(security find-generic-password -s com.contextlab.hugging-drive -a "$id.access-key" -w) || exit 1
RCLONE_CONFIG_HD_SECRET_ACCESS_KEY=$(security find-generic-password -s com.contextlab.hugging-drive -a "$id.secret-key" -w) || exit 1
export RCLONE_CONFIG_HD_ACCESS_KEY_ID RCLONE_CONFIG_HD_SECRET_ACCESS_KEY
S=$(mktemp -d -t hf-folder-check); mkdir -p "$S/mnt" "$S/cache"
echo "== 1. list the new folder before it exists"
"$R" lsf "HD:$bucket/$folder" --max-depth 1; echo "exit $?"
echo "== 2. mount it"
"$R" nfsmount "HD:$bucket/$folder" "$S/mnt" -o locallocks --vfs-cache-mode writes --cache-dir "$S/cache" --vfs-write-back 1s --log-file "$S/rclone.log" --log-level INFO &
pid=$!
for _ in $(seq 1 30); do mount | grep -F "$S/mnt" >/dev/null && break; sleep 1; done
mount | grep -F "$S/mnt" >/dev/null && echo "mounted" || { echo "NOT mounted"; tail -5 "$S/rclone.log"; kill $pid; exit 1; }
echo "entries: $(ls -A "$S/mnt" | wc -l)"
head -c 3000000 /dev/urandom > "$S/src.bin"
cp "$S/src.bin" "$S/mnt/probe.bin" && mkdir "$S/mnt/sub" && echo hello > "$S/mnt/sub/a.txt"
sync; sleep 8
cmp "$S/src.bin" "$S/mnt/probe.bin" && echo "read back from mount: same"
echo "== 3. unmount"
umount "$S/mnt" || diskutil unmount force "$S/mnt"; wait $pid; echo "rclone exit $?"
echo "== 4. list the folder in the bucket, and the bucket top (folder must be there, files must not)"
"$R" lsf -R "HD:$bucket/$folder"; echo "exit $?"
"$R" lsf "HD:$bucket" --max-depth 1 | grep -E "^($folder/|probe.bin|sub/)$"
echo "== 5. read the uploaded file straight from the bucket"
"$R" cat "HD:$bucket/$folder/probe.bin" | cmp - "$S/src.bin" && echo "bucket copy: same"
echo "== 6. delete the folder"
"$R" purge "HD:$bucket/$folder"; echo "purge exit $?"
"$R" lsf "HD:$bucket" --max-depth 1 | grep -F "$folder/" || echo "folder gone"
grep -E 'ERROR|Failed' "$S/rclone.log" | head -5
