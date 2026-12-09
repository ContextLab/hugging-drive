# 2026-12-09: after the handle-cache fix (commit c666c7c)

- Installed at ~08:36 with Time Machine idle (Running = 0). Live measurements right after:
  bucket mount 8 MB rewrite+fsync 0.06 s + 0.03 s (was ~1.3 s + 1.3 s); backup volume fsync
  0.10-0.27 s, F_FULLFSYNC 0.05-0.22 s (was 4-6 s and up to 26 s).
- A fresh rclone has few handles, so this does not yet prove a long backup stays fast.
  Next: let Time Machine run (it retries on its own schedule) and re-measure after some
  hours; check `/usr/bin/log show --predicate 'process == "diskimagesiod"'` for `-60`.
- Full suite: 27 tests, 26 pass, 1 opt-in skipped. The new test needs its own bucket made
  before the test S3 server starts (`rclone serve s3` caches listings).
