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

## Time Machine destination: what the tests with the user showed (evening)
1. `osascript ... with administrator privileges` + tmutil setdestination -> "requires Full Disk
   Access", even when the calling process HAS Full Disk Access (tested from an FDA shell).
2. Time Machine settings pane does not list a disk-image volume ("No Available Time Machine
   Destinations").
3. AuthorizationExecuteWithPrivileges from an FDA process gets past the FDA gate; tmutil then said
   "/Volumes/Backups Backup: Operation not supported (error 45). The backup destination could not
   be added." for an encrypted, NOT case-sensitive APFS sparsebundle whose file is on the rclone
   NFS mount.
4. Untested hypotheses for error 45: needs Case-sensitive APFS (now the default in DiskImage.create);
   or images hosted on a network filesystem are refused; or encrypted images are refused.
   Next test (needs root + FDA; the auto-mode classifier blocked a root script, so the user must
   run it or approve it): local images in APFS / Case-sensitive APFS / HFS+J, then the same on the
   mount, each with `sudo tmutil setdestination -a /Volumes/NAME` from a Terminal with FDA.
5. ~/Library/Application Support/com.apple.TCC/TCC.db does not exist on this macOS 27 install; the
   FDA probe now reads the system TCC.db or lists ~/Library/Safari.
6. FDA grants are tied to the ad hoc CDHash: each rebuild needs the grant toggled again. A stable
   signing identity would fix this and the keychain trade-off (user decision, not made).
7. An app binary started from a shell inherits the shell's privacy permissions; start it with
   `open` (demo.sh does now) to test as itself.
- Defaults per user: menu bar item on, Dock icon off (LSUIElement), both configurable in Settings.

## DECISIVE (2026-12-07 late): macOS 27.2.1 Time Machine rejects every disk image
Root + Full Disk Access (Authorization Services from an FDA shell), `tmutil setdestination -a`:
APFS, Case-sensitive APFS, HFS+J, Case-sensitive HFS+ sparsebundles on the LOCAL disk, and a
case-sensitive APFS one on the bucket mount: all "Operation not supported (error 45). The backup
destination could not be added." So the sparsebundle design cannot be a Time Machine destination
on this macOS, regardless of format, location or the app's permissions.
Remaining supported kinds: a physical local disk, or a network share (the user's TMBackup is
"Kind: Network"). Next idea: a local SMB server (Samba, vfs_fruit, `fruit:time machine = yes`)
sharing the mounted bucket folder; Time Machine then makes its own sparsebundle on the share.
Unknowns: non-root smbd on a high port, xattrs on the rclone NFS mount, Tahoe-era SMB TM bugs.
The encrypted disk image is still useful as a private encrypted volume inside a bucket.

## Network-share route: first results (2026-12-07, late)
- User-level Samba 4.25.2 (brew install samba; binary /opt/homebrew/sbin/samba-dot-org-smbd) runs
  as the normal user with `-F --no-process-group` (plain -F fails: "Failed to create session"),
  smb ports = 4455 on lo0, private/state/lock/pid/cache dirs in a scratch folder, tdbsam user made
  with `pdbedit -a -t -u <user>`, share with vfs objects = catia fruit streams_xattr and
  fruit:time machine = yes. macOS mounts it (mount_smbfs //user:pw@localhost:4455/tm), writes work.
- `tmutil setdestination -a smb://user:pw@localhost:4455/tm` (root + FDA): ACCEPTED, listed as
  "Kind: Network". This is the same idea as the user's QNAP share.
- `tmutil startbackup --block --destination ID` returned at once with "Total copied: 0 bytes";
  no backup ran and Samba logged no connection from Time Machine. Cause not found yet (a third
  run with a proper log filter was waiting on the password prompt when this was written).
- Design if this pans out: app supervises smbd next to rclone; share path = the bucket mount;
  Time Machine makes and manages its own sparsebundle there (its format choice, so it follows
  whatever macOS 28 expects); encryption via Time Machine's own "encrypt backups" option.
  The user's constraint stands: data must live in the bucket, only the bounded cache locally.
- Open: xattrs/locking of smbd on the rclone NFS mount; why the backup did not start;
  storing the share password (keychain); smbd lifecycle; Samba as a new dependency.

## Samba over the bucket mount: not working yet (2026-12-07, ~20:15)
- Folder modes: Homebrew smbd on macOS made every new folder mode 000 until
  `nt acl support = no`, `store dos attributes = no`, `map archive = no`, `map readonly = no`.
  With those, `hdiutil create` of a sparsebundle works on a share over a PLAIN local folder.
- Over the rclone NFS bucket mount the same create fails:
  * fruit + streams_xattr: error 512; fruit's ad_convert trips over the `._name` AppleDouble files
    that the macOS NFS client makes for xattrs.
  * fruit + streams_depot, metadata netatalk/file: 513, ad_pwrite AFP_AfpInfo ACCESS_DENIED.
  * fruit + streams_depot, metadata stream: 513, NT_STATUS_ACCESS_DENIED / INVALID_PARAMETER on
    creates inside the bundle; cause not isolated.
- smbd run with --debug-stdout logs to stdout, not to `log file`.
- `xattr -w` on a plain file through the depot share works (stored under .streams).
- Ideas not tried: an rclone mount that is not NFS for Samba's backing (macFUSE needs a kernel
  extension); running smbd without fruit and letting Time Machine fail or pass on capability
  checks; `fruit:time machine` with `vfs objects = fruit streams_depot` minus catia; finding the
  exact failing create with log level 10.
- Third backup-start diagnostic was cancelled after its password prompt sat unanswered 30 min.

## Samba over the bucket mount: WORKS with xattr_tdb (2026-12-07, ~20:20)
Share section that works over the rclone NFS mount:
  vfs objects = catia fruit streams_xattr xattr_tdb
  xattr_tdb:file = <local file>      (Mac metadata kept in a local tdb, not as xattrs on NFS)
  fruit:metadata = stream ; fruit:resource = stream ; ea support = yes ; fruit:time machine = yes
plus the global permission settings above. Through the SMB mount of that share: hdiutil created
a 20 GB case-sensitive APFS sparsebundle, attached it, 150 MB written, detached, bands arrived
in the bucket (rclone serve s3 store), re-attached read-only, sha256 matched.
`._name` files still appear in the bucket folder (the NFS client's AppleDouble); harmless so far.
streams_depot (even with streams_depot:directory outside the bucket) fails: stream dirs get
marked "lost-…", ACCESS_DENIED. rclone NFS inode numbers are sequential handles, so anything
keyed by inode (xattr_tdb entries) will not survive a remount; consequences not yet tested.
STILL OPEN: Time Machine starting a backup to the share (needs root + the user at the keyboard).

## Time Machine over a local Samba share: how far it gets (2026-12-07, ~21:20)
What makes Time Machine sign in and mount a share served on the same Mac:
- Address it as 127.0.0.1 with an explicit port (4455 here). Apple's SMB client refuses a local
  address on 445/139 ("Failed to open session, error 65") unless the port is given.
- `tmutil setdestination -a smb://user:pw@127.0.0.1:4455/share` stores a System-keychain item
  with port 0, which backupd then cannot find (error 80, BACKUP_FAILED_AUTHENTICATION_ERROR).
  Delete it and add one by hand (root):
  security add-internet-password -U -s 127.0.0.1 -a USER -P 4455 -r 'smb ' -p share \
    -D "Time Machine Network Password" -T <NetAuthSysAgent> -T <backupd> -w PW System.keychain
  NetAuthSysAgent: /System/Library/CoreServices/NetAuthAgent.app/Contents/MacOS/NetAuthSysAgent
  backupd on macOS 27: /System/Library/CoreServices/TimeMachine/backupd
  Path WITHOUT a leading slash, host 127.0.0.1 (my earlier localhost + "/share" + -A did not work).
  Recipe from github.com/djosh34/s3-smb (an S3-backed SMB server for Time Machine, Go, AGPL-3.0).
- With that, backupd mounted the share at /Volumes/.timemachine/127.0.0.1/<id>/bk and ran.
Where it stops now: backupd's write test (.com.apple.TimeMachine.iotest.*) hangs 2 minutes, then
"MountPointValidity ... failed writing". Root cause reproduced without Time Machine:
- On the rclone nfsmount, after rename-while-open, fsync on the open descriptor fails with
  ESTALE (Stale NFS file handle); rclone logs "nfs: Stale handle". Same with
  --nfs-cache-type disk; "symlink cache not supported on darwin".
- Through Samba that becomes: unlink-while-open (client renames to .smbdeleteXXX), then
  F_FULLFSYNC -> ENXIO and close hangs or EACCES. On a share over a plain folder all steps pass.
- `strict sync = no` on the share did not avoid it.
So the blocker is rclone's NFS server semantics, not Time Machine or Samba.
Ways forward (none tried): (a) a mount with real handles under Samba (rclone mount via FUSE-T
or macFUSE); (b) s3-smb, which serves SMB straight from S3 with no mount (third-party, 1 star,
needs Go; not downloaded or run here); (c) fix rename handling in rclone's NFS server upstream.
Leftover to check: backupd's own mount of the test share under /Volumes/.timemachine (root-owned).

## WORKING CHAIN (2026-12-07, 22:04): Time Machine backs up into a bucket
Time Machine -> smb://user@127.0.0.1:4455/bk (user-level Samba, fruit:time machine = yes,
default vfs objects catia fruit streams_xattr) -> folder on a LOCAL VOLUME that is an attached
sparsebundle (APFS, 200 GB limit in the test) -> the sparsebundle's bands live on the rclone
nfsmount of the bucket -> uploaded by rclone.
Why it works: the disk image gives Samba a real filesystem (rename/unlink of open files fine);
the image's band files on the rclone mount are only written in place.
Result: backupd mounted the share, "supports required network capabilities", created its own
<mac-name>.sparsebundle (case-sensitive APFS), FULLFSYNC succeeded, phase Copying; 9.8 GB /
52k+ files in 4 minutes, 10 GB arrived in the test bucket (local rclone serve s3). Stopped by
the script; destination and keychain entry removed. Restore not yet tested.
Needed as root: tmutil setdestination -a smb://user:pw@127.0.0.1:PORT/share ; delete the
port-0 keychain item it makes; add the item with -P PORT -p share (no slash) -T NetAuthSysAgent
-T backupd.
To build: outer image encrypted (the app's existing backup disk, attach -nobrowse), smbd
supervised by the app, share password in the keychain, one administrator step for tmutil +
keychain, 4 TB default limit / 20 GB cache (user's request), restore = attach outer image
read-only then open the inner <host>.sparsebundle.

## State at end of 2026-12-07 (user asleep; no passwords available)
In the app now: ShareServer (Samba supervised by the app, runtime dir in the short per-user temp
folder because Unix socket paths over ~100 chars make smbd exit silently), TimeMachine
.addShareDestination / removeShareDestination / startBackup(port:share:) / progress(),
DiskImage.attach(hidden:) and backupBundles(in:), model wiring, 4 TB default, restore opens the
inner backup images. 20 tests, all passing; testTimeMachineBacksUpIntoTheBucket is opt-in.
OPEN BUG: via the app's code Time Machine is refused with NT_STATUS_WRONG_PASSWORD when the
backup starts (18 attempts within 2 s of setdestination; the setdestination sign-in itself
succeeds). Ruled out: a missing -T path (fixed; it made the keychain add fail in run 1).
Not ruled out: (1) `tmutil startbackup` run as the normal user, where the hand-run test ran it
as root (a different agent may fetch the password, and the entry's access list names only
NetAuthSysAgent and backupd); (2) the path-specific keychain delete leaving Time Machine's own
port-0 entry in a form it does not match (the hand-run test deleted every 127.0.0.1 entry);
(3) the -l label; (4) share name/port. Next run needs root: capture backupd's log with the
app's exact settings, start the backup once as the user and once as root, and dump the
attributes of all 127.0.0.1 entries in the System keychain before and after.
Do NOT read such an entry back with `security find-internet-password -w` from a shell: the
access list excludes `security`, so macOS shows the user a keychain password prompt.

## Wrong-password cause found (2026-12-07, ~23:00)
NetAuthSysAgent log (read by a research agent): the root session caches an NTLM credential keyed
`ntlm:<account>@\127.0.0.1` (no port, no share). 21:05 hand run: cache miss, keychain read, OK.
22:03 hand run: "already have cred for ntlm client", OK without the keychain. App runs (new
password, same account): cached credential used, refused, then "MechType already used" and the
keychain entry found but not used -> error 80. Root diagnostic at 22:54 confirmed: the app's way,
start as user, start as root, and the exact hand recipe ALL failed with the new password.
Fix in code: per-share account name (ShareServer.account = hd<port>) via Samba `username map`
(file `<unix user> = hd<port>`); tested with mount_smbfs (sign-in, files owned by the user,
wrong password refused). A lost share password forces a new port, hence a new name.
NOT yet verified with Time Machine: needs HD_TIME_MACHINE_TEST=1 run (two password prompts).
How to clear the stale cache is unverified (candidates: reboot, `sudo kdestroy -A`).
Also done: sidebar clipping (detail pane min width 560, window min 800, default 860x560);
hook fix in ~/.claude/settings.json lines 462 and 510 (miniforge python), with the user's yes.
Security review items: share server now verifies it owns its port (lsof) and refuses a taken
port; password in tmutil argv still open (try `tmutil setdestination -p` with stdin, needs root).
s3-smb's own test (macOS 15) runs everything as root, relies on -U, no -l, no -D.

## Quit could hang (found and fixed 2026-12-07, ~23:40)
A demo copy did not exit on SIGTERM: rclone's own `diskutil umount force` hung, then the app's
`umount -f` on the dead NFS mount never returned. Fix: Shell.run(timeout:), 20 s limit on the
forced unmount, 60 s on hdiutil detach, and a 75 s watchdog that exits the app on quit or signal
whatever the unmount does. Why diskutil hung in the first place is not known (not reproduced).

## Correction: why quit hung (2026-12-07, ~23:55)
The earlier note blamed diskutil. Real cause, from samples and the TCC log: the app's first file
access on the mounted drive (NSWorkspace.setIcon in giveDriveIcon, and an lstat in imageExists ON
THE MAIN THREAD from a view body) blocks in the kernel until the user answers macOS's
"access files on a network volume" prompt (kTCCServiceSystemPolicyNetworkVolumes). tccd logs
"Failed to match existing code requirement for subject com.contextlab.hugging-drive": ad hoc
signing gives each build a new identity, so each build prompts again. While that access is
pending, unmount (umount, umount -f, diskutil) stalls and the blocked process is unkillable
(state U) until the prompt is answered. Each demo launch of a new build tonight left a prompt on
screen; pids 3626 (demo) and 3679 (umount) are stuck until those are answered or the Mac restarts.
Do NOT launch more demo copies of new builds while the user is away.
Fixes: no drive access on the main thread (cached `images`, looked up off-main; "Mounted" waits
at most 2 s for the first answer); Engine.stop unmounts with /sbin/umount itself (5 s gentle, then
-f, 20 s) and then kills rclone, because rclone's own `diskutil umount force <folder>` targets the
containing volume when the folder is no longer a mount point (seen by hand: "Volume Macintosh HD -
Data on disk3s1 failed to unmount"; never run that by hand on a path not verified as mounted).
Tests: 21 pass; suite ran ~105 s instead of ~55 s after the stuck processes appeared (cause of the
slowdown not proven; the 5 s/15 s gentle-unmount limit made no difference).
A stable signing identity would stop the repeated prompts: user's decision, still open.
README screenshots (all three) retaken from the demo.

## 2026-12-08: app-path Time Machine test PASSED
HD_TIME_MACHINE_TEST=1 swift test --filter testTimeMachineBacksUpIntoTheBucket passed (607 s):
per-share account name fixed the wrong-password refusal. Destination removed by the test; no
leftovers. Still open: a COMPLETED backup and a restore from it; real Hugging Face bucket; signing.

## 2026-12-08: stable signing (user's decision) + leftover destination
User chose stable signing and asked that NEW users get it automatically during setup, with a
notice that they will be asked for their password (signing, and later Time Machine setup).
Done: scripts/signing.sh (self-signed cert "Hugging Drive Local Signing" in its own keychain
~/Library/Keychains/hugging-drive-signing.keychain-db; password generated, stored in login keychain
service hugging-drive-signing; pipefail trap: `tr | head` killed the script, use openssl rand);
build-app.sh signs with it (falls back to ad hoc); install.sh prints the one-time notice.
Designated requirement is now identifier + certificate leaf hash, stable across builds.
Not yet verified: that Full Disk Access survives a rebuild (needs user to grant once, then rebuild).
Also: the e2e test left destination hd14555 (removal ran while backup was stopping; script exited 0).
Removed with user's approval; removeShareDestination now stops backup, retries, verifies, throws.
HF gateway check without keys: https://<ns>.s3.hf.co answers 403 AccessDenied "Signature is
required"; /api/buckets/<ns>/<missing> answers 401.

## 2026-12-08: first real Hugging Face drive and backup

- Bucket `<org>/<bucket>` (private, in a resource group with one member) was added in the installed app and Time Machine began a 1.56 TB first backup to it at about 09:22. Bands were seen arriving in the bucket through the Hugging Face connector; the upload log had no failures. The backup disk is 4.3 TB (`sizeGB: 4000`), cache limit 20 GB.
- Do NOT install a new build while this backup runs: installing restarts the app, which unmounts the drive. Commits after 0cee895 are built and tested but not installed.
- Key refusals, in order, and what each meant:
  - `SignatureDoesNotMatch`: the secret was not the one for that key ID. Refreshing the *token* gives a new `hf_` token, not new S3 keys. The values to enter are what Hugging Face labels "AWS access key ID" (HFAK...) and "AWS secret access key".
  - 404 on listing, with valid keys: the fine-grained token could not see the bucket. Fixed when the user gave the token read+write on the resource group and "Write to resource groups in selected orgs" for the org, then regenerated S3 credentials. Which of the two was required is not known. An empty bucket was ruled out as the cause.
- Hugging Face's new-token form accepts a prefilled address. Checked by hand in a signed-in browser: `https://huggingface.co/settings/tokens/new?tokenType=fineGrained&displayName=...&repos=bucket:<ns>/<bucket>&repoPermissions=repo.write` opened the form and the page rewrote the address with `repoPermissions=repo.access.read`, `repo.content.read`, `repo.write` and `preset=custom`. The parameter list is from hub-docs PR 3145 (open, unmerged on 2026-12-08) and merged huggingface_hub code. No parameter for resource groups was found. No API for creating S3 credentials was found; the web page is the only way.
- NOT yet verified: that a token scoped to the single bucket (what the app's new button prefills) can reach a bucket that sits in a resource group; that the automatic key pick-up works on the real page.
- Each band in the bucket has a 4 KB `._` sidecar file beside it (macOS writes these on a mount without extended attributes), so the object count is double the band count.
- Open: completed backup, then a restore test; Full Disk Access across a rebuild; install of held commits after the backup.

## 2026-12-08: interruption test of the first real backup (result: backup destroyed)

- At 09:33, with Time Machine copying (22.7 GB of 1.56 TB), the installer quit the app. The quit sequence then was: stop smbd, detach the backup disk (force after 10 s), umount, kill rclone. It did not stop Time Machine first.
- After restart the outer disk (`TimeMachine.sparsebundle`, APFS) verified clean, but Time Machine failed at `BackupPhase = MountingDiskImage`. `fsck_apfs -n` on Time Machine's own image (`<mac-name>.sparsebundle` on the share): "om: btn: invalid o_cksum", "Object map is invalid", "found to be corrupt and cannot be repaired". Which layer dropped the writes is not known.
- Fix: `TimeMachine.letGo(port:share:)` runs `tmutil stopbackup` and waits (120 s) for macOS to unmount the share before the share and disk are taken away; used by unmount and quit. Quit timer 75 s -> 240 s. install.sh waits up to 260 s for the app to exit and aborts if it has not.
- NOT fixed: force-quit, crash or power loss mid-backup can still do this. Needs thought (durability of writes through smbd -> APFS image -> NFS -> rclone cache).
- Second finding: with ~5,400 files in the cache rclone took about 4.5 minutes before the drive appeared (it logs "queuing for upload" for each, ~12/s). The app's 45 s mount limit restarted it in a loop (7 times). Now: rclone is restarted only when its log has been quiet for 90 s. The window shows a progress bar counted from the log and `vfsMeta`.
- The cache went to 21 GB against a 20 GB limit: `--vfs-cache-max-size` cannot evict files not yet uploaded.
- A wait written as `mount | grep "localhost:/ on"` was fooled by the test suite's own mount; match the drive's full mount path.
- Still owed: delete the corrupt image and start the backup again (ask first); re-run the interruption test with the orderly quit.

## 2026-12-08 (later): orderly quit verified; re-download thrash against Hugging Face

- Damaged image deleted with the user's approval; fresh backup started 09:53. Image creation took 14 minutes because of the thrash below.
- Thrash: for any file already in the bucket rclone logged "Failed to read last modified", then "removed cache file as stale (remote is different)" and downloaded it again (2,112 stale removals, 189 "failed to download ... invalid argument" in about ten minutes). Added `--vfs-fast-fingerprint --use-server-modtime`. In the first 2.5 minutes after the restart: 26 stale removals, 42 last-modified failures, 0 download errors. Not zero; watch whether they continue.
- Orderly quit test at 10:07:43 with the backup copying (0.76 GB): installer quit the app; Time Machine was stopped and the share released (Running = 0, share not mounted at 10:08:27). `fsck_apfs -n` on Time Machine's image afterwards: volume and container "appears to be OK". Backup restarted at 10:09:43 on the same image, passed HealthCheckFsck and reached Copying in 30 s.
- Still owed: a completed backup; a restore; hard-interruption durability; cache ceiling; clearing cache entries for files deleted from the drive.

- After a crash or force-quit the app's rclone and smbd keep running, and the next launch used to kill them under a possibly running backup. `releaseBackup()` now runs first (letGo, stop leftover smbd, detach the disk). Tested only by the suite's force-quit test without a backup; NOT yet tried with a real backup running. Committed, not installed (backup in progress).

## 2026-12-09: backup failed twice: rclone's NFS handle cache (FIXED in code)

- Time Machine log: 05:09:44 and 08:06:27, Time Machine's own image on the share: `fsync failed
  wih error -60` (ETIMEDOUT) on bands, "irrecoverable I/O error", image dropped. Results:
  BACKUP_FAILED_DISCONNECTED_DISK_IMAGE (70) -> TARGETVOL_NOT_FOUND (18) at 05:10, then
  BACKUP_FAILED_DISCONNECTED_NETWORK (26) at 08:07 after ~3 h. Read the log with /usr/bin/log
  (`log` in zsh is a builtin and fails with "too many arguments").
- Measured on the live rclone (22 h old): 8 MB in-place write + fsync on the bucket mount took
  ~2.5 s (~3 MB/s) with rclone at 100% CPU; a fresh rclone with the same flags and an S3
  backend: 0.05 s. Outer backup volume: fsync 4-6 s per 8 MB, one F_FULLFSYNC 26 s.
- Cause, reproduced: rclone's default `--nfs-cache-type memory` costs each NFS request time in
  proportion to the number of handles given out (one per file touched; the bucket has 64,804
  band entries incl. `._` twins). After listing 25,000 files writes were 4x slower, after
  65,000 ~7x, in ANY folder. `--nfs-cache-type disk` keeps writes flat (0.06 s at 65k).
  It is not folder size: without the listing a 40k folder was fast.
- Listing a big folder stays slow with either cache type (20k: 12 s, 65k: 134-141 s,
  quadratic). Time Machine opens bands by name, so this does not block backups; do not
  `ls` the bands folder on the live mount (took 4 min 44 s).
- Fix: `--nfs-cache-type disk` (handle files under <cache>/serve-nfs-handle-cache-disk; also
  keeps handles valid across an rclone restart). Test testBandWritesStayFastInAFolderOfManyBands
  failed before (0.29 s -> 1.17 s) and passes after (0.34 s -> 0.35 s).
- Also: rclone log reached 1 GB in a day (INFO logs every queued write). Now
  `--log-file-max-size 100M --log-file-max-backups 1`; mount patience treats a shrunken log as
  activity; the startup progress count starts over after a rotation.
