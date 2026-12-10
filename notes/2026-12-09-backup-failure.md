# 2026-12-09: after the handle-cache fix (commit c666c7c)

- Installed at ~08:36 with Time Machine idle (Running = 0). Live measurements right after:
  bucket mount 8 MB rewrite+fsync 0.06 s + 0.03 s (was ~1.3 s + 1.3 s); backup volume fsync
  0.10-0.27 s, F_FULLFSYNC 0.05-0.22 s (was 4-6 s and up to 26 s).
- A fresh rclone has few handles, so this does not yet prove a long backup stays fast.
  Next: let Time Machine run (it retries on its own schedule) and re-measure after some
  hours; check `/usr/bin/log show --predicate 'process == "diskimagesiod"'` for `-60`.
- Full suite: 27 tests, 26 pass, 1 opt-in skipped. The new test needs its own bucket made
  before the test S3 server starts (`rclone serve s3` caches listings).

# 2026-12-09 ~09:50: failed AGAIN after 12 min (same -60 flush timeout), fresh rclone

- So the handle cache was not the whole story. Time Machine's own image uses 1 GB bands
  (`band-size` 1048522752), so one band flush can carry up to 1 GB down the stack.
- Live measurements: bucket mount sustained 24-116 MB/s (varies with load); backup volume 48
  MB/s, F_FULLFSYNC of 1 GB dirty 9.7 s. Through the live share once: 2 GB at ~1.4 MB/s for
  10 min then a burst, and close() failed with EIO (same shape as Time Machine's failure).
  Samba over a plain local folder: 1 GB + fsync < 1 s. Samba (same settings) over a folder on
  the backup volume: 1 GB in 11.6 s + fsync 3.4 s. The slowdown is intermittent.
- Goroutine dumps from the live rclone (control port, debug/pprof/goroutine?debug=2) during a
  write: every NFS WRITE runs vfs OpenFile -> Item.Open -> _createFile/_save (go-nfs is
  stateless). At the default 32 KB wsize that is ~32k opens + cache-record saves per GB.
  Malwarebytes real-time protection (RTProtectionDaemon, ES client) sat at 62-75% CPU; rclone
  at 99%.
- Fix 2: mount with `-o rsize=1048576 -o wsize=1048576`. Throwaway S3 mount: 2 GB sustained
  19.0 s at 32 KB vs 1.3 s at 1 MB; 1 GB verified by sha256 in the bucket. Test
  testMountMovesDataInLargeRequests checks the kernel's negotiated sizes and an upload.
- Not tested: whether Malwarebytes exclusions would help further (user's decision).
- `log` in zsh is a builtin: use /usr/bin/log.

# 2026-12-09 10:43-13:44: first run with fix 2 (1 MB NFS requests)

- Started 10:43 (`tmutil startbackup --destination 5AE97FEB-...`). Copying from 10:54.
- 13:44: still Copying, 252.9 GB of 1525 GB (34%), 2.79M of 13.7M files, no diskimagesiod
  -60 timeouts. Earlier runs failed 12 min and ~3 h into copying.
- Rate between checks: 1-2 GB/10 min early on (small files), later 25-35 GB/10 min
  (~40-60 MB/s). Time Machine estimated ~5.6 h remaining.
- A second watch runs until the backup ends or fails.

# 2026-12-09 16:07: failed after 557 GB (5 h 13 min copying): the cache filled the disk

- Same -60 flush timeouts in diskimagesiod at 16:07:20. Not the per-request slowness this time.
- rclone's cache: 397 GiB, 100,250 files waiting to upload, "uploading 4" (default --transfers 4).
  `--vfs-cache-max-size 20G` cannot evict dirty files, so the cache grows without limit.
  Internal disk (2 TB container): 99.1% used, 18.7 GB free. A first backup of 1.5 TB cannot fit
  on the disk alongside its own source data.
- Upload rate from the log: ~100-150 bands/min (~7-10 MB/s). Time Machine wrote 40-60 MB/s.
- scripts/upload-throughput.sh (8 MB objects, real bucket, _hd_speedtest/ removed afterwards,
  live rclone also uploading): transfers 4: 2.5 MB/s, 16: 8.7 MB/s, 32: 8.0 MB/s. The uplink
  caps near ~15 MB/s total, so more parallel uploads cannot keep up: writes need backpressure.
- rclone v1.76.0 source (vfs/vfscache): writers block in KickCleaner only on a real ENOSPC from
  the cache filesystem, then wait while the cleaner frees space (uploads make items clean).
  No flag throttles writes by dirty size.
- Draining the backlog at ~8 MB/s: ~14 h. AutoBackup is on (3600 s): the next hourly attempt
  resumes and can fill the boot disk.
- Options: cache on a size-limited volume (APFS quota volume or fixed-size image) so ENOSPC gives
  backpressure (unknown whether Time Machine's flush timeout survives the waits); app pauses
  Time Machine (tmutil stopbackup / startbackup) when the backlog passes a limit; cache on an
  external disk.

# 2026-12-09 ~16:45-17:10: fix 3, unsent data counts against the cache limit

- User: "the cache should be included in whatever limit is in the app (in this case 20GB)".
  User ran `sudo tmutil disable` (automatic backups off) until the fix is in; I stopped the
  16:44 hourly attempt with `tmutil stopbackup`.
- Free space: Finder said 66 GB ("important usage" counts purgeable snapshots/caches); actually
  free was 40 GB (18.7 GB at the failure). The old DiskGuard used Finder's figure and a 5 GB
  floor, so it never fired.
- Tried and ruled out: cache inside a fixed-size disk image (scratch boundedcache.sh, 1 GB
  image, 5 MB/s upload, 3 GB of 8 MB bands with fsync): rclone returned "no space left on
  device" to NFS writes after 124 bands. It waits for space only when opening/resetting files
  (item.go), never in WriteAt.
- rclone's `vfs/queue` control command lists every waiting upload with its size: 93,411 entries,
  370.5 GiB, answered in 0.16 s on the live drive. `vfs/stats` bytesUsed counts uploaded files
  too and refreshes only once a minute.
- Fix: UploadStatus.unsentBytes (sum of vfs/queue sizes). DiskGuard.pace: pause at 75% of the
  limit or < 5 GB actually free (volumeAvailableCapacity), resume a backup it paused at 50%.
  The app stops only a backup running to this drive's destination (tmutil status DestinationID
  vs destinationinfo), and restarts it with startbackup --destination.
- Tests: testUnsentBytesAreCountedUntilUploaded (real mount; macOS adds a 4 KB "._" file per
  file over NFS, so the queue holds 24 MiB + 12 KB for three 8 MB files),
  testBackupPausesWhenUnsentDataNearsTheCacheLimitAndResumesWhenItDrains,
  testTimeMachineDestinationAndRunningBackupAreReadFromItsOutput.
- The 370 GiB backlog must drain (~13 h at ~8 MB/s) before the guard lets a backup run again.
- scripts/rclone-rc.sh PID COMMAND: calls the live rclone's control port without printing the login.

# 2026-12-09 evening: UI changes (49f95bf and after)

- About window, sidebar +/−/Edit with multi-select removal, file-check ETA, Time Machine
  progress from `tmutil status`. The time-remaining parenthesis is left out until an estimate
  exists (user: "estimating..." read oddly).
- The startup "checking files" pass is rclone's own reload (vfs/vfscache cache.go reload ->
  item.reload): one NewObject (HEAD) request per dirty file, sequential, ~12/s. Not resumable
  from the app; files already uploaded are clean and skipped. With the cache limit in force a
  restart checks at most ~15 GB of bands (~1,900 files, ~3 min). User agreed not to build
  "reattach to a running rclone" since checks are now time-limited.
- Installing restarts rclone, so hold installs while a long check runs.

## Overnight log (2026-12-09/10)

- 22:49 baseline: 26,191 files waiting, 219.4 GB; ~75 files/min (~10 MB/s). Plan: install d8de420
  only when the queue is entirely empty (user's instruction), then `tmutil startbackup`.
- 23:40 check: 22,454 files, 188.1 GB (72.5 files/min since 22:51; empty ~04:50). rclone alive, mounted.
  **Free space was 13.4 GiB and falling ~4–5 MB/s while the cache shrank ~16 MB/s.** Cause: the
  local Time Machine snapshots (com.apple.TimeMachine.2026-12-09-104739 and -164415) were taken
  while the cache held the backlog's bands, so every band rclone uploaded and deleted stayed
  pinned by a snapshot; deletes freed nothing and the disk still crept toward full. Fix:
  `tmutil thinlocalsnapshots / 60000000000 4` (no sudo needed) thinned both: free went
  13 GiB -> 253 GiB, and now rises as uploads finish (254.5 GiB at 23:48; 21,832 files, 182.9 GB).
  Likely a contributor to the 16:07 disk-full failure, too. Follow-up for the user: with the
  cache limit, a snapshot pins at most ~15–20 GB of bands, but the app's free-space reading
  (volumeAvailableCapacityKey) excludes snapshot-held space, which macOS frees only under pressure;
  the app could thin local snapshots itself when it pauses for low disk. Not changed overnight.
- 00:40 check: 17,901 files, 150.0 GB (75.8 files/min since 23:48; empty ~04:40). rclone alive, mounted, 284.9 GiB free, no local snapshots.
- 01:40 check: 13,526 files, 113.4 GB (72.9 files/min since 00:40; empty ~04:45). rclone alive, mounted, 317.7 GiB free, no local snapshots.
- 02:40 check: 9,057 files, 76.0 GB (74.5 files/min since 01:40; empty ~04:42). rclone alive, mounted, 352.6 GiB free, no local snapshots.
- 03:40 check: 4,689 files, 39.3 GB (72.8 files/min since 02:40; empty ~04:45). rclone alive, mounted, 386.8 GiB free, no local snapshots.
- 04:40 check: 58 files left; polled until the queue was 0 (04:41; vfs/stats: 0 queued, 0 in
  progress, 0 errored). Installed d8de420 at 04:41:38; new rclone (pid 60523) mounted 04:42:41
  with a short check. Screenshot: drive listed in the sidebar with + / − / Edit at the bottom,
  "Uploading 5 files", Time Machine card "Opening the backup disk…".
- 04:42:55 `tmutil startbackup --destination 5AE9…` exited 0 but no backup ran. backupd log:
  `NAConnectToServerSync failed with error: 61 (Connection refused) for url: smb://hd4455@127.0.0.1:4455/hd4455`,
  `BACKUP_FAILED_TARGETVOL_NOT_MOUNTED (19)`. The app starts Samba only after the sparsebundle
  is attached (attachBackup -> startShare), and the attach was still running. (zsh has a builtin
  `log`; use /usr/bin/log show.) Port 4455 open at 04:43:56; startbackup again at 04:43:58:
  Running = 1, phase MountingDiskImage. Follow-up: the app's own resume (pace -> startBackup)
  could hit the same window after a restart; it should wait for the share to be up.
- 04:43:58 attempt reached MountingDiskImage, then failed 04:45:00: DiskImages2 "Failed to initialize
  IO manager: Failed opening folder for entries reading" and backupd "Sparsebundle ... is damaged and
  missing band 0!" -> BACKUP_FAILED_DISCONNECTED_NETWORK (26). Not damage: read-only listing of
  /Volumes/hypernet-backup Backup/TimeMachine/hypernet.sparsebundle shows 794 bands incl. band 0
  (609 MB), Info.plist band-size 1 GiB; Samba log has no errors. Likely the open timed out (47 s)
  because the cache was cold after the backlog drained (every lookup fetched outer bands from the
  bucket). After listing the folder locally, retry at 04:47:46 got past the mount: HealthCheckFsck.
  Follow-up: the app could warm the image (list bands/ and mapped/) before starting a backup.
- HealthCheckFsck 04:47:46-~05:04 (~17 min), PreparingSourceVolumes, FindingChanges 05:06-05:14,
  Copying from ~05:14. tmutil status: bytes from 0 of totalBytes 1509.1 GB, totalFiles 14,766,771:
  the count restarted at 0. `tmutil listbackups`: "No backups found for host"; SnapshotHistory
  is empty, so the interrupted first backup (557 GB copied by 16:07) never finished. Whether the
  copy skips data already in the image is not yet known: first 4 min copied only ~90 MB (the
  earlier run was also slow at first, 1-2 GB/10 min on small files).
- 05:40 check: Copying, 1.15 GB / 3,291 files copied since ~05:14; 523 files (4.2 GB) waiting to
  upload; 405 GiB free; one local snapshot (2026-12-10-050444, taken when the cache was nearly
  empty, so it pins little). Hourly job cancelled; a live watch continues to see the guard pause.

## Morning summary (2026-12-10)

- Backlog fully uploaded at 04:41 (26,191 files / 219 GB since 22:49, ~73-77 files/min).
- 23:40: the disk was down to 13 GiB and falling because two local Time Machine snapshots pinned
  the deleted cache bands; `tmutil thinlocalsnapshots / 60000000000 4` freed it (253 GiB free,
  405 GiB by morning). Likely part of the 16:07 failure.
- d8de420 installed at 04:41 with an empty queue; drive mounted in ~1 min.
- Backup: first start refused (Samba not up until the image attached), second timed out opening
  the cold image ("missing band 0", not real damage), third (04:47) ran: fsck ~17 min, then
  Copying from ~05:14. Time Machine counts from 0 of 1.51 TB: no completed backup existed, and
  whether it skips the ~557 GB already in the image is not yet known.
- For the user: `sudo tmutil enable` when ready (automatic backups still off).
- Code follow-ups (not done): start backups only after the share is up; warm the image before a
  start; thin local snapshots when the app pauses for low disk.
