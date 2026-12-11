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
