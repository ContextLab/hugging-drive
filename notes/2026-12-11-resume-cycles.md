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
