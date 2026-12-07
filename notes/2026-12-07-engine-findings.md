# 2026-12-07: engine findings and design

Goal (user): a native macOS app that mounts a PRIVATE Hugging Face Storage Bucket as a
drive and sets it up as a Time Machine destination (or restore source). Credentials in the
keychain, automount at login, no error popups, quiet recovery when the network returns.
Copying the whole backup locally is not acceptable (would halve usable disk).

## What was tested (all real, on macOS 27.2.1 arm64)

### hf-mount 0.15.0 (Hugging Face's own mount tool): NOT safe as the write path
- Mounts a bucket over a local NFS server without sudo. `hdiutil create` on it fails
  (error 513: extended attributes return EPERM); an image created locally and copied in
  with `cp -RX` attaches fine.
- Default mode with --advanced-writes: wrote 436 MB into an attached sparse bundle; the
  batch upload failed once on a network error ("Batch upload failed ... aborting flush"),
  was not retried, and on stop the daemon logged "abandoning ~52 dirty inode(s) ...
  Unflushed data for this mount is lost". After remount the data was gone.
  (--flush-shutdown-timeout-ms defaults to 45 s; raising it does not help a crash.)
- --overlay mode: new files are kept in the mount-point directory, but writes to files
  that already exist in the bucket are silently discarded (an append to hello.txt and an
  in-place write to a band both vanished). Unusable for disk-image bands.

### rclone 1.76 nfsmount + VFS cache (chosen engine)
- Hugging Face buckets have an S3-compatible gateway: https://<namespace>.s3.hf.co,
  region us-east-1, path style, ListObjectsV2 only. Docs:
  https://huggingface.co/docs/hub/storage-buckets-s3 (they show rclone, restic, kopia).
  S3 keys (HFAK...) are generated in the web UI from an access token: Settings > Access
  Tokens > token menu > "Generate S3 credentials"; the secret is shown once.
- rclone remote settings from those docs: type=s3 provider=Other force_path_style=true
  list_version=2 upload_cutoff=256M chunk_size=256M.
- Tested against a real local S3 server (`rclone serve s3`), not yet against Hugging Face
  (needs the user's S3 keys):
  - `rclone nfsmount REMOTE:bucket DIR -o locallocks --vfs-cache-mode full
    --vfs-cache-max-size N --vfs-write-back 5s --cache-dir D` mounts without sudo.
  - Without `-o locallocks`, `hdiutil create` fails with "No locks available". With it,
    an encrypted APFS sparse bundle is created directly on the mount and attaches.
  - Wrote 300 MB + 200 small files + an in-place rewrite, detached, `kill -9` the mount
    with 78 band uploads pending. After restart rclone finished the uploads by itself;
    with the cache then emptied and the bucket remounted, all 203 SHA-256 sums matched.
- `rclone nfsmount --daemon` keeps the caller's pipe open (a shell waiting on it hangs);
  run it in the foreground under a supervisor instead.

## Open risks
- Not yet run against the real Hugging Face gateway (speed, redirects, rate limits).
- rclone does not evict files that are not uploaded yet, so a backup that writes faster
  than the uplink can exceed --vfs-cache-max-size until uploads catch up. Needs a guard
  (pause the backup when free disk space is low).
- Each changed 8 MB band is re-uploaded whole. Direct upload measured here: ~2.5-5 MB/s.
- `tmutil setdestination` needs administrator rights; whether macOS 27 accepts the
  attached image as a destination is untested.
- Pricing/terms for hundreds of GB of private bucket storage not confirmed.

## Leftovers from testing
- Private bucket <user>/tm-poc (about 180 MB of encrypted test data) still exists.
- hf-mount installed with Homebrew; rclone was already installed.

## Status at end of first session
- Core (Sources/HuggingDriveCore) written and tested: 10 XCTest integration tests pass
  (`swift test`), using a real local S3 server, real mounts, the real keychain and real
  encrypted disk images. Includes kill -9 recovery and a cold remount of the image.
- Interface mockup (design canvas): https://claude.ai/artifact/W7pkVUFTSqyr42n1G7d9Ba
  Boards: main window, add a drive, Time Machine setup (with recovery key), menu bar + icon.
  Icon per user: light-gray standard drive with the hugging-face emoji.
- Requirements from the user: private buckets only; native macOS app with GUI setup for
  mounting and for adding as a Time Machine destination or restore source; secrets in the
  keychain; automount at login; no error popups; quiet reconnect; screenshots in README.

## Next
1. User reviews the mockup; then build the SwiftUI app (Sources/HuggingDrive) to match.
2. User generates S3 credentials on huggingface.co; run the engine against the real gateway.
3. App bundle + icon build script, login item, disk-space guard that pauses a backup.
4. Test `tmutil setdestination` on the attached image (needs the user's admin password).
5. README with screenshots (capture only the app's own window with sample data), CI.

## App built (same day, later)
- Sources/HuggingDrive: App.swift (scenes, demo mode, signal handling, icon export),
  Model.swift (AppModel: all actions), Views.swift (window, sheets, menu), DriveArtwork.swift (icon).
- scripts/build-app.sh builds and ad-hoc signs dist/Hugging Drive.app (`--install` copies to /Applications).
- scripts/demo.sh runs the app with sample drives on a local S3 server (port 18555);
  `--show-add` / `--show-backup` open a sheet at launch. README screenshots come from this.
- User decisions: icon = the system network-drive icon itself, gray, emoji flat on its face,
  no background plate; menu bar item hidden by default (Settings toggle).
- Found and fixed: SIGTERM left mounts running (now unmounts; NSApp.terminate is refused while a
  sheet is open, so the handler unmounts and exits directly); a force-quit app left an orphan
  rclone (engine now replaces it; test added). 14 tests pass.
- Screenshots: capture the app's own window id with `screencapture -x -o -l <id>`.

## Still to do
- Real run against the Hugging Face gateway (user must create S3 keys and type them into the app).
- Time Machine: `tmutil setdestination -a` on the attached image, one full backup, one restore.
- CI: not set up (tests need rclone, NFS mounts and a keychain on the runner; untried).
- Not notarized; Gatekeeper may warn on other Macs.

## Evening: flows exercised, three real bugs found
- Clicked through the demo app with an accessibility helper (AXUIElement by pid; System Events
  `whose unix id` addressed the wrong copy when two copies of the app ran): add drive via the sheet,
  file written reached the bucket, Time Machine sheet gating works, quit unmounts, relaunch remounts.
- BUG fixed: keychain items made with SecItemAdd are bound to the app's code signature. Ad hoc
  signing changes it on every build, so a relaunch after rebuild froze in init behind a keychain
  prompt. Keychain.swift now goes through /usr/bin/security (-i, secret on stdin). Verified by
  bumping VERSION (new CDHash) and relaunching: drives remounted with no prompt.
- BUG fixed: demo mode created the real login item. LoginItem is now injected; demo and tests use
  their own folder.
- BUG fixed: key finder missed keys inside <input> boxes (caught by the web-view test).
- Added: Get Keys From Hugging Face (WKWebView on the tokens page + finder JS), volume icon on
  mounted drives via NSWorkspace.setIcon (writes .VolumeIcon.icns + two ._ files into the bucket).
- macOS 27 puts a gray plate behind non-squircle app icons; cannot be turned off for the app icon.
- Seen once, not reproduced: an rclone left running after overlapping demo runs were killed.
  The engine replaces such leftovers at the next start (tested).
- Files written from a sandboxed shell get `._name` AppleDouble twins on the NFS mount.
- VERSION is 0.2.0. 17 tests.
