---
name: stress-run-right-after-backup-completes
description: Use when starting a stress, kill or mount test script in this repository while Time Machine backs up through the app.
created: 2026-12-21
origin: project hugging-drive, session ac737400
---
Start a test run only right after a Time Machine backup has completed, behind a waiter that
watches `tmutil status` go from Running = 1 to Running = 0, and keep the run under about 20 minutes.
Do not plan on a fixed hourly start: here the next backup begins 30 to 60 minutes after the last
one completed, so a run started 30 minutes into the gap overlapped a backup. Also read the
kernel's own lines for a failed mount (`/usr/bin/log stream` kept to a file, since default-level
kernel lines age out of `log show` in about 20 minutes): "spaceman_alloc ... Failed to set bits"
one millisecond before backupd's iotest write error explained RESULT 19 where backupd's lines did not.
