# 2026-12-11: the backup resumed; pauses and what each resume costs

- 01:45 Time Machine's full check (`fsck_apfs -n -x`, launched 18:37) passed after 7 h 8 min; 01:54
  "Found existing volume store ... 2026-12-08-100711.interrupted"; 02:03 "Starting backup pass 1".
  The backup carried on from the interrupted one.
- Every later start ran only the quick check (`fsck_apfs -q -x`, ~0.1 s): 02:36, 03:14, 03:41, 04:32,
  05:06, 05:55, 06:28, 07:00, 08:17. A pause does not bring back the full check.
- But each resume took 10-31 min from "Backup requested" to "Starting backup pass 1" (02:36->02:50,
  03:14->03:26, 03:41->04:12, 04:32->04:48, 05:06->05:37, 05:55->06:07, 06:28->06:40, 07:00->07:10,
  08:17->). Breakdown of 07:00:55->07:10:36: quick fsck 0.1 s; mounting the APFS volume 3 min (still
  reported as phase HealthCheckFsck); setup, local snapshot, IO test (its write test timed out, 60);
  ~5.5 min collecting file-system events since the last attempt (Attempt #33), then copying.
  Copying ran ~13-20 min per cycle before the next pause (15 GB unsent; resume at 10 GB).
- The user saw no sign of progress: the cache size stays at its limit (sent pieces stay cached) and
  the card said only "Paused while uploads catch up". Now: the paused line gives what is still to
  send, the rate (measured from how fast it falls, DrainRate) and the time until the backup goes on;
  the mounted line gives what is still to send; phase HealthCheckFsck reads "Opening the backup disk"
  unless an `fsck_apfs -n` is running ("Checking the whole backup disk (this can take hours)").
  rclone's own core/stats "speed" was 0 for the test's local uploads, so it is not used.
- "More than the full cache": rclone read "20G" as 20 GiB (log "total size 20.000Gi" = 21.5 GB), the
  card shows decimal GB. The limit now goes to rclone as "20000000000B" (checked: rclone accepts it
  and rejects a bad suffix).
- Open: is stop/resume cycling efficient? Uploads keep draining during the 10-30 min of setup, so the
  link stays busy unless the queue empties (10 GB at 10 MB/s = 17 min; setups of 31 min ran it dry).
  Options: a wider gap between pause and resume (fewer resumes), resuming earlier so setup overlaps
  uploading, or a larger cache. Not changed yet.

## Making it behave like a NAS (user, 08:40): plan

- User: default cache 50 GB (done); pausing more than doubles the time; wants writes to "just go" as
  to a NAS; the app is for datasets too (copies larger than the cache); README must be drive-first
  (rewritten: backups are one section).
- A NAS gives backpressure: a write returns when the NAS has it, so a writer slows to the link
  speed. rclone's cache gives none (lesson rclone-vfs-no-write-backpressure), hence the pauses.
- Time Machine path: Samba 4.25.2 (Homebrew) ships vfs_aio_ratelimit: `aio_ratelimit:write_bw_limit`
  (bytes/s, token bucket, burst_mult default 1.5x) delays async writes instead of refusing them.
  Read at connect (vfs_aio_ratelimit_connect -> lp_parm), so a change applies at the next
  Time Machine session; per-op delay capped (DELAY_SEC_MAX). Plan: set it to the measured upload rate
  before each session, keep the pause as a backstop.
- Finder/other apps write to rclone's NFS server directly: no Samba in that path. Options: a small
  rclone patch that makes WriteAt wait while unsent bytes exceed a threshold (custom build, maybe
  upstream with the user's OK), or an explicit upload-folder action that streams to the bucket.
- Upload speed: networkQuality during rclone's ~10 MB/s upload measured 83.5 Mbit/s (~10.4 MB/s)
  more, so the line likely carries ~20 MB/s; rclone uses 4 uploads at once (--transfers 4). Measure
  with rclone idle, then try --transfers 8/16.

## Writes wait for uploads (user chose option 1, 08:50)

- patches/rclone/vfs-write-backlog.patch on rclone v1.76.0: `--vfs-write-backlog SIZE` (off by
  default). WriteBack keeps a running total of the bytes in its lookup map (waiting or uploading:
  _addItem/_delItem/Add's size change); Item.WriteAt calls WaitBacklog before taking any lock and
  waits on a sync.Cond while the total, less the writer's own queued file, is over the limit. Own
  file excluded: files upload whole, so waiting on it would cancel/restart its upload forever.
  Go test TestWriteBackWaitBacklog; rclone's vfscache and writeback tests pass.
- scripts/build-rclone.sh (clone tag, apply patches, go test, go build -> .build/rclone/rclone,
  stamp = release + patch hash); build-app.sh puts it in Contents/Helpers and signs it first;
  Shell.rclone = bundled or checkout build only (stock rclone rejects the option); installer and
  in-app updates install Go with Homebrew if missing.
- App: --vfs-write-backlog = half the cache limit (25 GB at 50 GB). Pause guard stays as backstop.
- Real test (local S3 server, --bwlimit 4M, 12 x 8 MB): on, 16 MiB backlog: copy 20.07 s
  (expected ~20), at most 24 MiB waiting; off: 0.11 s, 72 MiB waiting.
- HF rate limits: docs give none for buckets/S3 (only Hub-wide 429 over 5-min windows). rclone's S3
  backend retries 429 and 503 with backoff. Logs since 12-08: no 429/503 at all (192 x
  "StatusCode: 0" = cancelled uploads). Before raising --transfers, watch for 429.
- Not yet checked live: Time Machine over SMB with writes waiting (SMB timeouts if a wait is long,
  e.g. network down).

## 09:30 the backup failed its check again: the real cause (rclone reload bug)

- After installing 6a642d1 at 09:12 (pause; ~15 GB queued), Time Machine resumed 09:17:55; the APFS
  mount took 9 min and failed (09:27:25), repair fsck (-o -y) "major issue" -> 503; marks set again
  (VerificationState 2, token 0444 at 09:30:39).
- rclone: 19 outer bands "removed cache file as stale (remote deleted)" 09:22-09:29, each queued
  before the restart, re-queued by the reload, "Copied (new)", then dropped on the next open. Same
  sequence as 2026-12-10 08:05 (so NOT the 5-min re-listing; --dir-cache-time made it worse, since
  the bad entries were never replaced by a fresh listing).
- Cause (rclone v1.76): Item.reload closes with storeFn nil and then AddVirtual adds a File with no
  object; after the upload nothing gives that File the object; RWFileHandle.openPending passes
  file.getObject() == nil to item.Open, and _checkObject(nil) with a fingerprint and not dirty
  calls _remove("stale (remote deleted)") -> the file reads as empty/zeros.
- Fix: patches/rclone/02-vfs-reload-object.patch: Item.Object(); openPending uses it when the File
  has none (and sets it on the File). A fix inside _checkObject broke TestItemReloadRemoteGone
  (Open(nil) also means "deleted remotely"), so it is in the vfs layer. Tests: Go
  TestRWFileHandleOpenWithoutObjectAfterUpload (fails without: reads []byte{}), TestItemReloadThenObject;
  Swift testFilesUploadedAfterARestartStillReadBack: without patch 02 all 4 files read back
  different and the log has "stale (remote deleted)"; with it passes.
- Installed (both patches) 09:46. Outer volume fsck -n: OK. Inner volume fsck -n at 09:49 (fresh
  rclone): "Object map is invalid" (oid 0xddf2d78) - unlike yesterday, damage is in what the bucket
  holds or is still served wrong; comparing all 2,556 pieces touched 09:12-09:46 (drive vs direct
  download) to tell which.
- Gotcha: replacing an executable with `cp` over it makes macOS kill it (cached code signature):
  copy to a new name and mv over.

## 10:15 second rclone bug: leftover empty cache copies read as zeros (patch 03)

- Comparing the 2,556 pieces touched 09:12-09:46 (drive vs direct download): every difference is
  one of the 19 pieces dropped at 09:22-09:29; their bucket copies are correct. Through the drive
  they read as 8 MiB of zeros, even with patch 02 installed and after vfs/refresh.
- Cause: the drop left a 0-byte cache file + meta {Size 0, Fingerprint "", Dirty false}.
  RWFileHandle._readAt checked `off >= _size()` (cache file size 0) before openPending, so it
  returned EOF without checking the object; stat gave 8 MiB from the listing, the Mac filled zeros.
  Even when opened, _checkObject's "no fingerprint" branch kept the empty file and
  _truncateToCurrentSize reset the size to 0.
- Fix (patches/rclone/03-vfs-unfingerprinted-cache-file.patch): _checkObject discards a cache file
  with no fingerprint that is not dirty ("stale (no fingerprint)"); _readAt opens before the size
  check. Tests: Go TestItemOpenEmptyCacheFileWithoutFingerprint (read zeros without the fix),
  TestRWFileHandleReadWithEmptyStaleCacheFile (read []byte{} without it); Swift
  testAnEmptyLeftoverCacheCopyDoesNotHideTheFile (fails with rclone 01+02, passes with 01-03).
- Recovery once installed: the 19 pieces re-download on open; the Mac's NFS client may still hold
  zeros for the 18 already read since 09:46 -> remount (the app restart does it). Then fsck -n of
  the inner volume to confirm it is intact, before asking the user to clear Time Machine's marks.
- Gotcha: F_NOCACHE does not make the macOS NFS client go to the server (rclone saw only Lstat).
- 10:29 installed a9f441c (patches 01-03). The 19 dropped pieces now read through the drive the
  same as the bucket (19/19). Read-only fsck_apfs -n of the inner volume started 10:30 (background).
  Next: if it is OK, ask the user before clearing VerificationState / token 0444, then warm and resume.

## 2026-12-11 18:39 -> 2026-12-12: the first full backup with patches 01-03

- 18:39 fsck_apfs -n of the inner volume: OK (8 h 10 min). With the user's approval: VerificationState
  2 -> 0 (original in scratchpad MachineID-before-clear-1211.plist), token 0444 -> 0644; warmed
  (ls bands/ mapped/), tmutil startbackup.
- Opening the disk took 4.5 h (HealthCheckFsck 18:39 -> quick fsck OK 23:08, mounted 23:13).
  Copying 23:27 -> 2026-12-12 09:30: 2,264,722 files, 326 GB, no pauses (write backlog held the
  queue under 25 GB; 11.8 GB waiting at 09:50). Then ThinningPostBackup (deleting old .inprogress).
- rclone overnight: no "stale" drops; 2 HTTP 5xx (one 502 on PutObject retried, uploaded on try #2);
  no 429.
- Gotcha: in zsh, `log` is a builtin; use /usr/bin/log for macOS's log tool.
- 2026-12-12 11:14: thinning done; backup 2026-12-12-093002 recorded, RESULT 0 (the first completed
  backup to the bucket). Thinning took 1 h 45 min.

## 2026-12-12 12:40 UI fixes (user: "says the backup failed"; update notice styling; in-place updates)

- The bucket backup did NOT fail: 12:18 "Successfully completed backing up 11.34 GB", RESULT 0, two
  snapshots. Time Machine rotates through this Mac's three destinations; the other two fail
  (ChamNAS(TimeMachine) not found on Bonjour: RESULT 18; "array" not connected: RESULT 22). That is
  most likely the "failed" the user saw (not confirmed where). The Time Machine card now says when the
  last backup to the drive finished (DriveDetail.readyLine), so another disk's failure is not taken
  for this one's.
- Main window came up blank (no sidebar, no detail; main thread idle) in the installed app, which was
  launched with --background. At launch the app closed its window; now it orderOut()s it and
  applicationShouldHandleReopen shows it. Not reproduced in a demo copy (no window at all on reopen
  there), so the fix is unconfirmed until tried on the installed app.
- Updates: UpdateStrip in the sidebar -> UpdateCard at the top of the detail (Card style, icon,
  bordered-prominent button). Update builds with a determinate bar: Updater.BuildProgress from the
  build's "==> " steps and Swift's "[n/m]"; Shell.run(onLine:) streams lines. When built, the app
  swaps in the new version and restarts by itself (no "Restart to Finish").
- build-app.sh: HD_SCRATCH = own build folder; a build inside `swift test` otherwise waits forever on
  SwiftPM's .build lock (that hung a test for 20 min).
- scripts/demo.sh still uses `rclone` from PATH (Homebrew's) for its test server: fine, but note it.

## 2026-12-12 15:01: 61b8843 installed on the real Mac

- Installed once Time Machine was idle (15:01:43). The app runs 61b8843 with `--background`.
- rclone restarted at 15:01:47 and the drive mounted at 15:04:12. It first worked through about 12 GB still to upload from the 15:00 backup.
- Reopening the app (`open -a`) showed the full window, so the blank-window fix holds on the real install.
- The backup disk opened in about 105 s. The Time Machine card then read "Backing up to this drive. Last backup finished today at 3:00 PM."
- The install script's final `mount | grep -c HuggingDrive` printed 0: the NFS mount appears as `localhost:/ on …/hypernet-backup`, and it had not mounted yet anyway. That 0 is also why the job exited with code 1. Nothing failed.
