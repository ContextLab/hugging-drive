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
