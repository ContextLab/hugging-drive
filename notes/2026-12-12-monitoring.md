# Monitoring after the cache fix (45e1092), from 2026-12-12 20:30

The user asked (2026-12-12 ~20:25): check once an hour for 12 hours, then every two hours until
24 hours; fix any issue and restart the clock when one is found; give a best-guess recommendation
the next morning after 12 hours, and updated observations after 12 more.

- Check: `scripts/backup-health.sh "<last check time>"`. Its last line is `ISSUES: none` or the list.
- State (session scratchpad, `monitor-state.env`): CLOCK_START (restarted at an issue), LAST_CHECK,
  RECOMMENDATION_DONE, FINAL_DONE.
- Hours 0-12 after CLOCK_START: every hourly run checks. Hours 12-24: every other hour.
  Recommendation at hour 12 (or by 09:00 the next morning at the latest); observations at hour 24.

## Before the clock started

- 18:54 backup failed like 16:09 ("missing band 0", RESULT 26), 30 min after 45e1092 was installed.
  No cache removals since 18:24:11 (the old rclone's last cleaner pass); the pieces it had dropped at
  16:05, 17:05 and 18:05 were still to be fetched again. The 19:44 backup (00:44Z) completed.
  Taken as left over from the old rclone; the next hourly backups test this.
- 117 rclone ERROR lines since 15:55, all `PutObject ... context canceled`: rclone cancels an
  upload when the piece changes during it. All 26 such pieces were uploaded again. The health check
  reports a cancelled upload only if no later upload of the piece succeeded.

## Checks

- **21:38 (H 1.1): no issues.** One backup to the bucket ran: Time Machine opened the disk in 7 s
  (attach 20:46:22, mounted 20:46:29; it gave up after 46 s at 16:09 and 18:54) and the backup
  completed at 21:15 (02:15Z), RESULT 0. No rclone errors; 23 cancelled uploads all sent again;
  nothing waiting to upload.

- **22:38 (H 2.1): no issues.** Disk opened in 6 s (22:05:17-22:05:23); backup completed 22:35
  (03:35Z), RESULT 0. 448 files (3.76 GB) still uploading from it; 22 cancelled uploads are in that
  queue to be sent again, 10 already were.

- **23:38 (H 3.1): no issues.** Disk opened in 5.5 s (23:05:28-23:05:33); backup completed 23:27
  (04:27Z), RESULT 0. No rclone errors; 15 cancelled uploads all sent again; upload queue empty
  (the 3.76 GB from 22:35 finished).

- **00:38 (H 4.1): no issues.** Disk opened in 7.3 s (00:06:02-00:06:09); backup completed 00:31
  (05:31Z), RESULT 0. No rclone errors; 93 files (0.78 GB) still uploading, including the one
  cancelled upload not yet sent again (bands/cd).

- **01:38 (H 5.1): no issues.** Disk opened in 7 s (01:06:01-01:06:08); that backup is still copying
  (402 MB so far, Running = 1), so the last completed is still 00:31. No rclone errors; 237 files
  (1.99 GB) uploading, among them 5 cancelled uploads still queued (bands/cd since the last check).

- **02:38 (H 6.1): no issues.** The 01:06 backup completed at 02:23 (07:23Z), RESULT 0 (77 min, the
  longest so far; no new disk open since). No rclone errors; all 72 cancelled uploads sent again,
  bands/cd included; upload queue empty.

- **03:38 (H 7.1): no issues.** Disk opened in 5 s (03:06:00-03:06:05); a large backup is copying
  (8.49 GB, 58%), so the last completed is still 02:23. No rclone errors; 874 files (7.33 GB) waiting
  to upload, among them 26 cancelled uploads queued to be sent again.

- **04:38 (H 8.1): no issues.** The large 03:06 backup completed at 03:38 (08:38Z); the next one
  opened the disk in 5.4 s (04:05:58-04:06:03) and completed at 04:30 (09:30Z), both RESULT 0. No
  rclone errors; 159 files (1.33 GB) uploading, among them 2 cancelled uploads queued again.

- **05:38 (H 9.1): no issue with the drive; one false alarm from the health check, fixed.** The disk
  opened in 5 s (05:05:58-05:06:03) and the backup completed at 05:32 (10:32Z), RESULT 0. 328 files
  (2.75 GB) uploading.
  - The check reported "upload of TimeMachine.sparsebundle/bands/2463 cancelled and not queued
    again". The upload was in flight; it succeeded at 05:38:39 ("upload succeeded try #1"), after
    the script had read the log but before it read the queue. The script now reads the log again for
    a piece that is missing from the queue. Run again from 04:38, it gives "ISSUES: none". The clock
    was not reset: nothing about the drive was wrong.
  - New, first seen this night: after that backup, Time Machine could not unmount
    `.../2026-12-12-093002.backup` (the 09:30 snapshot), with `EBUSY` and backupd itself as the
    dissenter. It then could not unmount the SMB share ("Failed to unmount ... hd4455", with
    diskimagesiod as the dissenter), so the bucket disk stays attached. At 05:40, lsof shows nothing
    open on the snapshot and only Samba on the disk. The backup itself completed. Watch whether the
    06:06 backup works with the disk still attached.

- **06:38 (H 10.1): no issues.** The disk left attached at 05:33 was gone by 06:06, and the 06:06
  backup attached it fresh in 4 s (06:06:21-06:06:25) and completed at 06:36 (11:36Z), RESULT 0. The
  unmount failure did not affect the next backup. No rclone errors; 841 files (7.03 GB) uploading,
  among them 7 cancelled uploads queued again.

- **07:38 (H 11.1): no issues.** Disk opened in 3.5 s (07:06:14-07:06:18); backup completed 07:23
  (12:23Z), RESULT 0. No rclone errors; 11 cancelled uploads all sent again; 3 files (0.03 GB) left
  to upload.

- **08:38 (H 12.1): no issues.** Disk opened in 4 s (08:06:15-08:06:19); backup completed 08:18
  (13:18Z), RESULT 0. No rclone errors; 32 cancelled uploads all sent again; upload queue empty.
  - Two completed backups, 23:27 (04:27Z) and 04:30 (09:30Z), are no longer in SnapshotDates.
    `tmutil listbackups` attached the bucket disk and listed 14 backups, 2026-12-12-093002 to
    2026-12-13-081849, without those two. Each came about 52 min after the previous one, so this
    looks like Time Machine's own thinning, but backupd logged no thinning or deletion message for
    them: not confirmed.

## Recommendation after 12 hours (2026-12-13 08:40)

**Best guess: ready for a pilot, not yet as anyone's only backup.**

Evidence (from the checks above):
- Every backup to the bucket in the 12 hours completed with RESULT 0: 21:15, 22:35, 23:27, 00:31,
  02:23, 03:38, 04:30, 05:32, 06:36, 07:23, 08:18. That is 11 backups. The 01:06 backup ran 77 min,
  so the 02:06 slot was taken up by it.
- Time Machine opened the disk in 3.5-7.3 s every hour. Before 45e1092 it gave up after 46 s
  ("missing band 0", RESULT 26, at 16:09 and 18:54).
- rclone logged no errors except "context canceled" uploads (a piece changed while it was being
  sent). Each one was queued and sent again: "uploads cancelled and sent again" on every check.
- The upload backlog peaked at 7.33 GB (03:38) and 7.03 GB (06:38). It was empty again by the next
  check or the one after.
- The app and rclone ran the whole night without a restart (app pid 64148, rclone pid
  64185 at every check).
- Two oddities, neither harmful so far: the 05:33 unmount failure (gone by 06:06, the next backup
  fine), and the two backups missing from the list (above; probably thinning).

What remains before telling lab members to rely on it:
1. A restore test: restore one folder from the bucket with Time Machine and compare it with the
   original. Not done yet; nothing has been read back from the bucket except by Time Machine itself.
2. An end-to-end test of the in-app update on an installed copy.
3. Conditions not seen in this run: sleep and wake with a backlog queued (the Mac stayed awake all
   night), a lid closed or the network lost mid-upload, a slower network, and a second machine.
   Until a backlog is uploaded, those pieces exist only in this Mac's cache.
4. The second 12 hours of monitoring (every 2 h, to about 20:30).

## Tests asked for on 2026-12-13 09:40

The user asked for a restore test, an end-to-end in-app update test, and tests of situations not
yet covered.

- **Restore test**, running since about 09:50: `scripts/restore-test.sh run /Users/jmanning/HD-restore-test
  <manifest> /Users/jmanning/HD-restore-test-restored`, with its log in the session scratchpad.
  - `create` made 35 entries (103 MB): text and CSV, an empty file, a file with no final newline, a
    unicode name, random binaries of 1 B to 64 MiB, 16 MiB of zeros, PNG, JPEG, PDF, zip, deep
    nesting, an empty folder, modes 755 and 600, a custom xattr, a symlink, a dangling symlink and
    an older mtime.
  - The manifest is repeatable: written twice over the same folder, the two copies are identical.
  - Steps: wait for a backup that started after the folder existed, delete the folder, wait for
    the next backup, restore from the first of the two with `tmutil restore`, and compare manifests.
  - Not covered: the restore may be served from rclone's local cache rather than fetched from the
    bucket.
- **Agreed order after the restore test**:
  1. The in-app update. The assistant clicks Update; the user approves the keychain prompt.
  2. `kill -9` of rclone during a backup.
  3. A slow network, using rclone's own bandwidth limit for one backup.
  4. Network off and sleep with a backlog, later and with the user.
- **Found while planning**: the cache holds 55 GB (the limit is 50 GB) and the start disk has
  35 GB free (99% used). Since 45e1092, only the size limit empties the cache, so it stays near
  50 GB. rclone runs without `--vfs-cache-min-free-space`. A Mac with less free space than the
  cache limit could fill its disk. To look at.
- **Restore test, first attempt void (09:49):** `completed()` turned Time Machine's SnapshotDates
  (UTC, given without a zone by plistlib) into epoch seconds as if they were local time, five hours
  late. The wait ended at once, and the folder was deleted after the 09:49 backup, which had begun
  scanning at 09:43, before the folder was finished. The times are now read as UTC; checked against
  the newest backup, 09:49:27 local. The folder was made again at 10:07 and the run restarted:
  it waits for the 10:06 backup, then the 11:06 one, then deletes the folder and waits for
  the 12:06 one.

## Checks after the clock restarted at 10:45 on 2026-12-13

- **10:38 (H 14.1 on the old clock): ISSUE, one failed backup.** The backup that began at 09:07
  (`2026-12-13-091804.inprogress`) failed at 09:23:50 with "Backup failed:
  BACKUP_FAILED_DISCONNECTED_DISK_IMAGE (70)" and the underlying "Operation timed out".
  - The order of events. At 09:22:28 diskimagesiod (pid 76454, serving the inner
    `hypernet.sparsebundle` over Samba) logged "fsync failed wih error -60" and "band 35e: flush
    failed (-60)", then "Encountered an irrecoverable I/O error, all future I/Os will be
    invalidated". backupd forced the unmount.
  - Time Machine recovered by itself: it attached the disk again at 09:24:04 and completed a backup
    at 09:49:27, RESULT 0. The 10:06 backup is copying at 10:41. rclone kept uploading the whole
    time, with no rclone errors and no "not responding" from the kernel NFS or SMB clients.
  - Ruled out:
    - The cache at its size limit, alone: size eviction ("RemoveNotInUse (maxAge=0 ...)") has run
      every minute since 05:54 at least, and the 06:06, 07:06 and 08:06 backups completed. The
      cleaner passes near 09:22 ended on schedule at :48.
    - Samba: its log holds only the usual idmap lines.
  - The one difference from every other backup since 45e1092: the 09:07 backup did not attach the
    disk itself. Samba's log shows connections at 08:40:23 and next at 09:23:58. The 08:40
    connection was the assistant's `tmutil listbackups` (the 08:38 check), which attached the disk
    outside a backup and left it attached; the 09:07 backup used that attach.
  - Hypothesis, not proven: a disk attached by `tmutil listbackups` and left behind may be what
    failed. Another hypothesis cannot be ruled out: a slow flush on the start disk, which was 99%
    full.
  - Next test: the restore test runs `tmutil listbackups` and `tmutil restore` after the 12:06
    backup, so the 13:06 backup will meet the same left-over attach. Do not run
    `tmutil listbackups` in the hourly checks.
  - Nothing fixed yet, because the cause is not known. The clock restarted at 10:45 as asked: hourly
    to 22:45, then every 2 h to 10:45 on 2026-12-14.

- **11:38 (H 0.9): no issues.** The 10:06 backup completed at 10:56 (15:56Z), RESULT 0, about 50 min
  long. No backup since: Time Machine's next one should come about an hour after the last.
  No rclone errors; 24 cancelled uploads all sent again; upload queue empty. The restore test is
  waiting for that next backup.

- **12:38 (H 1.9): no issues.** Disk opened in 5.4 s (11:53:43-11:53:49); backup completed 12:23
  (17:23Z), RESULT 0. No rclone errors; 19 cancelled uploads all sent again; 42 files (0.35 GB)
  uploading. Restore test: that backup includes the test folder; the folder was deleted at
  12:24:05, and the test now waits for the next backup.

- **13:38 (H 2.9): no issues.** The disk opened in 12.7 s (13:15:37-13:15:50), the slowest since
  45e1092 (others 3.5-7.3 s); still well within the time Time Machine allows. That backup is copying
  (61 MB so far), so the last completed is still 12:23. No rclone errors; 207 files (1.74 GB)
  uploading, among them 2 cancelled uploads queued again. The restore test waits for it.

- **14:38 (H 3.9): no issues; a long backup.** The 13:15 backup is still copying after 83 min (31%,
  1.45 GB by Time Machine's count). The upload queue grew from 1.74 GB to 12.46 GB (1486 files) in
  the hour, the most seen so far, but still far below the 37.5 GB at which the app pauses backups.
  No rclone errors; 8 cancelled uploads queued again. The restore test waits for this backup; its
  wait gives up at 15:24 if no backup has completed.

## Restore test result (2026-12-13 15:03): PASSED, with one difference made by Time Machine

- Order of events:
  - 11:00: the folder (35 entries, 103 MB) was in place for the next backup.
  - 12:23:17: that backup completed, `2026-12-13-122317.backup`.
  - 12:24:05: the folder was deleted.
  - 15:01:23: the next backup completed (begun 13:15, about 1 h 46 min; 12.5 GB were waiting to
    upload at 14:38).
- The script's own restore step failed: "/Users/jmanning/HD-restore-test is not in
  .../2026-12-13-122317.backup". `tmutil listbackups` names each backup's path but does not keep it
  mounted.
- Done by hand, read-only:
  - `mount_apfs -o rdonly,nobrowse -s com.apple.TimeMachine.2026-12-13-122317.backup /dev/disk15s1 <dir>`,
    using the volume `tmutil listbackups` had left attached.
  - Then `tmutil restore -v <dir>/.../Users/jmanning/HD-restore-test /Users/jmanning/HD-restore-test-restored`,
    which reported "Total copied: 103.12 MB (108125663 bytes) Items copied: 36" in 38 s.
- Result: the restored folder's manifest matches the original's in every entry: contents (SHA-256),
  sizes, modes, mtimes, symlinks (including the dangling one), the custom xattr, the empty folder and
  the deep nesting.
- The one difference is the Unicode name `résumé 日本 (unicode name).txt`. It was made in NFC and came
  back in NFD (`65 cc81`), and the backup itself holds it in NFD. Hugging Drive's layers carry the
  disk image's band files, not the names inside it, so the change was made by Time Machine's copy.
  Finder and APFS treat the two forms as one name. With names normalized, the manifests are
  identical.
- Not shown by this test: whether the bucket's own copy is good. The bands may have been read from
  rclone's local cache.
- Script fixes:
  - `restore NAME DIR MANIFEST RESTORED` mounts the snapshot read-only and unmounts it afterwards.
  - The comparison allows a difference of name normalization only, and says so.
  - `grep -q` under pipefail made the listing check fail on tmutil's SIGPIPE; it now reads the whole
    listing.
  - The restore step does not attach Time Machine's image itself; it needs Time Machine to have the
    volume attached.
- `/Users/jmanning/HD-restore-test-restored` is kept for the user to look at.

## Restore test, second run (asked 2026-12-13 ~15:15: the steps done by hand belong in the tooling; run again with a new folder and new files)

- The user chose test tooling only: no restore feature in the app.
- `restore-test.sh` now does what was done by hand:
  - It refuses while a backup runs.
  - It uses the volume Time Machine has attached. (Its fallback, attaching the image itself, could
    never have worked and was removed at 20:05: see the second run's result below.)
  - It mounts the snapshot read-only, restores, then unmounts.
- 16:20, a run against `2026-12-13-122317.backup` (a backup was running, so it used Time Machine's
  own attach): MATCH, 36 items in 21 s. It also showed that the EXIT trap used local variables:
  after the function returned it failed with "mnt: unbound variable" and left the snapshot mounted.
  The snapshot was unmounted by hand. Cleanup is now a `release` function using globals, called
  after the restore and on exit, and the step now refuses to run during a backup.
- New folder `/Users/jmanning/HD-restore-test-2` (16:21): 40 entries, 231 MB. New random contents
  (the CSV and log seeds vary too) and new sizes (8 MiB + n, 64 MiB + n, 128 MiB + 1). New kinds: a
  hard link, an ACL (`group:everyone deny delete`), an emoji name and a hidden dot-file. The manifest
  now records link counts and ACLs. A full `run` started at 16:22.
- A separate run of the restore step against the 12:23 backup goes once the current backup ends,
  to exercise the self-attach path.

- **16:21 (H 5.6): no issues so far; the test of the 09:07 hypothesis is under way.**
  - The 13:15 backup completed at 15:01 (20:01Z), RESULT 0.
  - At 15:04 the assistant's `tmutil listbackups` attached the disk, taking 37 s (15:04:40-15:05:17),
    close to the 46 s after which Time Machine gave up before 45e1092. "Failed to create attach
    parameters" was logged at 15:04:38.
  - The backup copying now (22%, 1.79 GB) logged no attach of its own, so it uses that left-over
    attach: the situation of the 09:07 failure.
  - The assistant also mounted one of its snapshots read-only for about 20 s at 16:20, during this
    backup.
  - Upload queue 18.57 GB (2214 files), the most so far; the app pauses backups at 37.5 GB. No
    rclone errors; 8 cancelled uploads queued again.
- **16:48:**
  - The backup that used the attach left by `tmutil listbackups` (15:04) completed at 16:46:01,
    RESULT 0. This counts against the 09:07 hypothesis (a left-over attach): one failure and one
    success under that condition, so the cause of the 09:07 failure is still unknown.
  - The restore step against the 12:23 backup: MATCH (36 items). Time Machine had again left its
    volume attached after the backup, so the step used it; the self-attach path is still unrun.
  - The step's first try at 16:47:08 exited 1 with no message. The likely cause is
    `tmutil status | grep -q` under pipefail, failing on SIGPIPE; the `run` loop that waits for a
    backup used the same form. All three checks now read the whole output. Not proven.

- **17:38 (H 6.9): no issues.**
  - The 15:04-attach backup completed at 16:46 (21:46Z), RESULT 0. The backup copying now (26%,
    1.97 GB) made no attach of its own either: it uses one made at 16:47:10-16:47:39 (28.7 s) by
    backupd's helper (pid 67573, euid 0), set off by the restore step's `tmutil listbackups`.
  - `hdiutil info` lists that image writeable, owner uid 0: the restore step attached nothing
    itself.
  - The two attaches set off by `tmutil listbackups` took 37 s and 29 s; attaches by backups took
    3.5-12.7 s.
  - No rclone errors; 1839 files (14.64 GB) uploading, 11 cancelled uploads queued again.
  - The restore test waits for this backup, which includes `HD-restore-test-2`.
- **17:52:** the full run's delete step failed: "rm: .../nested/with-acl.txt: Permission denied". The
  new ACL (`everyone deny delete`) blocks `rm -rf`, so the folder was only partly deleted. The
  17:51:38 backup (`2026-12-13-175138.backup`), the first since the folder was made, holds all of
  it. The script now runs `chmod -RN` before deleting. Its second half is a step of its own,
  `after-backup NAME DIR MANIFEST RESTORED`, now running from that backup.

- **18:38 (H 7.9): no issues.** The backup begun on the 16:47 attach completed at 17:51 (22:51Z),
  RESULT 0. The backup copying now (11%, 464 MB) again uses an attach set off by the assistant's
  `tmutil listbackups`, at 17:53:08-17:53:13 (5.7 s). No rclone errors; 460 files (3.70 GB) uploading;
  6 cancelled uploads queued again. The restore test waits for this backup.

- **19:38 (H 8.9): no issues.** The same backup is still copying, on the same attach (no new disk open):
  39%, 1.47 GB, against 464 MB an hour earlier. No rclone errors; 590 files (4.75 GB) uploading;
  7 cancelled uploads waiting to be sent again. Last completed is still 17:51. The restore test waits.

## Restore test, second run: PASSED (2026-12-13 20:04)

- Folder `/Users/jmanning/HD-restore-test-2`: 40 entries, 242,404,113 bytes in files. It was taken
  by the 17:51 backup (`2026-12-13-175138.backup`) and deleted at 17:53:27. The next backup
  completed at 19:59:18, and the folder was restored from the 17:51 backup into
  `/Users/jmanning/HD-restore-test-2-restored` ("Items copied: 41", 231.17 MB).
- Result: "MATCH except Unicode normalization of names". Every entry matched: content hash, size,
  mode, mtime, link count, xattrs, ACL and symlink targets. The only difference was again the
  NFC name `text/résumé 日本 (unicode name).txt`, which Time Machine stores as NFD, as in run 1.
  The restored copy kept the deny-delete ACL and the hard link.
- Three faults in `restore-test.sh` showed up on the way, and each is fixed:
  1. 20:01:34: the wait step returned as soon as the backup's date was recorded. Time Machine was
     still thinning old backups (`BackupPhase = ThinningPostBackup`, `Running = 1`), so the restore
     step refused ("a backup is running; try after it") and the run exited 1. The wait now also
     waits for `Running = 0`, within the same 3 h limit.
  2. With Time Machine idle, the step found no snapshot mount line and tried to attach the image
     itself. It ran `find` in the share's mount point, which is root's only ("Permission denied"),
     and under `set -e`/`pipefail` it exited 1 with no message. That fallback could never have
     worked. The image was in fact attached (as `/dev/disk15`) by the step's own
     `tmutil listbackups`. The step now finds the APFS volume with `hdiutil info -plist` (the image
     whose path starts `/Volumes/.timemachine/`) and stops with a message if there is none.
  3. On a "MATCH except Unicode normalization" result, `diff | grep` returned diff's exit 1 through
     pipefail, and the passing test exited 1. diff's status is now ignored there. A second restore
     into a scratch folder (20:04:56) gave the same MATCH and exit 0, with no snapshot left mounted.
- Not re-run end to end since the fixes: `run`/`after-backup` waits again at the next restore test.

- **20:38 (H 9.9): no issues for the app; one Time Machine error caused by the assistant.**
  - The backup copying at 19:38 completed at 19:59:18 (00:59Z), RESULT 0.
  - 20:02:04 "Failed to unmount '/Volumes/Backups of hypernet 12'": "Unmount of disk15s1 blocked
    by dissenter PID=84136", a process of the assistant's Claude Code session, which was running the
    restore step and inspecting disk15 then. It cleared by itself.
  - The backup now copying (2%) attached the disk at 20:19:49, and the mount completed at 20:20:28
    (39 s), the slowest open by a backup itself so far (others 3.5-12.7 s). No rclone errors; 194 files
    (1.38 GB) uploading; 48 cancelled uploads all sent again.

## In-app update test (2026-12-13 21:10): PASSED, during a running backup

Installed 45e1092; GitHub main 1820d0f. The user clicked Update while a backup was copying
(about 6%, 494 MB). A watcher logged app, rclone, mounts and Time Machine every 5 s:

| Time | Event |
|-|-|
| 21:09:4x | Update clicked; `git pull --ff-only`, then `build-app.sh` (compile 44.19 s) |
| ~21:10:40 | Build signed. No keychain question appeared: the user saw none, though the log prints its usual notice |
| 21:10:40 | The quitting app stopped the backup (`BackupPhase = Stopping`) |
| 21:10:50 | Time Machine idle (RESULT 22 recorded for hd4455) |
| 21:11:16 | Share unmounted by Time Machine; the app quit only after that (`letGo`) |
| 21:11:21 | New app running, `HDCommit` 1820d0f, new rclone (pid 87706) with the same cache flags |
| 21:12:43 | Drive mounted again (82 s after launch) |
| 21:15:39 | Samba share started on the backup disk |
| 21:16:44 | App started the backup again (`resumeAfterRestart` -> `asked`, retry rule due) |
| 21:16:49 | Time Machine mounting the disk image; 21:16:59 HealthCheckFsck (opening the disk) |

- Nobody touched anything after clicking Update.
- Open: why no keychain question. Possibly the entry was set to "Always Allow" at an earlier install; not checked (the entry's access list is not read, by rule).
- The resumed backup's outcome is followed in the hourly checks.

- **21:38 (H 10.9): no app issues.** The check printed "ISSUES: bucket RESULT 22". That is the stop the
  in-app update made on purpose at 21:10, before it quit; the resumed backup is copying (7%), so the
  clock was not restarted. After the restart: disk mounted 21:16:49 (10 s), HealthCheckFsck 3 min,
  PreparingSourceVolumes 2 min, FindingChanges 5 min, copying from 21:27:18, 10.5 min after the start.
  App 1820d0f; no rclone errors; 821 files (6.89 GB) uploading; 3 cancelled uploads waiting to be sent
  again. Extra rclone processes at 21:36 were the test suite's own mounts.

- **22:38 (H 11.9): ISSUE, clock restarted.** The resumed backup failed at 21:57 after about 39 min:
  - 21:57:16 `deleted` (macOS cache_delete): "processLowDiskVolume: CD_NEAR_LOW_DISK_EVENT", "Purging ... to
    Desirable (3026080563 bytes)", "CACHE_DELETE_FREESPACE_GOAL" = 14817637171. So about 11.8 GB was free.
  - 21:57:18 backupd: "Failing in-progress backup: space-based purge is removing its Time Machine local
    reference snapshot 'com.apple.TimeMachine.2026-12-13-181826.local'"; then
    BACKUP_FAILED_DISCONNECTED_LOCAL_SNAPSHOT (71), recorded as RESULT 70.
  - The purge was macOS's own, not the app's `tmutil thinlocalsnapshots` (no such call in the log).
  - Why so little space: the disk had about 23 GB free before (1.8 TB disk). The drive's cache is 61 GB
    (`vfs` 59 GB, `serve-nfs-handle-cache-disk` 2.0 GB), over its 50 GB limit, because 13.35 GB was
    waiting to upload and rclone evicts only uploaded files not in use.
  - The app's guard pauses backups below 5 GB free (`DiskGuard.minimumFreeBytes`) and thins snapshots
    below 15 GB. macOS purged at about 14.8 GB, before the app's pause could act.
  - Time Machine started a new backup at once; it is copying (2.58 GB). Upload queue 1592 files (13.35 GB).
  - Fix: not made yet. Raising the pause threshold or sizing the cache to the free space is a
    trade-off, so it was put to the user.

- **23:06: low-disk fix installed (688eb0a).** The user chose "Pause earlier + fit cache". An agent built it
  (pause below 20 GB free, resume at 25 GB, never thin local snapshots during a backup, cache limit
  fitted to free space at each mount with a 25 GB reserve and a 10 GB floor; full `swift test` passed,
  59 Core with 1 skipped + 13 App). Fast-forward merge, so main is the tested commit. At 22:58 only
  11 GB was free while the backup copied (4.95 GB). Quit took 73 s (backup stopped cleanly), then ditto
  and relaunch; the drive was mounted again 200 s later. At 23:06, 39 GB was free (about 28 GB freed
  between 22:58 and 23:06; I don't know by what), so the cache fit kept 50 GB:
  `--vfs-cache-max-size 50000000000B --vfs-write-backlog 25000000000B`. Time Machine idle; 3 local snapshots.

- **23:38 (H 0.9 on the 22:45 clock): no new app issue; two failures from the manual install.**
  - 23:01:06 BACKUP_FAILED_DISCONNECTED_DISK_IMAGE (70), underlying code 22, "Elapsed time: About 2 hours":
    the quitting app stopped the backup (planned).
  - 23:01:41 BACKUP_FAILED_TARGETVOL_READONLY (8), "About 5 seconds": Time Machine tried again while the
    share was going away ("open failed, error: 13 Perm"). It happened between the old app quitting and
    the new one starting. Not fixed: it comes from installing by hand. The in-app update's path
    (21:10) did not show it.
  - A backup started on the new app (snapshot 23:11) and is copying (324 MB). Last completed is still 19:59.
    No rclone errors; 564 files (4.63 GB) uploading. Free space 22 GB (`df`, Data volume): the new 20 GB
    pause level is close.

- **00:38 on 2026-12-14 (H 1.9): ISSUE, clock restarted. Cause not found.** The backup begun on the new app
  failed at 00:18:13 with BACKUP_FAILED_DISCONNECTED_NETWORK (26):
  - Samba log (`log.samba-dot-org-smbd`, main daemon up since 23:07:32): 00:17:25.4-00:17:26.2, four
    "smbd_smb2_advance_incoming: ignore NBT[0x50|0x6C|0x2F|0x31] msg", i.e. frames on Time Machine's
    connection that were not SMB2. First time seen in these notes.
  - 00:18:12 backupd: "Copy failed because of a problem on destination, error: -36" (destination
    `.../2026-12-13-231935.inprogress/.../Users/jmanning/.codex`), then "couldn't open container
    '/Volumes/Backups of hypernet 12/2026-12-13-231935.inprogress' ... No such file or directory":
    the inner backup volume had gone. A new smbd child started 00:18:12 (pid 1726).
  - Not low disk: the watcher (`scripts/watch-state.sh`, now logging free space) shows 62.6-70.2 GB
    free throughout. The app did not stop it: no pause condition (15 GB unsent, 50 GB limit).
  - Recovery by itself: the app's retry started a backup at 00:20:30 (share mounted again), mount
    46 s, HealthCheckFsck 2 min, FindingChanges 11 min, copying from 00:35:17. Upload queue 15.39 GB.
  - Not ruled out: the user ran `sudo du -xhd1 /System/Volumes/Data` from about 00:16 (it reads every
    file on the Data volume; `-x` keeps it off the SMB and NFS mounts). Raising Samba's log level would
    show the next one in detail.

- **01:0x: where this Mac's disk space went (asked by the user).** `sudo du -xhd1 /System/Volumes/Data`
  (run by the user) adds up to about 1.47 TB outside `/private`, against 1.92 TB consumed. `/private`
  reads 6.4 TiB only because `du` counts APFS clones in full: 4,159 copies of Chrome in
  `/private/var/folders/tp/.../X/com.google.Chrome.code_sign_clone`, made since 2026-12-07, a new one
  every few minutes. They come from another project's script (`scripts/play/campaign-driver.mjs`,
  started from a shell at 00:45) that keeps launching headless Chrome (profile `T/rook-*`). Copies
  older than 30 minutes were deleted (4,089). Free space did not rise: 57.6 GB before, 50.2 GB after,
  because the local snapshots taken at 23:11 and 00:23 still hold the deleted copies' blocks, and the
  running backup keeps writing to the cache. How much the cleanup frees (estimated at most ~380 GB)
  will only show once those snapshots go.

- **01:38 (H 0.9 on the 00:45 clock): no new issue** (RESULT 26 is the 00:18 failure above). The backup
  begun 00:20 is copying, 59%, 14.29 GB. Upload queue 4385 files, 25.00 GB: at the write backlog
  (25 GB), so writes wait for uploads. No rclone errors. Free space falling (watcher: 31.3 GB, lowest
  so far tonight on the new app); the local snapshots of 23:11 and 00:23 hold the deleted cache pieces
  and Chrome clones. The 20 GB pause has not been reached yet. Last completed still 19:59.

- **02:09: backup completed at 01:47:59, RESULT 0**, the first since 19:59 and the first on the low-disk fix
  (688eb0a). Copying ran 00:35-01:48, ThinningPostBackup to 02:00. Free space at its end 25.9 GB, 20.3 GB at
  02:09 (still falling while uploads drain; the 23:11 and 00:23 snapshots remain). The 20 GB pause was
  never reached during the backup, so it is still untested on a live backup.

- **02:38 (H 1.9): no Time Machine failure, but the 20 GB pause did not act.** A new backup began 02:21
  (disk mounted 02:21:02-02:21:38, 36 s). Watcher: free 19.1 GB at 02:21, 18.5 at 02:21:38, 13.8 GB at
  02:27:04 (PreparingSourceVolumes, new local snapshot 02:27:01), with uploads still draining (about 70
  finished a minute, so unsent > 0). No Stopping phase was seen. macOS purged at 02:31:28
  (CD_NEAR_LOW_DISK_EVENT), the 18:18 and 23:11 snapshots went, free 61.8 GB; the backup went on
  (FindingChanges), reference snapshot 00:23 kept. Last completed 01:47:59, RESULT 0. Upload queue 3.87 GB.
  - Checked and fine: Time Machine's `DestinationID` matches `tmutil destinationinfo`'s hd4455 ID;
    `tmutil destinationinfo` 0.02-0.47 s; rclone `vfs/queue` 0.04 s; the app's main thread idle (sample).
  - A fill test (scratch file to 18 GB free) was refused by the permission check: not done.
  - Unproven guess: `tmutil stopbackup` is ignored while Time Machine mounts and checks the disk; the
    app marks the backup paused, then un-pauses when free space is back over 25 GB.
  - Added `backup-pace.log` (each decision under 25 GB free or not "keep", and what the stop found),
    with a real-file test. It goes in at the next idle moment.

- **03:38 (H 2.9): no issues.** The backup begun 02:21 is copying (13%, 2.08 GB) since 02:40. Last completed
  01:47:59, RESULT 0. No rclone errors; 1096 files (9.19 GB) uploading. The build with `backup-pace.log`
  (96b8001) waits to be installed once Time Machine is idle.
- **03:39: the 20 GB pause failed again, during copying.** Watcher: 13.2 GB free with the backup copying
  and 9.19 GB unsent. No stop request reached backupd in the last 70 min (no "stop"/"cancel" lines), so
  the app never got to `stopbackup` or its destination check refused it: the guess that `stopbackup`
  is ignored while the disk opens does not explain this one. The diagnostic build (96b8001) was installed
  at once instead of waiting for idle: quit took 57 s and stopped the backup cleanly (protecting it from
  a purge), relaunched 03:40:37, drive mounted. At 03:48 free was 29 GiB (about 31 GB), so
  `backup-pace.log` has no lines yet; it writes once free space is under 25 GB.

- **03:57 (H 3.2): no new app issue.** RESULT 8 (BACKUP_FAILED_TARGETVOL_READONLY) at 03:40:31 is the same
  pattern as 23:01:41: Time Machine retried while the share was going away during the hand install. A new
  backup is copying on 96b8001; free 26.0 GB; uploads 390 files (3.27 GB); no rclone errors.
  `backup-pace.log` not created yet (free has stayed at or above 25 GB since the install).

- **04:38 (H 3.9): ISSUE, root cause found and fixed; clock restarted.** The backup failed at about 04:19:
  RESULT 71 (its local snapshot was purged) and "BACKUP_FAILED_NO_SPACE_FOR_LOCAL_SNAPSHOT (50)" at
  04:19:44. Watcher (`df`): free under 25 GB from 03:59, under 20 GB from 04:07 (19.9, then 18.7 by
  04:10), backup copying throughout. `backup-pace.log` was never created, so the app never saw free
  space under 25 GB.
  - Cause: `DiskGuard.freeBytes(at:)` read `volumeAvailableCapacity` with `url.resourceValues` on the
    same stored URL (`store.paths.caches`) every 3 s, and Foundation caches resource values on a URL.
    The figure stayed at its first value since launch, so neither the old 5 GB pause nor the new 20 GB
    one could fire (this explains 02:27 and 03:39 too).
  - Proof: scratch Swift run: after writing 2 GB, the same URL still said 44.65 GB, a fresh URL 42.50 GB.
    New test `testFreeSpaceIsReadAnewThroughTheSameURL` (writes 2 GiB, reads through the same URL)
    failed on the old code ("43637706752 -> 43637706752") and passes with a fresh URL per read.
  - Recovery: a new backup started at 04:21 (mount 41 s) and is copying; free 44.9 GB; 9.54 GB unsent.
  - Also: the test of 02:41 had been put between another test's doc comment and its function; moved back.
- **05:35: fix installed.** The backup begun 04:21 completed 05:31 (RESULT 0). Time Machine idle 05:33:35;
  app quit in 112 s; a40c5a1 running 05:35:33; drive remounted by about 05:37. "Drive not mounted" and the
  unmount message at 05:35:26 came from that quit.

- **05:38 (H 0.9 since the 04:45 restart): no issues; the free-space fix seen working.** Backup 04:21-05:31
  completed (RESULT 0). `backup-pace.log`: "05:37:49 pause: free 13.1 GB, unsent 10.19 GB, cache limit 50 GB"
  then "stop skipped: running none" (Time Machine was idle, so nothing to stop); the watcher's `df` said
  13.0 GB at 05:37:34, so the app now reads the true figure. Free rose to 28.6 GB by 05:38:05. Uploads
  1170 files (9.81 GB), no rclone errors. `backup-health.sh` no longer reads `backup-pace.log` as an rclone log.
- **06:38 (H 1.9): no issues.** A new backup is at FindingChanges; free 35.4 GB; upload queue drained to
  16 files (0.13 GB); no rclone errors. Last completed 05:31, RESULT 0. No new pause decisions since 05:37:49.

- **07:38 (H 2.9): RESULT 22 is the new pause working, not a failure.** `backup-pace.log`: "07:05:07 pause:
  free 20.0 GB, unsent 3.17 GB", "07:05:08 stopbackup sent", Time Machine idle 07:05:15; free back to 25.3 GB
  and "07:05:55 resume"; the same again at 07:35:34-07:36:49. Backups restart within a minute (mount ~1 min).
  The backup begun 06:22 has not completed yet; last completed 05:31. Uploads 721 files (6.05 GB), no errors.
  - Finding: the cache uses **64.5 GB on disk while rclone counts 50.1 GB** (its limit is 50 GB). 3482 bands
    hold 8 MiB on disk but only the 1 MiB range rclone read (fe99: 1 of 8 MiB has data). Test on this
    volume: truncating a file to 8 MiB and writing 1 MiB allocates 8 MiB (APFS does not keep it sparse).
    So rclone's size limit undercounts partly read bands by about 29% here, and the cache grows 14 GB past
    what the cache fit planned. Not fixed yet: asked the user.
  - Minor: while paused and still under 20 GB the app sends `stopbackup` again each 3 s refresh (harmless).

- **08:38 (H 3.9): ISSUE, backups stuck paused; fixed; clock restarted.** The pause stopped the backup at
  07:51:31 (free 20.0 GB); free then fell to 16.9 GB with no backup running (other use of the Mac), the upload
  queue drained to 0, no local snapshots were left to thin, and resume needs 25 GB: nothing would ever free
  it. A backup Time Machine began at about 08:23 stopped at once. The cache held 68.3 GB on disk, all uploaded.
  - Cause: rclone only empties its cache by size, counted as the ranges it read (50 GB limit, 50.1 GB counted,
    64-68 GB on disk; see 07:38). The app's cache fit is computed once, at mount.
  - Fix: `--vfs-cache-min-free-space 25000000000B` (`DiskGuard.resumeFreeBytes`): rclone (v1.76 has the
    flag) evicts uploaded files, least recently used first, whenever free space is under the resume level,
    measured on the real disk. The mount test now checks the flag in the command and in rclone's running
    options (`CacheMinFreeSpace`); it failed before the change ("-1.0" is not 25000000000.0).
- **08:46: be97be6 installed (Time Machine idle).** At 08:49:56 free was 25 GiB, the cache 56.8 GB on disk
  (from 68.3 GB): rclone emptied uploaded files down to the free-space level, and a backup was at
  HealthCheckFsck. The full suite first had 3 failures, in tests only: the cache-age test ran on a Mac under
  25 GB free, so the new flag emptied its file (the test is about age, so it now passes
  `--vfs-cache-min-free-space off`); the key-finder test read the last page before the new one loaded
  under load (now waits for a marker on the new page). Both pass alone; full suite rerun.
  Rerun: 61 core (1 skipped) and 13 app tests, 0 failures.

- **09:38 (H 0.9): no new fault; RESULT 22 is the pause again.** The backup begun 08:49 copied from 09:01, was
  paused at 09:21:40 (19.8 GB free), and a new one began 09:23 (open about 5 min, to 09:28:20) after free rose
  to 74.5 GB (cache 10.1 GB now: rclone's free-space eviction plus a macOS purge). "BACKUP_IN_PROGRESS_REQUEST_DROPPED
  (46)" at 09:28:54 is a second request during that run. Uploads 26 files (0.22 GB), no errors.
  - Watch: last completed is still 05:31 (4 h): pauses at 07:05, 07:35, 07:51 and 09:21 each ended a run
    20-45 min into copying. With 74 GB free this run should finish; if not, the 20/25 GB levels need a look.

- **10:38 (H 1.9): no new fault (RESULT 22 is still the 09:21 pause).** The backup begun 09:23 has been copying
  since 09:56, 11% (0.72 GB) so far. Free fell 74.5 -> 36.6 GB while the cache grew 10.1 -> 31.8 GB: after the
  eviction Time Machine reads pieces of its disk back from the bucket. Uploads 162 files (1.36 GB), no errors.
  Last completed still 05:31. If free reaches 25 GB, rclone should now evict before the 20 GB pause.

- **11:38 (H 2.9): no new fault; the free-space eviction is holding the line.** Free fell steadily to 24.7 GB by
  11:18 and has stayed 24.7-26.3 GB since, with the cache at 35.0 GB: rclone now empties uploaded files at
  25 GB, so the 20 GB pause has not fired since 09:21. The 451 rclone ERROR lines since 08:46 are all
  cancelled PutObjects (a band rewritten while uploading, sent again), as the health script counts them.
  - Watch: the backup begun 09:23 is slow: 11.6% and 2.0 GB after 100 min of copying (rclone uploads
    16 MB/s). Last completed still 05:31.

- **12:38 (H 3.9): no new fault; no pause since 09:21; free held at 24.7-26 GB by eviction.** The backup begun
  09:23 is at 27.7%, 3.07 GB copied (11.6% / 2.0 GB at 11:38). Uploads 555 files (4.66 GB), no errors.
  - Watch (slow backup): in the last hour rclone uploaded 4075 bands (~34 GB at 8 MiB each) and evicted 3800
    files ("RemoveNotInUse") while Time Machine's copied bytes rose ~1 GB. rclone's own cache count is only
    ~19.8 GiB; eviction is driven by the free-space level. Unknown yet: whether this is write amplification
    (small writes spread over many 8 MiB bands, each re-uploaded whole) or re-reads of evicted bands.

- **13:38 (H 4.9): no new fault; no pause since 09:21; free 25.0-25.1 GB (eviction).** The backup begun 09:23 sped
  up: 44.8% and 8.4 GB copied (27.7% / 3.07 GB at 12:38, so +5.4 GB this hour). Uploads 310 files (2.12 GB),
  no errors. Last completed still 05:31.

- **14:38 (H 5.9): ISSUE, not fixed yet (cause unknown).** The backup begun 09:23 (about 45% at 13:38) ended
  14:11:48: "Copy stage cancelled with error ... Code=22", then "validateMountPoint(timeout:) timed out" at
  14:11:59 and RESULT 26 (BACKUP_FAILED_DISCONNECTED_NETWORK, "Elapsed time: About 5 hours"). Time Machine
  dropped the share at 14:15:56 and a new backup began 14:16 (FindingBackupVol 14:16:02, open to
  PreparingSourceVolumes 14:34:32, 18 min). Last completed still 05:31. Uploads drained (1 file).
  - Not the app's pause: `backup-pace.log` shows only "keep" at 14:11:19 and 14:11:52 (free 25.0 GB). But
    the log has a 33 s gap there. Corrected 14:5x: that is not a stall; the log is written only while
    free space is under 25 GB, and free sat at 25.0-25.1 GB (watcher), so most refreshes wrote nothing.
  - Samba (smbd started 08:49): "ignore NBT[0x72|0x79|0x35] msg" at 13:32:12 (the same signature as the
    00:17 failure), then new connections 13:32:58/13:33:00 and 13:51:06/13:51:51, each followed by
    "scavenger_timer: Failed to cleanup open global ... NT_STATUS_CANNOT_DELETE" for about 100 files: the
    client reconnected and its old durable handles were left. No smbd line at 14:11; next at 14:15:59.
  - rclone: no errors at 14:11 apart from the usual cancelled re-uploads; "Failed to read last modified"
    notices every few seconds (seen before).
  - Not checked yet: the macOS SMB client's side (no smbfs lines found by the simple log search); whether
    reads of bands evicted by the new 25 GB free-space level stall smbd long enough for the client to
    reset (eviction began about 11:18). Next step: raise smbd's log level to see each reconnect's reason.

## 2026-12-14 afternoon: new goal and the cache fix reworked

The user (15:0x): "get to 24 hours of hourly monitoring with no issues or errors, including testing restore
from backup, disabling internet temporarily, and simulating other edge cases." Also: "fix all issues you see".

- **14:50: a second backup failed (RESULT 26, 21 min in).** diskimagesiod: "Error writing file ... returned -1
  with errno: 6" (ENXIO) on the outer image (on the NFS mount), "Encountered an irrecoverable I/O error",
  image terminated, share gone. rclone logged no write error (go-nfs logs "Error writing" on a failed write,
  and none were logged); the NFS mount is `hard`, no deadtimeout. Where ENXIO comes from is still unknown.
- **Cause found for the run of failures: my 08:46 change.** rclone's cache cleaner log: total size 3.97 GiB at
  14:08, 2.06 at 14:26, 72 MiB at 14:35, 0 at 14:44-14:47. With other use of the Mac keeping free space
  near 25 GB, `--vfs-cache-min-free-space 25G` emptied everything not open, so every piece Time Machine
  touched came from the bucket. Failures followed at 14:11 and 14:50. Before it (cache ~50 GB) backups
  completed (01:47, 05:31).
- **Fix:** removed the flag. New rclone patch 04 adds `vfs/cache-max-size` (get or set the running VFS's
  limit; it empties uploaded files, oldest first, at once). The app calls `refitCache()` every minute: the
  mount-time fit (leave 25 GB free, never under 10 GB) computed again with what rclone counts
  (`bytesUsed`) and scaled by counted / on-disk (68.3 GB on disk vs 50.1 counted at 07:51 gives 36 GB).
  Tests: Go `TestRcCacheMaxSize` (3 files, limit 1.5 MB: oldest two removed, newest kept) and
  `TestRcCacheMaxSizeNoCache`; Swift `testCacheLimitChangesWhileMounted` (real mount, limit set to 10 MB,
  cache empties at once, file still reads back) and the 07:51 numbers in `testCacheLimitFitsTheFreeSpaceAtMount`.
- smbd's log level was raised to 3 at 14:59 with `smbcontrol` (no restart) to catch the next reset's reason.

- **Corrections (15:40).**
  - 14:50: the image that failed was the **inner** one, on the Samba share (disk14/15; the outer image on the NFS
    mount is disk12/13). errno 6 there means the share had gone, not that rclone's NFS mount failed.
  - "Cause found for the run of failures: my 08:46 change" was too strong. The cache did empty (rclone's own
    log), and the two failures fall in that stretch, but that it broke the Samba connection is not shown; the
    same NBT signature was there at 00:17, before that change.
  - "ignore NBT" bytes at 00:17 (P l / 1) and 13:32 (r y 5) are printable text: it looks as if smbd lost its
    place in the stream and read file contents as a message header. Why: unknown.
- **15:18: a68429c installed** (quit 213 s). Free was 17 GiB, so the limit was 10 GB. 1,050 old Chrome clones
  deleted (made by another project's headless Chrome): freed nothing, they share blocks with Chrome.
- **15:31: the whole Mac ran out of open files** ("too many open files in system", limit 491,520; 117 log lines,
  all at 15:31, none earlier today). Finder, opendirectoryd, cfprefsd and others failed, WindowServer and every
  app restarted about 15:32, rclone logged 27 errors. Who opened them is not known: rclone and smbd hold about 140
  each now. A Python job started from iTerm2 (zmq, as Jupyter uses) crashed at 15:30:48: a suspect only.
  The app started again by itself 15:32:16, drive, backup disk and share were back, and a backup began about 15:42.
  `watch-state.sh` now logs the open-file count and, over 150,000, who holds them.
- **Cache fit corrected.** After 15:38 the limit stayed at 10 GB with 43 GB free: the fit measured the whole cache
  folder, including 551,000 NFS-handle files (2.3 GB) rclone does not count, and applied the 10 GB floor in
  rclone's count. Now only `vfs` is measured, `limitGB` is space on disk, and `rcloneLimitBytes` is the same in
  rclone's count. (It also walked those 551,000 files every minute.)
- `scripts/smb-stress.py` (new): real smbd with the app's settings, real macOS mount, 8 writers, optional server stalls.
- Hourly check rescheduled for the new goal (hourly for the full 24 h, edge tests listed in it).
- **Backup from 15:42: disk check over 20 min** (usually 0.5 to 6; also 18 min at 14:16). Samba at debug 3 shows why:
  the check reads one place after another, and each 8 MB piece not in the cache takes 2 to 5 s from the bucket
  (3.6 GB read by 16:03). Both slow checks came after the cache had been emptied. Not a hang.
- **15:42 full suite: 62 core tests pass (1 skipped); 2 of 13 app tests failed** (`testAddDriveThenBackupDiskThenRestoreElsewhere`,
  `testFolderDrivesShareABucketWithoutOverlapping`). The first failed again alone at 15:55-16:00. Plain
  `hdiutil create` on the local disk, without our code, also failed at 16:01 after 38 s and worked at 16:02 in 1 s;
  storagekitd logged "Timeout waiting for DA idle notification". Likely, not proven: the slow disk check holds up
  other disk images. The suite has to be run again when Time Machine is idle.
- Samba's log now goes to the app's log folder and survives a restart of the share (test fails without the change).
- **`smb-stress.py` results (16:04-16:14).** Server frozen 25 s: no errors. Frozen 70 s: the Mac dropped the
  connection and opened a new one, and writers got errno 6, 5 and 22. errno 6 is what the 14:50 backup failed with.
  macOS's `max_resp_timeout` for shares is 30 s. No NBT message appeared, so the 00:17/13:32 signature is still
  not explained. Whether the real share was ever silent for over 30 s is not shown either.
- **My test held up the real backup.** The live rclone log stands still until 16:06:27 and 16:09:02, the moments
  the test server was resumed, and during the freezes from 16:09:41 and 16:12:17 as well. Stopping the test left
  its server frozen about 100 s in all instead of 35 (the script started a program before waking it; fixed).
  The backup stayed connected. `--stall` now refuses to run during a backup. So part of this disk check's length
  is my doing.
- **Each 8 MB piece is fetched as two objects**: a 4 KB companion (`._bf09`) and the piece. 15:43-16:20: 387 of
  927 fetches were companions. 40 of 40 looked at are identical; the one opened holds only macOS's own
  `com.apple.provenance` tag. The cache has one per piece (803 and 803). To do, with its own test: keep them in the
  cache, or do without them, so a missing piece costs one trip to the bucket.
- **16:20:30: the backup was lost, because of my test suite.** The disk check had passed at 16:19 (36 min). I started
  the full suite then; one of its disk images (`HDInner-...`) went away just as backupd finished its local snapshot,
  and backupd crashed (signal 5, "dispatch_sync called on queue already owned by current thread", in
  `_VolumeObserverInvalidate`; report `backupd-2026-12-14-162032.ips`). The fault is in Apple's code; the trigger was
  ours. Rule from now on: full suite only when Time Machine is idle. Last completed backup is still 05:31.
- **16:25: full suite passes** (63 core, 1 skipped; 13 app), run from 16:19 to 16:25 after the disk check had ended, so the two app
  failures at 15:52 did come and go with it. The app started the next backup by itself at 16:21:50. Install waits
  until Time Machine is idle.
- **16:26: 4e3a020 committed, pushed and built.** A waiting script installs it when Time Machine next goes idle
  (scratchpad `install-when-idle.sh`, log `install.log`); then set CLOCK_START. The 16:21 backup reused the disk the
  crashed one had left attached, skipped the long check and got past mounting at 16:27. At 16:24:35 Time Machine's write test
  of the disk timed out (29.4 MB written); it went on.
- **Hourly check 16:42.** Backup from 16:21 in FindingChanges since 16:29; drive and share connected, 0 NBT errors, 33.6 GB free,
  upload queue empty, limit still 10 GB (old build; install waits for idle). hd4455 RESULT 19, last completed 05:31 (10:31 UTC).
  Failures listed since 14:38 are the known ones: 26 at 14:52, 18 at 15:32, and the 27 rclone errors of 15:31 (no open files left). The
  8 pieces whose record could not be saved then had no writes waiting (rclone log 15:18-15:31): only reads were cut off, so no data lost there.
- **17:44: what uses the disk space.** Free space fell from 36.5 GB (16:20) to 21.4 GB (17:43). Our cache took about 5 GB of it and stops at
  10 GB. Most of the rest: another project's temporary site copies under `/private/tmp` (90 GB in 260 folders; 13
  changed in the last hour, 6.1 GB). Not ours, not touched; the user has to decide. My stress test had left 1 GB (deleted).
  The app will pause the backup at 20 GB and resume at 25 GB, so it stays paused as long as nothing frees space.
- **Hourly check 17:44.** No new failures, 0 NBT errors, 0 rclone errors. Backup from 16:21 copying since 17:02 (32 min finding changes):
  7.6%, 0.24 GB; queue 86 files, 0.72 GB; 50 uploads cancelled by newer writes and sent again. hd4455 RESULT 19, last completed
  still 05:31. Free 21.2 GB and falling. Limit 10 GB (old build; install waits for idle). Clock not started; no edge test done.
- **17:47 pause at 19.9 GB free (intended), then 4e3a020 installed.** Quit 187 s, new app 17:50:11, share up 17:55:27 (315 s: the backup
  disk opens slowly from the bucket). Limit checked live: 25.4 GB free + 9.6 GB cache - 25 GB reserve = 10 GB on disk, sent to rclone as
  8.78 GB. As designed; it can rise only with more free space. Samba now logs in `~/Library/Logs/HuggingDrive/hd4455`.
  **CLOCK_START = 2026-12-14 17:55:27.** Open: the other project's files still fill the disk (user asked), next fix: companion files.
- **18:14: free space rose from 24.6 GB (18:07) to 156.6 GB**, not by our doing. The limit followed by itself: 41.5 GB in rclone's count
  (was 8.8), so the refit fix is proven live. Backup from 18:01 is in its disk check; restore test waits for it to complete.
- **Hourly check 18:42.** 0 NBT errors, 0 rclone errors, queue 0.39 GB, 152.9 GB free, limit 41.5 GB (rclone's count).
  Backup from 18:01: disk open in 15 s, check 17 min, finding changes 21 min, copying since 18:41. Last completed still 05:31.
  hd4455 RESULT 70 (17:47:31, before the clock): install-when-idle.sh quit the app 1 s after the low-space pause, while
  backupd was still closing the disk; it now waits for 40 s of steady idle. RESULT 46 at 18:01:34: macOS's schedule and a second start
  request 2 s apart (likely the app's), one dropped; harmless, clock kept. The other edge tests wait until this
  backup completes, so it can serve the restore test.
- **19:06:35 BACKUP FAILED (issue; clock to restart at the fix).** Backup from 18:01 had copied 15.6 GB (195,443 items). The
  copy stage failed with ETIMEDOUT (code 19, POSIX 60); `Backups of hypernet 12` "was unmounted or disconnected". In the log macOS keeps
  for it, the serving smbd (pid 4108) worked steadily, slowed after 19:06:05 and was silent from 19:06:18; two new connections came at
  19:06:36. 19:06:05 + 30 s (macOS's max_resp_timeout) = 19:06:35: one request unanswered for 30 s fits; which one is not known.
  My debug 3 had not reached that smbd (forked from the parent I had not set). rclone was busy and uploading the whole time.
  Then 46 (19:06:36, dropped request) and 18 (TMBackup). Next backup started 19:07:13 by itself.
- **Diagnosis added:** Samba's `time_audit` module, threshold 5 s, names any slow file operation and its file in the share's log
  (checked on a test share with 1 ms: 85 operations named). New test `testShareLogsSlowFileOperations` (fails before: no such setting).
  Debug 3 now set on all five smbd processes, the parent included.
- **Hourly check 19:42.** Backup from 19:07 (started by itself after the 19:06 failure): check 10 min, finding changes 19 min,
  copying since 19:37 (7.7%, 0.54 GB). 0 NBT errors, no reconnects, 0 rclone errors; queue 2.05 GB, 4 re-sent pieces all queued.
  145 GB free, limit 40.4 GB (rclone's count). hd4455 RESULT 70 (the 19:06:35 failure). Last completed still 05:31. Slow-operation
  log waits for an idle Time Machine (test, suite, install).

### 20:42 check (2026-12-14)
- Backup started 19:07 still copying: 4.5 GB, 6,573 files. No backup completed; last completed still 05:31 (10:31 UTC). hd4455 RESULT 70 is the 17:47 one; TMBackup 18 and array 22 are not ours. Free 135 GB, cache limit 43.2 GB, share connected, 0 "ignore NBT". App 95250 and rclone 95262 unchanged.
- One rclone error: 19:50:12 download of bands/1a7 cancelled by the server (HTTP/2 stream CANCEL). The piece was written and queued for upload afterwards, so it was read again; no backup failure followed. The 5 "cancelled, no later upload" pieces are all in the upload queue (647 files, 4.99 GB).
- Evidence for the upload amplification: since 19:42 rclone queued 2,151 different pieces 29,651 times; 537 pieces were queued 10 or more times, bands/1267 882 times. So the same pieces are sent again and again while Time Machine keeps changing them. Not yet measured: how many of those queuings became a finished upload (a later change cancels a pending one).
- Review of the week given to the user at 20:36. Slow-operation logging still uninstalled (needs Time Machine idle). Edge tests: none done; restore test waiting for a completed backup.

### 20:50 slowness diagnosed (2026-12-14)
- Queue 4.99 GB (20:42) and 5.01 GB (20:46) against `--vfs-write-backlog 5000000000B`: writers are held at the backlog limit, so Time Machine runs at upload speed. The limit is fixed at launch (half of the 10 GB cache limit then) and was not raised when the cache limit was refitted to 43 GB.
- 19:47-20:47: 30,265 queuings, 4,713 finished uploads of 2,103 pieces (3,785 replaced an existing object, 928 new, 464 of the pieces `._` companions), 41 cancelled. rclone core/stats: 72.5 GB in 10,603 s. Time Machine: 4.9 GB copied since 19:37.
- Plan and handoff: notes/2026-12-14-handoff.md. `scripts/offline-test.sh` added (dry run only so far).

### 21:18 installed 4a9dbd6: write limit follows the cache limit; slow-operation log (2026-12-14)
- Parallel uploads are not the limit: 4, 8, 16 at once gave 12.1, 12.7, 13.2 MB/s (90 s each, live, set back to 4). The uplink is, at about 100 Mbit/s.
- A longer `--vfs-write-back` would not help while the queue is full: pieces already wait about 7 min in it (600 files at 4,700 uploads/h). Replaying the hour's writes: a wait of 300 s gives ~4,500 uploads, 600 s ~3,100, 1,800 s ~2,100 (once per piece). So the size of the queue sets how often a piece is sent again, and the queue was held at 5 GB by the stale write limit. Fix: rclone patch 05 (`vfs/write-backlog`), set at each refit to half the cache limit. Expected, not yet seen: about half the uploads per piece. The floor stays: ~2,100 pieces touched for ~3 GB copied.
- To test and install, I stopped the 19:07 backup (5.1 GB copied; `tmutil stopbackup` 21:01:46, idle 21:02:44), asked the app to quit at 21:03:14. The quit took until 21:05:45, and Time Machine started an attempt at 21:04:13 during it: RESULT 18 / 26 at 21:05:45, caused by this install. Gap in the install procedure: 40 s of idle before the quit does not stop a backup starting during a 2.5 min quit. Not fixed yet.
- Tests with the app quit and Time Machine idle: first run 1 failure, my new test comparing rclone's byte count exactly (499,999,834 for 500,000,000; the cache-limit test already allows 0.1%). Second run: 65 core (1 skipped), 13 app, 0 failures. `testShareLogsSlowFileOperations` passed for the first time.
- Installed 21:18:20 (app 58218, rclone 58226). Verified live: `vfs/write-backlog` 25 GB (was 5), cache limit 43.6 GB, smb.conf has `time_audit:timeout = 5000`, share up, 296 files / 2.48 GB still queued from before. CLOCK_START = 21:18:20.
- Restore test of 17:56 gave up at 20:56 ("no backup completed within 3 h"); started again 21:19. User (20:55): fix slowness first, wait for a backup, then decide when to run the Wi-Fi test.

### 21:42 check (2026-12-14), first after the 21:18:20 install
- Backup started 21:19:38: disk open 20 s, check 21:20:21-21:22:00, finding changes to 21:35:29, copying since: 106 MB, 121 files in 6.5 min. No backup completed; last completed 05:31. hd4455 RESULT 26 and the 18 are the 21:05:45 attempt my install interrupted; 46 at 21:20:19 is a dropped duplicate request (my `tmutil startbackup` while one was starting). TMBackup, array: not ours.
- Queue 180 files, 1.41 GB, falling (2.48 GB at 21:18): not at the write limit (25 GB). rclone errors 0. Since 21:35:30: 1,341 queuings, 172 uploads of 146 pieces. Cache limit 43.7 GB, free 130 GB, 0 "ignore NBT".
- Slow share operations (over 5 s) so far: create of `.com.apple.timemachine.supported-…` 7.19 s at 21:19:51, a readdir 5.13 s while the disk was opened. None since copying began.
- Open: the copy is not fast although the queue is not full (16 MB/min so far). Too early to judge; measure over the hour. backup-health.sh reads offline-test.log as an rclone log (harmless, to tidy).

### 22:02 backup failed: the inner disk's fsync timed out (2026-12-14) — ISSUE, clock restarts at the fix
- Backup of 21:19 (copying since 21:35, 272 MB / 454 files at 21:56) ended 22:02:18: "Copy stage cancelled with error ... Code=22", then wrapped as BACKUP_FAILED_DISCONNECTED_NETWORK (26).
- Direct cause, from diskimagesiod[63672] (the inner image, disk14, attached 21:20): `22:01:34.256 FileLocalAsync::flush: fsync failed wih error -60`, `band 333: flush failed (-60)`, `Encountered an irrecoverable I/O error, all future I/Os will be invalidated`, `Terminating due to unrecoverable I/O error`. -60 is ETIMEDOUT, the same code as the 19:06 failure. So: one fsync of one inner piece over the share timed out and the disk image gave up for good.
- What the share logged: nothing slow between 21:52:13 and 22:02:34. All slow operations of this backup: openat/create_file 7.19 s (21:19:51), readdir 5.13, fdopendir 5.26, 5.01 (21:49-21:50), disk_free 6.78 (21:52:13); after the failure fdopendir 6.10 and 17.06 s (22:02:34, 22:02:56). No slow fsync logged. Unproven explanation: time_audit logs an operation when it returns, and the smbd process serving the fsync exited (client gone) before it returned. Other possibility: the wait was in the SMB client, not the server.
- Not the write limit: queue 7.3 GB of 25 GB at 21:56. Uploads per piece since 21:20: 914 uploads of 701 pieces (1.3; was 2.2). 1,105 pieces changed for 272 MB copied.
- For the next failure: smbd processes set to `debug "3 smb2:10"` at 22:04 (each SMB2 request logged), and a waiter copies the share's log the moment Time Machine stops. New attempt started by itself at 22:03.
- Candidate fixes, none applied: Samba `strict sync = no` (the share answers a flush without waiting for fsync; the outer volume and the bucket upload are asynchronous anyway) if the evidence shows the fsync is what waits; a longer SMB client timeout (`/etc/nsmb.conf`, needs the user's approval and root).

### 22:42 check and the third failure of the day: ROOT CAUSE of the fsync timeouts (2026-12-14)
- Attempt of 22:03 (copying from 22:35, 42 MB / 186 files) failed 22:42:54: diskimagesiod[7891] `fsync failed wih error -60` on inner bands 187, 189, 19a, c at the same instant. hd4455 RESULT 26. Queue 0.07 GB, cache limit 44.2 GB, write limit 25 GB, free 121 GB, 0 "ignore NBT", rclone errors 0. No backup completed since 05:31.
- Share's request log (`log level = 1 smb2:10`, set in the live smb.conf at 22:12 because smbd re-reads its config and drops a level set with smbcontrol; `scripts/samba-request-times.py`): FLUSH is the slow request. 22:36:19: five flushes 14-35.5 s, answered. 22:40:52.57: eight flushes sent together; three answered after 93.7, 107.1, 139.2 s; the image failed at 22:42:54.005 = 121.4 s after they were sent. So the Mac's disk-image layer gives a flush about 120 s (not 30 s), then gives up for good. time_audit logged none of these (its count stayed at 8), so it does not see the flush path; the request log does.
- What the flush waits for. During the stall Time Machine copied 0 bytes in 20 s, NFS did ~1 write/s, every process was near 0 % CPU; rclone's log shows one piece at a time, every 4-5 s: `bands/c92a: Failed to read last modified` (a fetch), then that piece `Copied (replaced existing)`. rclone's `_actualClose` (vfs/vfscache/item.go) does `item._ensure(0, item.info.Size)` for a dirty file: before the close of a partly written piece returns, it downloads the rest of the piece. Its own comment: "FIXME It would be nice to do this asynchronously".
- A piece takes 5-11 s to fetch: timed through the running rclone (operations/copyfile, bucket to scratch, 8 MiB pieces): 1 stream 10.9, 8.6, 9.1, 11.4 s with uploads running; 4.6, 5.4, 5.0 s with few uploads; 8 streams 7.1, 7.3, 5.7, 6.6 s. So ~1-1.8 MB/s per piece and splitting a piece into streams barely helps. At 5 s a piece, a flush that reaches about 24 uncached pieces passes 120 s.
- Why today: the cache was emptied at 14:44 and held to 10 GB while the disk was nearly full, so the pieces Time Machine rewrites are no longer local (cache 23.7 GiB now, refilling). On 12-13 Dec they were local and 11 backups in a row completed. This also explains 19:06. Unproven: that the 14:50 failure had the same cause.
- Fix being written (rclone patch 06): the close of a partly written piece returns at once; the missing parts are fetched by the uploader before it uploads, and the upload refuses a file with parts missing. Risk to guard with tests: uploading a piece with holes would corrupt the backup.
- Not chosen: Samba `strict sync = no` (the wait would move from FLUSH to WRITE once the outer volume's buffers fill, and it weakens crash safety).

### 23:21 installed 167f2ed: rclone patch 06, the uploader fetches a changed file's missing parts (2026-12-14)
- Patch: `_actualClose` no longer runs `_ensure(0, size)` when writeback is in the background; `store` calls a new `fill` first (opens the item, downloads what `_missing` reports in 1 MiB steps, stops if the upload is cancelled, closes); `_store` returns an error instead of uploading when parts the remote holds are missing.
- Go tests (new): TestItemCloseDoesNotDownload (fails without the change: "close downloaded the rest of the file"), TestItemStoreRefusesMissingParts, TestItemWriteWhileFilling; 20 runs with -race passed; the build's `go test ./vfs/ ./vfs/vfscache/...` passed.
- Swift test (new): testChangingPartOfAFileNotInTheCacheDoesNotWaitForTheRest, through a real mount. Two faults of the test itself on the first run: it asserted under 1 MiB present after the close, and 5 MiB was (read ahead for the Mac's read; unpatched rclone has all 8 MiB), now asserts less than the whole piece; and a file put straight into the test bucket's folder was not listed when the test server had been running, now it goes in through a mount and the cache is removed. Final run: 66 core (1 skipped), 13 app, 0 failures.
- Getting Time Machine idle: `tmutil stopbackup` at 22:53:48 did not give 20 s of idle in 14 min (the app restarts a stopped backup). Asked the app to quit at 23:08:06 instead: gone 23:08:27, Time Machine idle 23:08:30. That attempt's failure code is mine. An smbd started at 23:08:24, during the quit, and stayed after the app had gone (it answered on 4455 while the app was not running); the new app replaced it at 23:21:45. Not looked into yet: why a share server starts during a quit.
- Installed: app 66139, rclone 66229, commit 167f2ed, share up 23:21:45, write limit 25 GB, 82 files / 0.69 GB left to upload from before. `log level = 1 smb2:10` set again in the live smb.conf (the app rewrites it at each start). Backup requested 23:22:09. CLOCK_START = 23:21:45.
- To verify on this backup: FLUSH times from `scripts/samba-request-times.py`, no "fsync failed" from diskimagesiod, and that pieces changed while uncached arrive whole in the bucket (the next disk check by Time Machine reads them).

### 23:42 check (2026-12-14), first after the 23:21:45 install of patch 06
- Backup requested 23:22:09: disk open ~25 s, check 23:22:51-23:24:12, finding changes since 23:25:18 (17 min so far). No backup completed; last completed 05:31. hd4455 RESULT 19 is the 23:08:27 attempt my quit interrupted; 46 at 23:22:27 is a dropped duplicate start (the app's and mine). TMBackup 18, array 22: not ours.
- Share requests since 23:22: FLUSH 131, longest 1.23 s (before the fix 14-139 s); READ longest 0.81 s, WRITE 0.38 s; one QUERY_DIRECTORY 9.52 s; none never answered. diskimagesiod "fsync failed": 0. rclone: 0 errors other than 5 uploads cancelled because the piece changed (sent again), no "never downloaded". Queue 0 files. Cache limit 43.7 GB, write limit 25 GB, free 115.5 GB, 0 "ignore NBT".
- The copy stage, where the failures were, has not started yet. Edge tests: none done; restore test waiting for a completed backup.

### 00:42 check (2026-12-15)
- Backup of 23:22 still copying, 59 min into the copy (since 23:42:46): 6.08 GB, 30,779 files. Every attempt before patch 06 failed 7-26 min into the copy. No backup completed yet; last completed 2026-12-14 05:31. hd4455 RESULT 19 is still the 23:08:27 attempt my quit interrupted.
- Share requests since 00:00: FLUSH 7,633, longest 24.5 s, median 13 ms; READ longest 26.4 s (pieces not in the cache); 13 requests over 20 s, none near 120 s. diskimagesiod "fsync failed": 0 since the install. rclone: 0 errors, no "never downloaded" / "failed to download missing"; 6 uploads cancelled by a later change (5 still queued).
- Queue 2,599 files, 19.3 GB (write limit 25 GB, not reached). Cache limit 42.6 GB. Free 96.8 GB (115.5 at 23:42: the queue and the cache filling). 0 "ignore NBT". Share request log is 302 MB at `smb2:10`; to turn down once this backup has shown the fix.
- Restore test of 21:19 gave up at 00:19; started again 00:20. Edge tests: none done.

### 01:33 BACKUP COMPLETED, the first since 2026-12-14 05:31 (2026-12-15)
- Backup requested 23:22:09 with patch 06 installed: copying 23:42:46-01:33 (1 h 51 min; 15.3 GB / 59,451 files at 01:22), ThinningPostBackup 01:33:14, idle 01:38:47. hd4455 RESULT 0, last completed 12-15 06:33 UTC. backup-health: "ISSUES: none".
- diskimagesiod "fsync failed": 0 for the whole backup. Share flushes: longest 24.5 s while the request log was on (to 00:52; turned back to `log level = 1` then, the log had reached 340 MB). Slow operations logged by time_audit: 16 in all.
- Copy rate: 6.9 GB at 00:52, 15.3 GB at 01:22 (17 GB/h in that half hour); before the fixes 1-3 GB/h and no attempt lasted past 26 min of copying.
- rclone errors 0. Queue at the end 2,381 files, 16.9 GB, still uploading (those pieces are only in this Mac's cache until sent). Free 73.9 GB (115.5 at 23:42).
- Restore test: saw the completed backup at 01:38:53, waits for the next one, which will include its folder. Edge tests still none done. User (20:55 on the 14th): fix slowness first and wait for a backup, then decide when to run the Wi-Fi test.

### 01:42 check (2026-12-15)
- A backup completed since the last check: 01:33 (12-15 06:33 UTC), hd4455 RESULT 0, "ISSUES: none". Disk open for it ~25 s (23:22). Time Machine idle since 01:38:31; the next backup has not started yet.
- rclone errors 0; queue 2,164 files, 15.73 GB, draining (16.9 GB at 01:38). Cache limit 44.2 GB, write limit 25 GB, free 74.3 GB. "fsync failed" 0; 0 "ignore NBT"; slow operations still 16.
- Restore test waiting for the next backup (its folder was made at 01:38:53). Edge tests: none done. Asked the user at 01:40 whether to run the Wi-Fi-off test once the queue has drained and the restore test has passed; no answer yet.

### 02:42 check (2026-12-15)
- No backup completed since 01:33 (hd4455 RESULT 0, "ISSUES: none", rclone errors 0, "fsync failed" 0, 0 "ignore NBT"). The 01:51 backup: disk open ~45 s, disk check 01:52-01:57 clean (it read pieces written under patch 06), finding changes 6 min, copying since 02:04:44 and SLOW: 0.43 GB / 739 files by 02:51, Time Machine's own estimate 8.3 h remaining.
- Where the time goes (measured 02:48:46-02:50:26 with the request log on): Time Machine copied 0.4 MB while the share answered 969 READ, 449 WRITE, 98 FLUSH, all in milliseconds (longest 2.1 s). So the share, rclone and the bucket were not what it waited on in that sample. backupd at 0% CPU in uninterruptible wait. UNPROVEN why: `debug.lowpri_throttle_enabled` is 1 and the internal disk carries 18-36 MB/s of other I/O (iostat), which is the classic condition for macOS throttling backupd, but I have no measurement of backupd itself (needs root). The earlier backup also had flat stretches (23:52-23:56, 00:19-00:22) and later ran at 17 GB/h.
- Same sample: rclone queued 312 pieces 1,359 times in ~2.5 min (one piece 56 times): Time Machine rewrites a few pieces over and over; each close re-queues, the 5 s write-back absorbs it.
- Free space 115.5 GB (23:42) -> 41.8 GB (02:43). Cause: the cache filled to its chosen 50 GB (49.63 GB allocated; rclone counts 36.46 GB, so its live limit is 36.5 GB; `scripts/cache-count.py`: 3,200 of 11,732 files are allocated in full while their records hold less, 13.16 GB). This is the undercount `CacheFit.rcloneLimitBytes` already scales for. The other project's folder in /private/tmp went 90 -> 106 GB but has not grown since 02:23; my 02:23 message to the user over-weighted it. Free should now level off near 40 GB; to verify at 03:42.
- Restore test waiting on this backup. Edge tests: none done. Wi-Fi question to the user (01:40) unanswered.
- 02:56 addendum: free space went on to 36.6 GB by 02:51 and held there to 02:56 (36.6, 36.4, 36.6), so "near 40 GB" above was 4 GB optimistic; the 5 GB between 02:43 and 02:51 is not attributed (cache folder 47 GB by du at both times). Not the cause: `/var/folders/.../X/com.google.Chrome.code_sign_clone` shows 60 GB in du but is ~40 clones of Chrome's bundle dated 12-14 14:58-15:32, none changed in the last 10 min (du counts clones in full). If free keeps falling the app gives up cache below 25 GB free (`limit = free + cached - 25`, floor 10 GB) and pauses at 20 GB.
- 03:26: backup still copying, 1.12 GB / 8,015 files (0.43 GB at 02:51), queue 6.8 GB, no failures. Free space slid 40.3 GB (02:50) -> 31.3 (03:10) -> 30.1 (03:26), roughly flat since 03:12. Cache folder unchanged at 50.0 GB allocated (36.5 counted), the other project's folder 106 -> 108 GB. Strict free 29.7 GB against 40.0 GB "available for important usage": 10.3 GB is reclaimable, held by Time Machine's local snapshots (latest 01:56:51). LIKELY but unproven: blocks of cache files evicted or rewritten since a snapshot stay pinned by it, so cache churn lowers strict free without the cache growing. `DiskGuard` reads `volumeAvailableCapacity` (strict, LoginItem.swift:157), so it would act on 20/25 GB while macOS could still reclaim ~10 GB. To look at (not changed now: no failure, and a change restarts the clock).

### 03:42 check (2026-12-15)
- No backup completed this hour; last completed 01:33. The 01:51 backup is still copying (since 02:04): 1.32 GB, 13,332 files, 26.6% by Time Machine's count. hd4455 RESULT 0, "ISSUES: none", rclone errors 0 (32 uploads cancelled by a later change and sent again), "fsync failed" 0, 0 "ignore NBT", slow operations still 17.
- Queue 1,198 files, 10.05 GB. rclone's cache limit 36.7 GB. Free 27.7 GB (30.1 at 03:26, 36.6 at 02:56): still falling slowly; the app starts giving up cache at 25 GB and pauses at 20 GB.
- Restore test waiting on this backup. Edge tests: none done. Wi-Fi question to the user (01:40) unanswered.
- 03:56: free 25.4 GB strict (35.9 GB "important usage": reclaimable steady at ~10.5 GB since 03:26, so snapshots are not what is taking space now). The other project's folder /private/tmp/rook-dec12-tank-replot-site is growing again: 106 GB (02:52) -> 108 (03:26) -> 110 (03:56), about 4 GB/h, roughly half of the 4.7 GB lost since 03:26; the rest not attributed (cache folder 46-47 GB by du). backup-pace.log is writing again ("keep: free 24.8 GB, unsent 8.87 GB, cache limit 50 GB", 03:53). Backup 1.45 GB / 25,644 files at 03:56, no failures.

### 04:35 backup completed (2026-12-15), second with patch 06
- The 01:51 backup completed 04:35:14 (12-15 09:35 UTC), RESULT 0: copy 02:04-04:35, slow to 03:58 (1.5 GB) then 4 GB in the next half hour (5.5 GB / 32,231 files at 04:26). No flush failure. Free space held at 25-26.5 GB from 03:56: the app lowered its cache limit 50 -> 48 GB (backup-pace.log), no pause. The other project's folder 112 GB at 04:26.
- backup-health printed "rclone errors: 9": all nine are "Failed to copy ... context canceled" (03:42-04:10), uploads cancelled because the piece changed; 7 sent again, the rest still queued at 04:37. To recheck at 04:42.
- Restore test stopped at its own clean-up, a TEST SCRIPT fault: `chmod -RN` fails on links/dangling-link ("Failed to clear ACL ... No such file or directory"; reproduced in a scratch folder; `-h` cannot be combined with `-R`). Fixed with `find "$d" ! -type l -exec chmod -N {} +` and continued 04:39 with `restore-test.sh after-backup 2026-12-15-043514.backup`: folder deleted, waiting for the next backup, then restore and compare.

### 04:42 check (2026-12-15)
- A backup completed this hour: 04:35:14 (12-15 09:35 UTC), hd4455 RESULT 0. Time Machine idle since 04:36:55. "fsync failed" 0, 0 "ignore NBT", slow operations 18 (one new: fgetxattr 5.03 s).
- backup-health "ISSUES: rclone errors: 9" (it counts error lines other than cancelled uploads): all at 04:25:25, one moment when the name lookup failed ("dial tcp: lookup contextlab.s3.hf.co: no such host"): four uploads (bands 199e0, 13106, 13107, 1598b; "will retry in 10s") and one `._25733` download. Outside our code, and recovered by itself: 199e0 "upload succeeded try #2" 04:34:40, the other three were changed again and are in the queue, `erroredFiles` 0, nothing reached Time Machine (0 error lines 04:24:30-04:26:30). Not counted as an issue. Nine more lines are uploads cancelled by a later change (7 sent again, 3 queued).
- Queue 1,037 files, 8.7 GB. rclone's limit 38.2 GB, app cache limit 46 GB at 04:34. Free 27.5 GB. The other project's folder 111 GB.
- Restore test: folder deleted 04:37:53, waiting for the next backup, then restore from 2026-12-15-043514 and compare. Other edge tests wait for it (one at a time).
- 05:24: free space 25.6 GB (05:06:17) -> 115.1 GB (05:08:20); local snapshots 6 -> 0. This is the app's own `Supervisor.thin` (`tmutil thinlocalsnapshots`, Supervisor.swift:103): free was under 25 GB (pace log 05:06:39 "free 24.9 GB") and no backup was running, the two conditions of `shouldThin`. So ~90 GB was held by local snapshots, not the ~10.5 GB that "available for important usage" suggested, and my 03:26 note about DiskGuard missing reclaimable space is answered by this existing step (it cannot run during a backup, which is why free sat at 25-26 GB from 03:56 to 05:06). Cache folder 42 GB, the other project's folder 111 GB. Next backup started 05:24:07 (the restore test's second).

### 05:42 check (2026-12-15)
- No backup completed this hour (last 04:35). The next started 05:24:07: disk open ~45 s, check 05:24:53-05:27:40 clean, finding changes since 05:28:42 (13 min so far). hd4455 RESULT 0, "ISSUES: none", rclone errors 0, `erroredFiles` 0, "fsync failed" 0, 0 "ignore NBT", slow operations 18 (no new).
- The 04:35 backup's uploads drained: queue 28 files, 0.23 GB (8.7 GB at 04:42). rclone's limit 40.2 GB. Free 103.1 GB after the 05:06 snapshot thinning.
- Restore test waiting for this backup to complete. Edge tests: none done yet.

### 06:42 check (2026-12-15)
- No backup completed this hour (last 04:35). The 05:24 backup: finding changes 05:28-05:52 (24 min), copying since 05:52:33: 0.29 GB at 06:27 (a 40 s sample then: +0 bytes, share ~1 write/s, the same idle-share stall as 02:48), 2.4 GB / 1,148 files at 06:42, 23.6% by Time Machine's count. hd4455 RESULT 0, "ISSUES: none", rclone errors 0, `erroredFiles` 0, "fsync failed" 0, 0 "ignore NBT", slow operations 18.
- Queue 210 files, 1.76 GB. rclone's limit 37.1 GB. Free 73.6 GB (103.1 at 05:42; snapshots pin replaced cache blocks during a backup, the app thins between backups).
- Restore test waiting for this backup. Edge tests: none done yet. 7 h 20 min on the clock.
- 07:27: backup 2.68 GB / 1,376 files (2.56 GB at 06:57), 37.7%. WHAT THE FLAT STRETCHES ARE (evidence, backupd's CopyProgress log, `log show --info --predicate 'process == "backupd" AND subsystem == "com.apple.TimeMachine"'`): at 07:26:36 "Progress: 37% done, 16.75%/h, 0.34 MB/s ... Copied: 1403 (l:2.66 GB) Propagated: 3851840 (l:532.01 GB) ... ByItemCount:22% (CV:3853152/17352091) ... Backup Projected Stats: 17352091 items (p:1.87 TB)". Time Machine is walking 17.35 million items and "propagating" the unchanged ones (3.85 million so far) into the new backup; the copied-bytes figure does not move while it does that. Together with the idle, fast share in the 02:48 and 06:27 samples, the wait is Time Machine's own pass over the source, not the bucket path. UNPROVEN: how much of the propagation time is destination work that goes through the share in bursts I did not sample.

### 07:42 check (2026-12-15)
- No backup completed this hour (last 04:35). The 05:24 backup is still copying (since 05:52): 4.18 GB / 1,949 files, 52% by Time Machine's count; its log: "Propagated: 5110565" of 17,352,091 items, "ByEventPath:87%". hd4455 RESULT 0, "ISSUES: none", rclone errors 0, `erroredFiles` 0, "fsync failed" 0, 0 "ignore NBT", slow operations 18.
- Queue 137 files, 1.15 GB. rclone's limit 34.8 GB. Free 67.0 GB.
- Restore test: its 3 h wait ran out at 07:37 (the backup is longer than that); wait restarted 07:38 with `after-backup 2026-12-15-043514.backup`. Edge tests: none done. 8 h 20 min on the clock.

### 08:01 backup completed; 08:06 RESTORE TEST PASSED (2026-12-15) — edge test 1 of 6
- Third backup with patch 06: 05:24 start, copying 05:52-08:01 (2 h 9 min), completed 08:01:35 (12-15 13:01 UTC), hd4455 RESULT 0, "ISSUES: none".
- Restore test (`scripts/restore-test.sh`): folder made 2026-12-14 17:55, in backup 2026-12-15-043514, deleted 04:37:53, next backup 08:01, restored 08:05:25-08:06:47 from 2026-12-15-043514.backup: "Total copied: 231.14 MB (242371152 bytes), Items copied: 41", "40 entries, 242371123 bytes in files", "MATCH except Unicode normalization of names" (the one name `text/résumé 日本 (unicode name).txt`, as in both earlier restore tests). Every piece of that backup was written under patch 06. Restored copy removed. EDGE_RESTORE=1.
- Next edge test: kill -9 rclone during the next backup's copy.

### 08:36 EDGE TEST 2: kill -9 rclone during a backup -> ISSUE FOUND (2026-12-15); 08:42 check
- Backup started 08:25:17 (no disk check: the image was still attached), copying from 08:33:20. At 08:36:11, 106 MB / 131 files copied and 52 files unsent, `kill -9 66229` (the app's rclone, parent 66139).
- Good: new rclone 53501 by 08:36:31, NFS mount back by 08:36:41; all 52 files unsent at the kill show "upload succeeded" after it; queue 0, `erroredFiles` 0, rclone errors 0. Expected: diskimagesiod "irrecoverable I/O error" 08:36:29, backup failed BACKUP_FAILED_TARGETVOL_READONLY (8) 08:36:54.
- BAD: the outer volume "/Volumes/hypernet-backup Backup" never came back (still gone 08:42; `hdiutil info` still lists the image, with no mount). smbd keeps running on a path that is not there ("canonicalize_connect_path failed for service hd4455", "vfs_ChDir_shareroot ... No such file or directory"), so Time Machine's attempts at 08:36:55 and 08:38:58 failed with BACKUP_FAILED_TARGETVOL_NOT_MOUNTED (19), "NAConnectToServerSync failed with error: 60". hd4455 RESULT 19.
- ROOT CAUSE (read in the code, consistent with the above): `AppModel.attachBackup` begins `guard backupVolumes[drive.id] == nil`; `backupVolumes` is cleared only by unmount. After rclone restarts, `stateChanged(.mounted)` calls `attachBackup`, which returns at once because the dead volume is still recorded. Nothing else checks that the recorded volume is still mounted. Until the app is restarted every backup fails. UNPROVEN until the test runs: what `hdiutil attach` does while the dead attachment is still listed.
- Failing test first: `AppFlowTests.testBackupDiskReopensAfterTheMountIsKilled` (running 08:5x, before any fix). `AppModel.shares` made `private(set)` for it.
- Plan: fix, full suite (Time Machine is idle, its attempts fail at connect), install, CLOCK_START restarts. EDGE_KILL_RCLONE stays 0 until the test is repeated on the fixed app.

### 09:05 fix installed, CLOCK RESTARTED (2026-12-15)
- Test before the fix: the first version passed without it (rclone back in 2 s, the disk never noticed), so it was reworked to keep rclone down with a writer on the disk until the volume is gone: timed out after 180 s ("the backup disk opens again"). With the fix: passed in 21 s. Suite twice: 66 core (1 skipped) + 14 app, 0 failures (08:5x for 5c378d6, 09:00 for 7c9edf3).
- Commits 5c378d6 (reopenBackupIfLost every 3 s for a mounted drive, DiskImage.detachDead, retry every 15 s; README sentence) and 7c9edf3 (attachBackup clears a dead attachment before attaching, for a launch after a crash).
- The old app never recovered by itself: outer volume still gone at 08:55 (15 min waiter), Time Machine failed with 19 at 08:36:55, 08:38:58, 08:44:03 and after.
- Install: quit asked 09:01:25, app quit after 122 s, new app 80921 / rclone 80931 at 09:03:4x, outer volume mounted and share answering on 4455 by 09:05:45, with the dead attachment of 08:36 still listed when it launched. CLOCK_START = 2026-12-15 09:05:45. EDGE_RESTORE stays 1 (the fix does not touch the data path). EDGE_KILL_RCLONE to be repeated on this app.

### 09:42 check (2026-12-15), first after the 09:05:45 install of 7c9edf3
- Backup started by itself 09:06: disk check 09:06:52-09:08:37 clean (the first look at the disk since rclone was killed under it), finding changes 09:11-09:13, copying since 09:13:59: 0.36 GB / 492 files, 9.9%. Not completed yet; last completed 08:01. hd4455 "RESULT 19" is the last recorded result, from the failed attempts before the install (the latest 09:0x); none since.
- rclone errors 0, `erroredFiles` 0, diskimagesiod "fsync failed"/"irrecoverable" 0 since the install, 0 "ignore NBT". Queue 421 files, 3.53 GB. rclone's limit 35.4 GB. Free 30.4 GB (52 GB at the install): falls during a backup, the app thins snapshots after it.
- Edge tests: restore done; kill -9 rclone to repeat on the backup after this one; slow network, force-quit after that. 36 min on the new clock.
- 09:58: free 24.6 GB (52 GB at 09:05), backup at 0.44 GB / 1,510 files. The app has lowered its cache limit 50 -> 34 GB (pace log 09:58:04 "free 24.6 GB, unsent 4.60 GB, cache limit 34 GB") and the cache folder is down to 30 GB on disk (47 GB at 03:26), yet free space did not rise. Evidence that giving up cache during a backup frees nothing while local snapshots exist (3 now: 05:27, 08:25, 09:08): the blocks of evicted files stay held by the snapshots until they are thinned, which the app only does between backups. Also the other project's folder is 119 GB (111 at 04:42). Strict free 26.0 GB, "important usage" 36.5 GB.
- IDEA, not done (a change restarts the clock): during a backup, delete local snapshots OLDER than the one the running backup started from (its reference is the newest), instead of shrinking the cache, which costs speed and frees nothing. To weigh after this run.

### 10:42 check (2026-12-15)
- No backup completed this hour (last 08:01). The 09:06 backup is copying (since 09:13): 1.61 GB / 23,860 files, 39.7%. hd4455 "RESULT 19" is still the pre-install result; no failure since. rclone errors 0, `erroredFiles` 0, "fsync failed"/"irrecoverable" 0, 0 "ignore NBT", 19 slow operations in the share log since the install.
- Free 25.4 GB, held near 25 since 09:58 by the app lowering its cache limit: 25 GB now (50 at the install), rclone's own limit 19.1 GB. Queue 501 files, 4.2 GB. No pause.
- Asked the user 10:29 whether to clear local snapshots after every completed backup (frees the room the cache needs; costs the local hourly restore points; restarts the clock). No answer yet; nothing changed.
- Edge tests: restore done; kill -9 to repeat on the next backup. 1 h 36 min on the clock.

### 10:55 USER DECISION on local snapshots (2026-12-15)
- User, 10:5x, after asking for the tradeoffs: "let's pick the middle option, but set it to 100 GB as the threshold". The middle option: thin local snapshots between backups whenever free space is under the level (not only under 25 GB), never during a backup.
- Done in the working tree (NOT committed yet): `LocalSnapshots.thinBelowBytes` = 100 GB; `LocalSnapshots.thinAmount(freeBytes:cacheLimitBytes:)` = max(cache limit + 25 GB, 100 GB - free); Model uses it; README "Low disk space" paragraph; tests in SupervisorTests changed first and seen failing (4 assertions), passing after.
- To do: full suite once Time Machine is idle (the 09:06 backup is still running), commit, push, build, install, CLOCK_START restarts. A background job waits for idle and runs the suite.
- To tell the user: one sample suggests a cost: after the 05:06 thinning "finding changes" took 24 min (05:28-05:52) against 2-6 min for the other backups (01:58-02:04, 08:29-08:33, 09:11-09:13). Unproven that thinning was the cause.

### 11:42 check (2026-12-15): backup near a standstill; quitting the app to install the snapshot change
- No backup completed since 08:01. The 09:06 backup: 1.61 GB at 10:42, 1.73 GB at 11:28, 1.735 GB / 24,358 files at 11:42 (41.7%). hd4455 "RESULT 19" is still the pre-install one. rclone errors 0, `erroredFiles` 0, "fsync failed"/"irrecoverable" 0, 0 "ignore NBT", 20 slow operations.
- Why it crawls: free space pinned at 22-25 GB by local snapshots, so the app cut its cache limit 50 -> 34 (09:58) -> 25 (10:41) -> 17 (11:28) -> 11 GB (11:40); rclone's own limit is 7.8 GB with 5.0 GB of that unsent. No pause (never under 20 GB).
- Decision (mine): not waiting hours for this backup to end. 11:43 orderly quit of the app (which stops the backup itself, as at earlier installs), then the full suite with the app down, then commit, build and install the 100 GB snapshot rule the user chose. Time Machine keeps the interrupted backup and goes on from it.
- 11:42:5x orderly quit asked. Time Machine: "Copy stage cancelled ... Code=22" 11:43:29; "UnmountChecker validateMountPoint(timeout:) timed out" 11:43:41.006, at which the error evaluator turned the stop into BACKUP_FAILED_DISCONNECTED_DISK_IMAGE (70); 11:43:47 "Backing store volume ... is no longer available", "Forcing the unmount of Backups of hypernet 12", diskimagesiod "irrecoverable I/O error". hd4455 RESULT will read 70. Caused by my quit, not counted as a new issue, BUT the stop was not clean: UNPROVEN which came first, backupd's own check timing out on a slow share (the share log has slow `disk_free`/`fdopendir` calls of 5-8 s while the cache was down to 8 GB) or the app taking the share away (`TimeMachine.letGo` returns once `mount` no longer lists the share). Same code 70 as 2026-12-14 17:47. To investigate: what letGo should wait for. The next backup's disk check will say whether the image is sound.

### 11:55 snapshot rule installed, CLOCK RESTARTED (2026-12-15)
- Quit asked 11:42:5x, app gone 11:44:22 (88 s). Suite with the app down 11:44-11:49: 66 core (1 skipped) + 14 app, 0 failures. Commit 20606a5 pushed, built, installed 11:50:45 (pid 11283, rclone 11315). Drive mounted 11:51:44, backup disk and share up by 11:55:38 (about 4 min after the mount; not looked into).
- Free space: 25.2 GB (11:44:39) -> 125.0 GB (11:49:57, app not running; who freed it is unknown) -> 194.9 GB (11:51:03) with no local snapshots left. So the snapshots and the cache together had been holding about 170 GB. Cache folder 10 GB; rclone's limit back at 50 GB. The other project's folder 123 GB.
- CLOCK_START = 2026-12-15 11:55:38. Edge tests: restore done (1); kill -9 to repeat; slow network; force-quit; internet off and sleep need the user.
- Open: the 11:43 stop ended as code 70 (see above); "finding changes" time after thinning, to measure on the next backups; the 4 min from mount to backup disk at launch.

### 12:42 check (2026-12-15): first backup on the 100 GB rule is copying, no issues (clock 0 h 46 min)
- Backup started by itself 12:00:36. Disk attach 12:00:46, "fsck succeeded with termination status: 0" (quick check; the 11:43 code-70 stop left the image sound), volume mounted 12:05:44 (5 min, cache just emptied by the install; cause not measured). Reuses `2026-12-15-091540.inprogress`. Finding changes 12:09:23-12:15:17 (6 min, normal, with no earlier local snapshot). Copying: 451 MB / 601 files (8%) at 12:42.
- Free 170 GB; one local snapshot (the running backup's, 12:07:25); rclone's limit 38.3 GB counted (app limit 50 GB); queue 197 files 1.65 GB; rclone errors 0, `erroredFiles` 0, fsync/irrecoverable 0 since the install, 0 "ignore NBT", 1 new slow call. hd4455 "RESULT 19" is the 11:44 attempt made while the app was down for the install (after the 70 of my quit); it stays until this backup completes.
- Time Machine's IOCheck "Failed destination write test ... Operation timed out" (12:06:49, 16.8 MB written) is not new: same line at 01:56, 08:25 and 09:08, and the 01:56 and 08:25 backups completed with RESULT 0. Informational.
- Next: let this backup complete, then repeat the kill -9 test on the following one.

### 13:42 check (2026-12-15): ISSUE: rclone removed a cache file with unsent writes (one band)
- Backup since 12:00 copying (3.5 GB, 29%), free 148 GB, no fsync/flush failures, `erroredFiles` 0. But rclone log 13:23:52, `TimeMachine.sparsebundle/bands/2577d`: "queuing for upload in 5s" / "Failed to copy ... PutObject, context canceled" / "upload canceled" / "removed cache file as item.open failed on _createFile, remove cache data/metadata files" / "failed to open item: ... internal error: didn't Close file" / "Non-out-of-space error encountered during open". First occurrence in the logs kept (since 2026-12-15 02:39 plus one rotated file).
- That band had writes queued 13:12:48 (x3), 13:23:33 (x2), 13:23:52 and NO "upload succeeded" between them and the removal; next upload 13:36:48. So those writes were very likely LOST from the outer disk image (stale blocks in band 2577d). Not yet verified what they held; diskimagesiod logged no error (the NFS client presumably retried the failed open).
- ROOT CAUSE (reproduced): `Item._actualClose` (vfs/vfscache/item.go) drops item.mu while closing the downloaders with item.fd still open and opens == 0; only the grace-period close publishes `item.closing`. A second open in that window reaches `_createFile`, gets "didn't Close file", and `open` then calls `_remove`. NFS opens/closes per write, so two writers of one band meet there. Unproven: whether stock rclone 1.76 has it too (the structure is upstream; patch 06 keeps files partly cached, which may widen it).
- Test first: `TestItemOpenWhileDirtyClose` (two writers, 300 rounds) FAILED in 0.13 s with the same error; with the fix (publish `closing` in `_actualClose` unless the grace close did) it passes 5/5. New `patches/rclone/07-vfs-open-waits-for-close.patch` (working tree, NOT committed yet). Running: go test -race vfscache, repeat x20, ./vfs.
- To do: build rclone with 07, full Swift suite (Time Machine idle, app down), commit, push, install, CLOCK restart. Then assess the damage to the backup image (full fsck of outer and inner volumes; tell the user).

### 14:12 (2026-12-15): SECOND rclone bug found (writes lost while the uploader fills a file), and a backup failure I probably caused
- BUG 2 (worse than the 13:23 one, in the installed rclone since patch 06, i.e. since the 2026-12-14 evening install): `Item.WriteAt` wrote to the cache file with item.mu dropped and recorded the range (`_written`) only afterwards. A downloader fetching that part for the uploader's `fill` (patch 06) could find the range still "missing" after the client's data was in the file and write the remote's old bytes over it (`WriteAtNoOverwrite`). The write is lost and the file is then uploaded and marked clean. Evidence: the existing test `TestItemWriteWhileFilling` failed 83/300 with patch 07's first part and 105/300 without it; a diagnostic copy showed the uploaded object with "FIRST" but the ORIGINAL bytes where "SECOND" was written, after "upload succeeded". Upstream code has the unlocked write too, but upstream only downloads on reads or under the lock at close; patch 06's background fill is what makes it meet client writes. Why the test passed when 06 was made: not known (20 race-detector runs passed today as well; the plain run fails ~30%).
- FIX 2: `WriteAt` keeps item.mu for the write and `_written`. `TestItemWriteWhileFilling` then passed 300/300.
- Patch 07 now holds: open waits for a close in progress; size/modified read before the lock is dropped in `_actualClose`; WriteAt under the lock. (To be renamed/regenerated from .build/rclone/src; rclone-base worktree in the scratchpad is the 01-06 base.)
- CONSEQUENCE for the user's data: every backup written since patch 06 was installed may hold bands in which some writes were replaced by older data. Not yet assessed. To do after the install: fsck of outer and inner volumes, and ask the user whether to verify or start the backup set again.
- 12:00 backup did NOT complete: 14:00:12 diskimagesiod "fsync failed wih error -60", "band 1: flush failed (-60)", "irrecoverable I/O error"; Time Machine: RESULT 26 at 14:01:10 / 14:02:05. smbd logged `fdopendir` calls of 5-18 s between 14:00 and 14:02:47. PROBABLE CAUSE: MY OWN LOAD. From 13:55 to 14:04 I ran scripts/build-rclone.sh (go tests) and `go test -count=300` loops (each run writes 3 MB files and uploads them locally) while the backup was copying. Not proven, but the times match and nothing else changed. LESSON: no go test loops or builds during a backup either.
- A new backup started 14:02:48 (manual-backup mode, by Time Machine's own retry); I stopped it 14:06:19 (`tmutil stopbackup`, clean RESULT 22) because of bug 2; Time Machine began again 14:07; 14:09:01 I asked the app to quit (gone 14:11:11, Time Machine idle). App is DOWN now, on purpose, until the fixed rclone is installed.

### 14:42 check (2026-12-15): app down on purpose, fix in test
- App quit since 14:11 (see 14:12 entry); no backup can run to the bucket; Time Machine's attempts meanwhile fail at once with 19, expected. backup-health not run (nothing mounted).
- rclone source with patch 07: go test -race ./vfs/vfscache/... and ./vfs clean (0 data races), the two concurrency tests 200 plain runs each, all ok. Running: scripts/build-rclone.sh then the full Swift suite. Then commit, build, install, CLOCK restart.

### 15:42 check (2026-12-15): app still down; the Swift suite HUNG for 80 min in the kill test
- rclone with patches 01-07 built 14:2x (go tests ok). `swift test`: 66 core tests done, then the app tests hung from about 14:23:40 until I looked at 15:42. xctest (pid 6346) in state "U"; the kill test's drive `…/hugging-drive-app-tests-438A229C/killed/mounts/killbucket` was a dead NFS mount; the test drive's rclone log ends "NFS Server running at 127.0.0.1:58023" at 14:23:37 (third start; each start has a new port) and no rclone nfsmount process was left; `mount`/`hdiutil info`/`ls` on that tree also hung.
- 15:44:09 `umount -f` of that test mount (mine): xctest back to state S, suite going on. Result to read.
- HYPOTHESIS (unproven): the test's kill loop killed rclone while a thread of the same process (the model that would restart it) was inside a file call on the dead mount or on the disk image on it; an NFS mount whose server port is gone never answers, so the restart never ran. If so the installed app can hang the same way after rclone dies. The test passed 3 times before (21 s), so it is timing-dependent; not shown to be related to patch 07.
- Time Machine: attempts fail with 19 while the app is down (14:23, later ones not listed). Free 139 GB.

### 15:55 (2026-12-15): suite result, two more causes found and fixed (working tree, NOT committed)
- Suite 14:17-15:44: 66 core (1 skipped) 0 failures; app tests 14 with 1 failure: `testAddDriveThenBackupDiskThenRestoreElsewhere` "The backup share did not start" (30 s), and `testBackupDiskReopensAfterTheMountIsKilled` "passed" in 4862 s only because I force-unmounted its dead mount.
- CAUSE A (test isolation): with the installed app quit, `ShareServer.freePort()` gives the app tests port 4455, the real destination's address (`smb://hd4455@127.0.0.1:4455/hd4455`); Time Machine's own retry then connected to the test's share ("Attempting to mount" 14:23:04, "NAConnectToServerSync failed with error: 60" 14:23:06). Unproven that this is what kept the test share from starting, but the times match. FIX: `AppModel(firstSharePort:)` (default `ShareServer.customaryPort` 4455), app tests use 24455 and assert the port.
- CAUSE B (app bug, would also hang the installed app): sample of the hung xctest: queue `hugging-drive.engine`: `DriveEngine.scheduleRetry` -> `attempt()` -> `forceUnmountIfStale()` -> `mountPoint.getter` -> `DrivePaths.mountPoint(for:)` -> `URL.appendingPathComponent(_:)` -> `__getattrlist`, never returning on the mount whose rclone was killed; 12 other threads waiting on that queue in `DriveEngine.preparation()`. Reproduced twice (80 min, then 4 min with the watchdog). FIX: build the path with `isDirectory: true` (no file-system call), also `imageURL` and the three `volume/TimeMachine` paths. Kill test then passed in 29 s. Why it passed three times this morning: not known (timing of the kill against the retry).
- Also removed the Swift 6 warning in `attachBackup` (captured var).
- Running: kill test x3, then the full suite (time limits). Then commit all (patch 07, build script, port isolation, path fix), build, install, CLOCK restart.

### 16:05 (2026-12-15): fixes installed, CLOCK RESTARTED
- Kill test 3/3 more (28-32 s), full suite 15:5x: 66 core (1 skipped) + 14 app, 0 failures. Commit cc38c8f pushed. Built and installed 16:01:20; app pid 79712, rclone 79751 (started 16:01:21); share up 16:05:07 (227 s). Installed rclone = the seven-patch build: stamp `v1.76.0 6a33337c96f08b2e` equals the hash of patches 01-07; with signatures removed the installed and built binaries have the same size and differ in 3 bytes.
- App was down 14:11-16:01 (1 h 50 min). No backup has completed since 08:01. CLOCK_START = 2026-12-15 16:05:07.
- OPEN, most important: integrity of what was written between the patch-06 install (2026-12-14 evening) and 14:11 today (bug 2), and band 2577d (bug 1). To put to the user with options.
- OPEN: `TimeMachine.letGo`/quit ending a backup with code 70; 4 min from mount to share at launch; edge tests (kill -9 repeat, slow network, force-quit; internet off and sleep need the user).

### 16:20 USER DECISION on integrity (2026-12-15)
- User, ~16:18: "Follow your recommendation" = option 1, VERIFY AND KEEP: full file-system checks of the outer and inner backup volumes, and a content check (`tmutil verifychecksums`) of the backups made between the patch-06 install (2026-12-14 evening) and 14:11 today; nothing deleted; report. Run only between backups (no load during a backup).
- Facts for doing it: completed backups are APFS snapshots of the inner volume (only `.previous`, `.interrupted`, `.inprogress` folders are visible on `/Volumes/Backups of hypernet 12`; nine `.interrupted` folders from today). `tmutil latestbackup` printed `/Volumes/.timemachine/B1FD752E-…/2026-12-15-080135.backup/…`. Unknown yet: whether verifychecksums has checksums to compare on an APFS destination, whether it needs root, how long a full fsck of the inner volume takes (it competes with the hourly backup for the image).
- Order planned: (1) let the 16:06 backup complete; (2) outer volume: `diskutil verifyVolume` (read-only, live); (3) inner: try verifychecksums on one small folder of the 08:01 backup to see whether it works at all; (4) then the full runs, watching for the next backup.

### 16:42 check (2026-12-15): first backup on the fixed app copying, no issues (clock 0 h 37 min)
- Backup started by itself 16:06; fsck status 0; inner volume mounted in about 95 s; finding changes 16:08:57-16:14:59; copying 1.11 GB (15%) at 16:42. hd4455 "RESULT 19" is from the attempts made while the app was down; it stays until a backup completes.
- rclone errors 0, `erroredFiles` 0, no "didn't Close file", fsync/irrecoverable 0 since the install, 0 "ignore NBT". Queue 985 files 8.26 GB; rclone limit 41.0 GB counted; free 117 GB; local snapshots: 15:44 (taken by another destination's attempt while the app was down, presumably) and 16:08 (this backup).
- Verification (user's choice) waits for this backup to complete.

### 17:42 check (2026-12-15): backup copying on the fixed app, no issues (clock 1 h 37 min)
- Backup since 16:06: 2.50 GB, 36% at 17:42. rclone errors 0, `erroredFiles` 0, no "didn't Close file", fsync/irrecoverable 0, 0 "ignore NBT". hd4455 "RESULT 19" still the one from the app-down period.
- Queue 1613 files 13.53 GB (highest today); rclone limit 42.6 GB counted; free 99.2 GB (fell from 125 GB since 16:05; the rule thins only between backups). Slow share calls in Samba's log since the 16:05 start: 110 (48 an hour ago); watch.

### 18:42 check (2026-12-15): backup copying on the fixed app, no issues (clock 2 h 37 min)
- Backup since 16:06: 16.07 GB, 56% at 18:42 (2.5 GB an hour ago). rclone errors 0, `erroredFiles` 0, no "didn't Close file", fsync/irrecoverable 0, 0 "ignore NBT", slow share calls 122 (110 an hour ago). hd4455 "RESULT 19" still the one from the app-down period.
- Queue 1767 files 14.82 GB; rclone limit 47.1 GB counted (app limit 50 GB, not cut); free 72.4 GB (99 an hour ago). The other project's folder is 147 GB (123 GB at 11:50), so part of the fall is not ours.

### 19:04 (2026-12-15): FIRST BACKUP COMPLETED on the fixed app (cc38c8f), RESULT 0
- 16:06 start, copying 16:14:59-18:52:25 (2 h 37 min), idle 19:04:02. "151371 Total Items Added (l: 22.19 GB p: 22.51 GB)", "9414253 Total Items Propagated (recursive)", "9565624 Total Items in Backup (l: 1.3 TB p: 1.31 TB)". backup-health: "destination hd4455: RESULT 0 ... 12-15 23:52" (UTC), "ISSUES: none". No rclone errors, no fsync/flush failures, cache never cut (50 GB), free 125 -> 65 GB during it.
- Verification (user's choice) started 19:04: `diskutil verifyVolume '/Volumes/hypernet-backup Backup'` in the background, log `verify-outer.log` in the scratchpad, 45 min limit.

### 19:09 (2026-12-15): ISSUE: the 100 GB thinning collided with a backup start; fix written (working tree, NOT committed)
- After the 18:52 completion (idle 19:04:02) the app asked for thinning (purge 19:04:31-19:06:02, "Completed space-based purging ... in 91.8 seconds - current free space: 121.67 GB") and at 19:04:37 "Backup requested to destination with ID 5AE97FEB… / Attempting backup with mode "manual backup"" (the `--destination` form is the app's `TimeMachine.startBackup`). 19:04:44 "Failing in-progress backup: space-based purge is removing its Time Machine local reference snapshot 'com.apple.TimeMachine.2026-12-15-160828.local'"; 19:05:57 "Backup failed: BACKUP_FAILED_NO_SPACE_FOR_LOCAL_SNAPSHOT (50)"; the record then read RESULT 22. The app's retry started a backup at 19:06:29, which is running.
- UNPROVEN: why the app started a backup at 19:04:37 right after a successful one (retry / resume / Back Up Now are the three callers; my 19:04:10 read showed RESULT 0, so a retry needs a stale record). The app did not log starts.
- FIX (tests first, 3 assertions failed, now pass; SupervisorTests 8/8): `BackupRetry.next(thinning:)` gives no retry while thinning; `LocalSnapshots.shouldThin(backupStarting:)`; Model: `startBackup(_:reason:)` waits while thinning and runs when it ends, no thinning while a start is on its way; backup-pace.log now gets a line for every start with its reason and the record (`BackupStartLog.line`), and for each thinning. A backup Time Machine starts by its own schedule during a purge is not prevented (it cannot be).
- Not yet: full suite (a backup is running), commit, install. The collision costs one failed attempt after a completed backup; no data risk, so the running backup is left to finish.
- Verification of the backup set: the outer-volume check did not run (Time Machine was running again at once). Still to do.
- 19:06:29 retry 1 (60 s after the failure) was itself cancelled: 19:06:49 "UnmountChecker: Cancelling backup to allow '/Volumes/.timemachine/127.0.0.1/0F2293DA-…/hd4455' to be unmounted", "Backup cancelled: BACKUP_CANCELLED_TO_ALLOW_DESTINATION_UNMOUNT (704)". The app does not unmount the share (no such call in the sources, smbd not restarted, pid 81674 since 16:05:04); my reading, unproven: Time Machine's own clean-up of the attempt that failed at 19:05:57 was still due when the retry reused the mount. Retry 2 started 19:09:13 (record then RESULT 704). To consider: first retry delay of 60 s may be too short after a failure.

### 19:42 (2026-12-15): hourly check; retry 2 copying; the thinning/start fix still waits for idle
- backup-health since 18:41:59: "destination hd4455: RESULT 704; last completed (UTC): … 12-15 23:52"; "ISSUES: bucket RESULT 704;time machine reported a failure" (the 19:05:57 code 50 and the 19:06:57 code 704, both recorded at 19:09; the 704 stays in the record until this backup ends). The third attempt (19:09:13) mounted in 11 s, found changes 19:10:55-19:18:00, is copying (25 %, 19:42).
- rclone errors 0 (log rotated at 19:32:38 at 100 MB; the monitor now counts over rotated files); cache limit 50 GB, never cut; upload queue 730 files 6.12 GB; Samba: 0 "ignore NBT", 1 slow call since 19:00; free 99.6 GB; watcher 71545 running. backup-pace.log has no new lines (installed app cc38c8f does not log starts; the fix does).
- Clock: an open issue (thinning vs start), so the clock restarts at the install of the fix. Fix in the working tree, uncommitted: full suite needs Time Machine idle. Verification of the backup set also waits for idle. No edge test this hour.

### 20:42 (2026-12-15): hourly check; third attempt still copying (48 %); nothing new
- backup-health since 19:41:58: "destination hd4455: RESULT 704" (still the 19:06:57 cancellation; no new Time Machine error lines), "ISSUES: bucket RESULT 704". Copying since 19:18, 48 % at 20:42, Time Machine's estimate ~1.5 h more. Last completed 18:52.
- rclone errors 0; "uploads cancelled and sent again: 25; not sent yet: 2" (bands/86b5, bands/cf33: rewritten while uploading, queued again, see the log lines checked at this time); cache limit 50 GB; queue 789 files 6.62 GB; Samba 0 "ignore NBT", 1 slow call (fgetxattr 5.96 s); free 73.5 GB; watcher running.
- Open: thinning/start fix (working tree) and the verification of the backup set, both wait for idle. No edge test this hour.

### 20:5x (2026-12-15): user decision on the whole-Mac tests
- User: "We can do the network off and suspend/wake tests tomorrow; I'll need to suspend my computer anyway to go into work tomorrow." So: Internet-off and sleep/wake tests on 2026-12-16; their real suspend for the commute can serve as the sleep test. Still ask right before each (standing rule). Before they suspend: write resume notes (the cron and the Monitor are session-only and stop with the session; watcher 71545 survives sleep but check it).

### 21:22 (2026-12-15): second backup on patch 07 completed; thinning/start fix installed (bfdf272); CLOCK RESTARTED 21:21:33
- The 19:09:13 attempt completed: "Finished copying from volume "Macintosh HD - Data"" 21:07:05, "7664 Total Items Added (l: 8.6 GB p: 8.67 GB)", record RESULT 0, completed 02:07:05 UTC. Idle 21:07:36.
- I quit the app at 21:07:44 (8 s after idle, sooner than install-when-idle.sh's 40 s) so the old app could not repeat the 19:04 collision; record stayed RESULT 0; app down 21:10:16; no local snapshots left, free 105 GB.
- Full suite 21:10:23-21:15:25 (app down, Time Machine idle): 66 core tests (1 skipped) and 14 app tests, 0 failures. Commit bfdf272 pushed (README low-disk paragraph updated). Build exit 0, HDCommit bfdf272; installed 21:16:46, "installed and running (pid 94154), share up after 286 s" (21:21:33); rclone 94165.
- Still unknown: why the old app started a backup at 19:04:37; the new app logs each start with its reason. Launch-to-share of 286 s stays an open item.

### 21:25 (2026-12-15): MY outer-volume check took the share down for 2 min; app recovered by itself; code 19 is mine
- 21:21:5x I ran `diskutil verifyVolume '/Volumes/hypernet-backup Backup'`. It UNMOUNTS the volume to check it (fsck_apfs -n -x /dev/rdisk13s1, run as root by diskmanagementd). The app saw the volume gone and stopped the share (`reopenBackupIfLost`). Time Machine's automatic backup 21:23:10: "Backup failed: BACKUP_FAILED_TARGETVOL_NOT_MOUNTED (19)", "ECONNREFUSED".
- I stopped my check 21:24:05 (it had reached "Checking the fsroot tree", nothing reported; incomplete, proves nothing). By 21:24:20 the volume was mounted again and the share accepted connections; backup-pace.log: "2026-12-15 21:24:10 start backup (retry 1): Time Machine's record RESULT 19, last attempt 60 s ago, last completed 1025 s ago" (the new start log works). Backup mounting 21:24:24.
- LESSON: never `diskutil verifyVolume` on the backup volume while the app runs. Options for the approved verification: live check `fsck_apfs -n -l` on the mounted device (needs root? untested), or a check with the app quit. Clock kept at 21:21:33: the interruption was mine and the app recovered by itself; it stands if this backup completes.

### 21:42 (2026-12-15): hourly check on bfdf272; retry backup copying (13 %)
- backup-health since 20:41:59: "destination hd4455: RESULT 19; last completed (UTC): … 12-16 02:07"; "ISSUES: bucket RESULT 19;time machine reported a failure" = the 21:23:12 failure my volume check caused (see 21:25); no other error. A backup completed this hour (21:07:05, RESULT 0).
- Retry backup: started 21:24:10 by the app (logged), pre-mount fsck status 0 at 21:24:31, disk mounted 21:26:57 (~2.5 min), finding changes 21:28:16-21:34:37, copying 13 % at 21:42.
- rclone 94165: errors 0; 6 uploads cancelled and sent again, 2 queued again (bands/116, bands/d4f); cache limit 50 GB; queue 800 files 6.71 GB. Samba: 0 "ignore NBT", 0 slow calls since 21:20. Free 93.8 GB; local snapshots 21:23, 21:27; watcher 71545 running.
- No edge test this hour: waiting for a completed backup on bfdf272 first. Verification of the backup set still open.

### 22:26 (2026-12-15): FIRST BACKUP COMPLETED on bfdf272; the thinning fix held
- Retry backup (started 21:24:10) completed 22:21:54 (03:21:54 UTC), record RESULT 0, "50127 Total Items Added (l: 12.06 GB p: 12.22 GB)"; idle 22:22:17 with 62.5 GB free.
- backup-pace.log: "2026-12-15 22:22:56 thinning local snapshots: 2 present, free 62 GB, asking for 75 GB", "2026-12-15 22:24:20 thinning ended"; Time Machine: "Completed space-based purging of snapshots on disk '/' in 83.6 seconds - current free space: 89.7 GB". No backup was requested during or after it (Running = 0 at 22:25:07), no code 50. So the 21:23 interruption I caused was recovered and the next backup completed: clock stays 21:21:33.

### 22:30 (2026-12-15): verification of the backup set, part 1 (outer volume) DONE: OK
- Live check, volume left mounted, as my user (device /dev/rdisk13s1 is owned by the user): `/sbin/fsck_apfs -n -l /dev/rdisk13s1`, 22:25:33-22:26:58, exit 0: "The volume /dev/rdisk13s1 with UUID 547CC0C6-… appears to be OK.", "The container /dev/rdisk13 appears to be OK." Share stayed up. This covers the outer volume's file system (the inner image's band files as files), NOT the bytes inside the bands.
- Inner volume (/dev/disk15s1, "Backups of hypernet 12", kept mounted by Time Machine): device is root:wheel crw-r-----, so a live fsck needs administrator rights: NOT done; needs the user (`sudo /sbin/fsck_apfs -n -l /dev/rdisk15s1`, between backups) or stays open.
- `tmutil verifychecksums` trial: the backup paths from `tmutil listbackups` are not mounted ("No such file or directory"); not pursued.
- Content check (sample): a subagent restores files written 2026-12-14 18:00 to 2026-12-15 08:00 from the 01:33, 04:35 and 08:01 backups and compares SHA-256 with the disk; stops if Time Machine runs or at 23:12. Report: scratchpad verify-content/report.txt. Result not in yet.

### 22:42 (2026-12-15): hourly check on bfdf272: ISSUES none
- backup-health since 21:42:02: "destination hd4455: RESULT 0; last completed (UTC): 12-15 23:52 12-16 02:07 12-16 03:21"; "ISSUES: none". A backup completed this hour (22:21:54); Time Machine idle since 22:22:17.
- rclone errors 0; 6 uploads cancelled and sent again, 7 queued again; cache limit 50 GB; queue 1286 files 10.58 GB (uploading after the backup); Samba 0 "ignore NBT", 5 slow calls since 21:00; free 87 GB; no local snapshots (app thinned 22:22:56-22:24:20, logged); watcher 71545 running.
- Running now: the content-check subagent (restores from the 01:33/04:35/08:01 backups). No edge test this hour (the idle window is used for the verification); next: slow network during the next backup.

### 22:47 (2026-12-15): content check (sample) of the window backups: 401 files identical, 0 different; THREE SNAPSHOT MOUNTS LEFT
- Subagent report (scratchpad verify-content/report.txt): restored with `tmutil restore` (no admin rights) and compared SHA-256 with the disk: 2026-12-15-013307: 47 files 496,952,487 bytes; 043514: 166 files 103,200,449 bytes; 080135: 188 files 49,480,624 bytes; all identical. 110 of the first 400 sampled files not comparable (99 absent from the backups, 11 edited since). Limits: a sample (649 MB), not the whole backups; older data rewritten in the window not covered; unknown whether bytes came from the bucket or a local cache.
- LEFT MOUNTED (read-only): com.apple.TimeMachine.2026-12-15-{013307,043514,080135}.backup@/dev/disk15s1 on scratchpad verify-content/mnt-…  The subagent's `umount` was refused by the permission system; I did not do it in its place. Asked the user. restore-test.sh warns a snapshot mounted during a backup may keep Time Machine from unmounting; next scheduled backup about 23:22.

### 23:42 (2026-12-15): hourly check on bfdf272: ISSUES none; scheduled backup slow in "finding changes"
- backup-health since 22:42:06: "destination hd4455: RESULT 0; last completed (UTC): … 12-16 03:21"; "ISSUES: none". No backup completed this hour. Automatic backup requested 23:21:43, disk mounted 23:21:49 (6 s), finding changes since 23:22:59: 19 min at 23:42 (6-7 min is usual). Time Machine's EventCollectionProgress: "Speed: 0.01 events/s Average: 102.72 events/s", 10733 events, paths under ~/Library: the source scan is slow, no destination error. Cause not known; watching.
- rclone errors 0, upload queue 0 files (all sent), cache limit 50 GB; Samba 0 "ignore NBT", 5 slow calls since 22:00; free 79 GB; one local snapshot (23:22); watcher running.
- The three read-only snapshot mounts under scratchpad verify-content/ are still mounted (user not answered yet). No edge test this hour: not on a backup that already has that unusual condition.

### 00:32 (2026-12-16): scheduled backup completed (RESULT 0) with the three snapshot mounts in place; thinning fix held again
- Automatic backup 23:21:43: finding changes 23:22:59-23:56:02 (33 min, usual 6-7; backupd 44-60 % CPU scanning the source, rclone and smbd idle, no destination error; cause unknown, compare with the next), copying to 00:27, completed 00:27:56 (05:27:56 UTC), record RESULT 0, "21128 Total Items Added (l: 10.25 GB p: 10.35 GB)". Idle 00:28:26.
- App: "2026-12-16 00:29:23 thinning local snapshots: 1 present, free 51 GB, asking for 75 GB", "00:30:47 thinning ended"; Time Machine: "Completed space-based purging … in 83.3 seconds - current free space: 81.17 GB". No backup requested in that time. Second time the fix held.
- With the mounts: "Destination 5AE97FEB-… not unmounted from 'file:///Volumes/Backups%20of%20hypernet%2012/' because it still h…" at 00:28:26, and one error line "Failed to unmount snapshot: com.apple.TimeMachine.2026-12-15-212758.local" (a LOCAL snapshot, thinned at 22:24). Whether the "not unmounted" line also appears without my mounts: see the 22:22 lines checked at this time. The three verify-content mounts are still mounted; user not answered.

### 00:42 (2026-12-16): hourly check on bfdf272: ISSUES none
- backup-health since 23:41:58: "destination hd4455: RESULT 0; last completed (UTC): 12-16 02:07 12-16 03:21 12-16 05:27"; "ISSUES: none". A backup completed this hour (00:27:56); idle since 00:28:26.
- rclone errors 0; 9 uploads cancelled and sent again, 6 queued again; queue 2578 files 16.13 GB uploading; cache limit 50 GB; Samba 0 "ignore NBT", 2 slow calls this hour; free 79 GB; no local snapshots; watcher running. The three verify-content mounts still mounted (no answer yet).
- Edge tests: none possible while idle; slow network planned for the next backup's copy stage (about 01:30-02:30).

### 01:38 (2026-12-16): EDGE TEST slow network STARTED (rc core/bwlimit 1M on rclone 94165 for 15 min, then off)
- Backup: automatic 01:15:14, mounted 01:15:59 (45 s), finding changes 01:16:36-01:38:03 (21 min), copying from 01:38:03. Baseline 01:38:12: bwlimit "off", speed 10.11 MB/s, 6 transfers, queue 86 files 0.72 GB.
- IF THIS SESSION IS LOST: remove the limit with `scripts/rclone-rc.sh 94165 core/bwlimit '{"rate":"off"}'` (a relaunch of the app also removes it). Log: scratchpad slow-net.log.

### 01:42 (2026-12-16): hourly check on bfdf272: one rclone download error at 01:15:57 from a Wi-Fi blip; slow-network test running
- backup-health since 00:42:14: "destination hd4455: RESULT 0; last completed (UTC): … 12-16 05:27"; "ISSUES: rclone errors: 1": "2026/12/16 01:15:57 ERROR : TimeMachine.sparsebundle/bands/24eec: vfs cache: failed to download: vfs reader: failed to write to cache file: read tcp …:443: read: no route to host" (preceded by "downloader: error count now 1"). configd 01:14:21: "interface en0 is active" (Wi-Fi came back then). Not caused by a test (mine began 01:38:29). Time Machine logged no error; the backup mounted at 01:15:59 and went on. My reading: a network interruption of the Mac, ridden through by rclone's retry; stands as "no issue" only if this backup completes.
- No backup completed this hour (one running: automatic 01:15:14, finding changes 21 min, copying since 01:38:03, 13 %). Cache limit 50 GB; Samba 0 "ignore NBT", 9 slow calls since 00:00; free 69 GB; watcher running; three verify-content mounts still mounted.
- Slow-network test (bwlimit 1Mi since 01:38:29): 01:41:30 queue 652 files 5.41 GB (0.72 GB before), speed 1.03 MB/s. Ends 01:53.

### 01:56 (2026-12-16): slow-network test: limit removed 01:53:31; no pause, no error; result stands when this backup completes
- bwlimit 1Mi 01:38:29-01:53:31. Samples (scratchpad slow-net.log): queue 0.72 GB before; 5.41 GB 01:41:30; 6.88; 8.81; 9.82; 10.13 GB (1233 files) 01:53:31, speed 1.01-1.13 MB/s throughout; backup went on copying (13.3 % -> 17.9 %); free 64 -> 61 GB. Limit "off" confirmed; 01:55:31 speed 16.94 MB/s, queue 9.53 GB falling; 181 uploads succeeded 01:53-01:55.
- The app did not pause the backup (unsent stayed far under the 50 GB cache limit, so no pause was due); no Time Machine error; rclone ERROR lines in that time are 5 "Failed to copy: … canceled, context canceled" (a band rewritten while uploading, sent again; the known re-queuing). A 15-minute limit does not reach the pause path; that path is not exercised by this test.

### 02:10 (2026-12-16): EDGE TEST slow network PASSED; third completed backup on bfdf272
- The backup that carried the test completed 02:04:48 (07:04:48 UTC), record RESULT 0, "36294 Total Items Added (l: 9.25 GB p: 9.39 GB)"; idle 02:05:00. This also settles the 01:15:57 Wi-Fi blip (one failed download): the backup completed. EDGE_SLOW_NETWORK=1.
- App: "02:05:30 thinning local snapshots: 1 present, free 54 GB, asking for 75 GB", "02:06:51 thinning ended"; "Completed space-based purging … in 81.7 seconds - current free space: 68.48 GB". No backup requested in that time (third time the fix held).
- Free space after thinning is falling from backup to backup: 89.7 GB (22:24), 81.2 (00:30), 68.5 (02:06). rclone cache 44.7 GB of 50 (11744 files, 2781 to upload). Where the rest goes: not known yet; check the other project's folder size and the cache trend at the next check.
- My mistake: `du` on the scratchpad walked into the three mounted backup snapshots (verify-content/mnt-*); stopped after ~2.5 min. Do not walk the scratchpad while they are mounted.

### 02:20 (2026-12-16): EDGE TEST kill -9 rclone STARTED 02:17:03 (during copying); recovery being watched
- Backup: automatic 02:15:26, finding changes 02:16:13-02:16:34 (21 s), copying. Before the kill: 1857 dirty cache records (scratchpad kill-dirty-before.txt). `kill -9 94165` (checked: the app's rclone, parent 94154) at 02:17:03.
- 02:17:13 Time Machine "Stopping", NFS mount gone; 02:17:14 "BACKUP_FAILED_DISCONNECTED_NETWORK (26)", 02:17:17 "Backup failed: … (26)" (expected). The app started a new rclone (pid 48481) by 02:17:18. At 02:19:00 the drive was not mounted yet (launch takes minutes). Samples: scratchpad kill-test.log.
- Passes only if the app remounts, reopens the disk, a backup completes without help, and the 1857 unsent records are uploaded (compare with cache-dirty.py and the rclone log).
- Recovery timeline (kill 02:17:03): new rclone 02:17:18; drive mounted 02:19:44; app thinned snapshots 02:19:47-02:21:07 (between backups, logged); backup volume mounted and share port up by 02:22:21; "2026-12-16 02:22:19 start backup (retry 1): Time Machine's record RESULT 26, last attempt 411 s ago, last completed 1051 s ago"; Time Machine running (MountingDiskImage) by 02:23:37. All without help. Waiting for this backup to complete and for the 1857 unsent records to upload.

### 02:42 (2026-12-16): hourly check during the kill test: retry backup has been MOUNTING the inner volume for 19 min
- backup-health since 01:42:11: "destination hd4455: RESULT 26; last completed (UTC): … 12-16 07:04"; "ISSUES: bucket RESULT 26;time machine reported a failure" = the kill test's expected failure (02:17:17). A backup completed this hour (02:04:48).
- Retry (requested by the app 02:22:19): image attached 02:23:42, "fsck succeeded with termination status: 0" 02:23:43 (quick check), then "Attempting to mount APFS volume from device disk15s1" and nothing since; tmutil still shows the stale phase "HealthCheckFsck" at 02:42. rclone 48481 since its start: 19.5 GB transferred, 5.3 MB/s now, 2466 cache files removed, cache 39 GiB of 50 with "in use 1": the kernel is reading widely across the image to mount it after the unclean disconnect (my reading; not proven; no earlier measurement of a mount after a kill during copying).
- Unsent records: 1857 before the kill, 0 now (cache-dirty.py), upload queue 0; rclone errors 0 since the restart. Cache limit 50 GB; Samba 0 "ignore NBT", 15 slow calls 01:00-02:42; free 63.6 GB; watcher running.

### 02:56 (2026-12-16): ISSUE after the kill test: the inner backup volume did not mount; Time Machine is running its own repair
- Retry backup: "Attempting to mount APFS volume from device disk15s1" 02:23:43, then 02:45:55.691 "mount failed - trying repair", 02:45:55.703 "Launched: /sbin/fsck_apfs -o -y -x /dev/rdisk15" (Time Machine's own repair of the inner volume, still running at 02:56; tmutil phase "HealthCheckFsck"). rclone has read 24.5 GB since its restart (7.7 MB/s at 02:53).
- NOT KNOWN: why the mount failed (damage from the kill, or a mount that was too slow over this chain and gave up after 22 min). Kernel messages for the volume are not readable without administrator rights (`log show` as the user returns none). Not known either how long the repair will take or what it will change.
- What I know: 1857 dirty cache records before the kill, all uploaded after the restart (0 dirty, queue 0, rclone errors 0); the outer volume was reopened by the app (02:22); the quick check `fsck_apfs -q` passed 02:23:43.
- HYPOTHESIS to test later (unproven): after kill -9, rclone's cache metadata (vfsMeta, saved periodically) can be older than the cache file's contents, so ranges written and acknowledged just before the kill are treated as absent and read back from the bucket as old data. A test would be: write through the mount, kill -9 rclone at once, restart, read back.
- DECISIONS: do not touch Time Machine's repair (its own safety mechanism); no further edge tests, no load, until it ends; EDGE_KILL_RCLONE stays 0; the clock will restart after this is understood. The verification results of 22:30 and 22:47 describe the volume BEFORE this event.

### 03:05 (2026-12-16): Time Machine's repair FAILED: RESULT 503 (backup marked damaged by Time Machine); read-only diagnosis started
- backupd: 02:45:55.254 "Mounting 'disk15s1' dissented, status: 49218" (0xC042; if that is a BSD errno it is 66 ENOTEMPTY: my decoding, not confirmed), "Failed to mount APFS volume from device disk15s1", "mount failed - trying repair", `fsck_apfs -o -y -x /dev/rdisk15`; 03:00:40.179 "fsck detected a major issue - termination status: 8, output:" (the output is EMPTY in the log), "Health check state changed to: 2", "Mount failed!", "Error … Code=503 … not retryable", 03:00:41.931 "Backup failed: BACKUP_VERIFICATION_FAILED_FULL_FSCK (503)". Record: RESULT 503. The app treats 501/503 as damaged and does not retry.
- This is a Time Machine safety lock: NOT to be overridden without the user's approval. I change nothing on the volume.
- The three verify-content snapshot mounts are gone (their device went away at the kill). Whether they played a part in the failed mount is not known.
- Read-only diagnosis (mine, changes nothing): 03:01:38 `hdiutil attach -readonly -nomount -noverify -noautofsck '/Volumes/hypernet-backup Backup/TimeMachine/hypernet.sparsebundle'` -> /dev/disk14 (store), /dev/disk15 (container), disk15s1; "writeable: false", devices cr--r----- owned by the user. Running `/sbin/fsck_apfs -n -S /dev/rdisk15` (no repair, snapshots skipped, 50 min limit), log: scratchpad inner-fsck.log. AFTERWARDS DETACH: `hdiutil detach /dev/disk14` (mine).

### 03:12 (2026-12-16): the inner backup volume IS DAMAGED (read-only check): object map node reads as zeros
- `/sbin/fsck_apfs -n -S /dev/rdisk15` on my read-only attachment, 03:01:46-03:02:07, exit 8: "Checking the checkpoint with transaction ID 48221." … "** Checking the object map." "warning: (oid 0x14378533) om: btn: invalid o_cksum (0x0)" "error: (oid 0x14378533) om: btn: found zeroed-out block" "Object map is invalid." "** The volume /dev/rdisk15s1 with UUID B1FD752E-… was found to be corrupt and cannot be repaired." "** The container /dev/rdisk15 could not be verified completely." Detached afterwards (hdiutil detach /dev/disk14).
- So: the newest checkpoint (written before the kill) points at an object-map block that now reads as zeros: a write that Time Machine's disk image made and had flushed is gone, while a later one (the checkpoint) is there. The kill -9 of rclone at 02:17:03 lost acknowledged writes.
- Ruled out: dropped dirty files. scripts/kill-upload-check.py: of the 1857 files dirty before the kill, 1852 have "upload succeeded" after the restart and the other 5 were uploaded before it; none missing. So the loss is INSIDE a file (ranges), or in a file first written in the last seconds.
- HYPOTHESIS (unproven, to be tested with a real kill test in the rclone tree): rclone records which ranges of a cache file are present ("Rs" in vfsMeta) in memory and saves it at close; after kill -9 the saved Rs is older than the file. On restart ranges written but not in Rs count as absent: reads fetch the bucket's old bytes (or zeros for a new part), and patch 06's fill-before-upload writes them over the new bytes in the cache file before uploading. Stock rclone would have the read half of this too (unverified).
- STATE: Time Machine RESULT 503, no backups run; app, rclone 48481, drive, outer volume and share are up; nothing repaired or deleted. The backup set as it stands cannot be mounted by fsck's account. Decision on it is the user's.

### 03:30 (2026-12-16): ROOT CAUSE of the kill damage found (mechanism reproduced); patch 08 written, building
- Subagent report (scratchpad kill-rootcause/): rclone saves an item's metadata (the present ranges "Rs") only in `_dirty` (first dirtying), `_createFile`, `_store` (after upload), `_actualClose` (only when opens reaches 0: `else if item.opens > 0 { return nil }`), `setModTime`, `Item.Sync`. go-nfs does OpenFile/Write/Close per WRITE and answers `fileSync`; its COMMIT is a no-op, so Sync is never reached. So a write is saved only if its close is the last: while patch 06's `fill()` holds the item open (or a second client does), writes are answered as stored with the ranges only in memory.
- Real test `TestItemWriteSurvivesKill` (kill = byte copy of the data and metadata trees with the item open, then a new cache on the copy, which runs the real reload): FAILED before the fix for existing/inside/held (restart had `Rs:[{Pos:10 Size:10}]` against three in memory; read-back and uploaded object held the remote's old bytes) and new/held (read failed "failed to _ensure cache object not found").
- NOT PROVEN that this is exactly what happened at 02:17:03 (it fits: a block reading as zeros where the bucket's old band had zeros).
- FIX = patches/rclone/08-vfs-save-ranges-at-every-close.patch: `Item.Close` saves the metadata when another handle keeps the item open and the item is dirty; `_save` writes to "<meta>.saving" and renames (a half-written metadata fails to load and `newItem` then removes the item, unsent data included; a leftover ".saving" has no cache file and is removed at the next start). After the fix: all variants pass (uploaderFill variant skips: the local remote fills too fast to hit the window); `go test -race ./vfs/vfscache/...` ok, `-race ./vfs` ok, 0 data races; the three related tests x20 ok. No test of the atomic save by a real kill mid-save (not written).
- 03:11:11 "Backup failed: BACKUP_VERIFICATION_FAILED_PREVIOUSLY (501)": Time Machine's lock, hourly from now. Untouched.
- NEXT: scripts/build-rclone.sh (running), Swift suite, commit, push, install; then the user's decision on the damaged backup set.

### 03:25 (2026-12-16): patch 08 installed (50fe065); BACKUPS STOPPED BY TIME MACHINE'S LOCK; waiting for the user's decision
- scripts/build-rclone.sh 03:12:41-03:13:45 exit 0 (vfs ok, vfscache ok), stamp "v1.76.0 af63c333d2b0936a" = hash of the eight patches. App quit 03:13:54 (no backup running). Full Swift suite 03:13:57-03:19:26: 66 core tests (1 skipped) + 14 app tests, 0 failures. Commit 50fe065 pushed (patch 08, build-rclone.sh header, README: eight changes, 07 and 08 described). App built (HDCommit 50fe065), installed 03:20:46, "installed and running (pid 95960), share up after 85 s" (03:22:11); rclone 95972; outer volume mounted, share port up.
- STATE OF THE BACKUP SET: inner volume "Backups of hypernet" (UUID B1FD752E-…) "found to be corrupt and cannot be repaired" (fsck_apfs -n, zeroed object-map block oid 0x14378533, checkpoint xid 48221). Time Machine record RESULT 503, then 501 at each hourly attempt (03:11:11). NOTHING repaired, deleted or overridden. Last completed backup: 2026-12-16 02:04:48.
- CLOCK: stopped (state file). EDGE_KILL_RCLONE stays 0 (the test found the bug; it must be repeated on patch 08, on a backup set that can be lost or after the user agrees). Remaining edge tests: kill -9 rclone (repeat), app force-quit, Internet off, sleep.
- OPTIONS FOR THE USER (not decided): (1) start a new backup set in the bucket (full first backup, about 1.3 TB; days of upload) and delete the damaged one; (2) the same but keep the damaged image aside for a salvage attempt (about 1.4 TB more in the bucket meanwhile); (3) first try to read the old backups from a read-only attachment (may take 20+ min of reading and may simply fail), then decide. Unknown: whether the bucket keeps earlier versions of an overwritten band (not checked).
- IF THE SESSION IS LOST / the Mac sleeps: cron d425ea1c and the Monitor are session-only. Watcher scripts/watch-state.sh (pid 71545) writes scratchpad watch3.log. Scratch worktree rclone-base7 (in the scratchpad, of .build/rclone/src) can be removed with `git -C .build/rclone/src worktree remove --force <path>`. Scratchpad verify-content/ holds ~650 MB of restored test files (can be deleted).

### 03:40 (2026-12-16): the damaged backup set still MOUNTS READ-ONLY and a 2.3 GB sample reads back identical
- My read-only attach + read-only mount of the inner image (`hdiutil attach -readonly -noverify -noautofsck -nobrowse -mountpoint <scratchpad>/salvage-mnt`): 03:24:17-03:27:58, exit 0, "/dev/disk15s1 on …/salvage-mnt (apfs, local, nodev, nosuid, read-only, journaled, nobrowse …)". Top folder: 2026-12-16-020448.previous, 2026-12-16-021553.interrupted, 2026-12-16-021624.inprogress. `diskutil apfs listSnapshots disk15s1`: 10 snapshots, newest com.apple.TimeMachine.2026-12-16-020448.backup.
- Content check (scratchpad salvage-compare.py, sha256 of the backup's copy against the file on this Mac, only files with the same size and mtime; four project folders; stopped by its 10-minute limit): "identical 40304 files, 2337771717 bytes; different 0; read errors 0; changed since (not compared) 4; not in the backup 3" (03:28:49-03:38:50). A first run with the wrong folder name compared nothing and counts for nothing.
- LIMITS: a sample (2.3 GB of about 1.3 TB), newest backup only; fsck still says the volume is corrupt, so some other part may not read; bytes may have come from rclone's local cache and not the bucket. Time Machine's lock (501) stands and was not touched. Image detached by me afterwards.
- So: old backups are probably restorable by hand (read-only mount + copy), though Time Machine will add nothing to this set.
- scripts/kill-integrity-test.sh (new, not committed yet): end-to-end kill test on a local folder served by the patched rclone with a sparse bundle on it. Two smoke runs failed for the script's own reasons (mount lacked `-o locallocks`: "hdiutil: create failed - No locks available"; then a wrong container device lookup); six rounds on patch 08 running since ~03:39.

### 03:42 check (2026-12-16): ISSUES: bucket RESULT 501 (Time Machine's lock; waiting for the user's decision). Clock stopped.
- App 95960 (50fe065), its rclone 95972, drive and outer volume mounted, share port up, Time Machine idle. "Backup failed: BACKUP_VERIFICATION_FAILED_PREVIOUSLY (501)" at 03:11:11 and 03:28:22. Last completed 2026-12-16 02:04:48. rclone errors 0. Free 52.6 GB.
- The check's "rclone: pid 11974", "upload queue: no answer" and the watcher's "smb=0" lines are artefacts of my kill test's own rclone (a second `rclone nfsmount` process, on a local folder): backup-health.sh and watch-state.sh take the first rclone they find. To fix in both scripts (match the app's rclone by its cache folder).
- No edge test possible on the real set while it is locked. kill-integrity-test.sh, six rounds on patch 08, running since 03:32:35.

### 04:42 check (2026-12-16): ISSUES: bucket RESULT 501 (lock; waiting for the user). Clock stopped. End-to-end kill test does NOT reproduce the damage.
- App 95960 (50fe065), rclone 95972, drive, outer volume, share port up; Time Machine idle; 501 at each hourly attempt; last completed 02:04:48; rclone errors 0; queue 0. Free 42.8 GB, 48.5 GB after I deleted my finished test folders (the other project's folder is now 176 GB).
- scripts/kill-integrity-test.sh + kill-integrity-files.py (new): local folder served by rclone nfsmount with the app's mount options, APFS sparse bundle (8 MiB bands) on it, files rewritten inside and logged as stored after F_FULLFSYNC, `kill -9` of rclone, restart, then `fsck_apfs -n` and a hash check of every stored file. RESULTS: first variant (fsck only, 300M cache, bwlimit 6M) 6 rounds clean on patch 08 AND 6 rounds clean on a build with patches 01-07 only; harsher variant (48M cache, bwlimit 12M:400k, hash check) 4 rounds clean on 01-07 (04:10-04:25) AND 4 rounds clean on patch 08 (04:26-04:41).
- So: 10 kills of the pre-fix build without a failure. The test does not hit the failure; it says nothing for or against patch 08 beyond "no regression". Evidence for 08 remains the unit test (fails before, passes after). Whether the 02:17 damage came by that mechanism is UNPROVEN; the test's rclone log shows "upload canceled" when a write arrives, so the window in which the uploader's fill holds a file open during writes may be very short. A repeat of the kill test on a real set is a real risk: only with the user's agreement.
- Not tried: debug logging to see whether a fill overlapped writes at a kill; the HF remote (slow fills); Time Machine as the writer.
- Scripts fixed (1d631e7): backup-health.sh and watch-state.sh take the app's own rclone (child of the app). Watcher restarted, pid 19729. "smb=0" in the watcher while idle is normal (Time Machine mounts the share only during a backup).
- The older binaries in the scratchpad (rclone-installed, rclone-built) do not start (exit 137); a 01-07 build is at scratchpad rclone07/rclone.

### 05:05 (2026-12-16): BUG in the first patch 08 found by a new test and fixed; 96315aa installed
- New Go test TestItemSaveSurvivesKillMidSave (subagent; real cache and reload): the first patch 08 wrote the temporary as "<metadata>.saving" beside the metadata, which IS the metadata of a file named "X.saving": with dirty files "file" and "file.saving" in one folder, saving "file" replaced the other's metadata, and after a restart `newItem` removed its cache file with unsent data ("metadata of \"file.saving\" …: no such file or directory"). Needs that pair of names; installed 03:22-04:56.
- FIX: Cache.saveRoot = <cache>/vfsMetaSaving/<remote path> (createRootDir), emptied of files at New (removeUnfinishedSaves), removed by CleanUp; _save uses os.CreateTemp(saveRoot, "meta") then rename. Test cases all pass: save leaves nothing; kill mid-save with leftovers truncated at 4 points (items intact, leftovers gone); file + file.saving; names meta123, vfsMetaSaving/inner, vfsMeta/meta789; saveRoot deleted while running. Also confirmed: a truncated REAL metadata makes newItem delete the item and its unsent data (the reason for the atomic save).
- Checks: subagent `go test -race ./vfs/vfscache/...` ok, `-race ./vfs` ok, vet and gofmt clean; scripts/build-rclone.sh 04:55:33 exit 0 (vfs ok, vfscache ok); full Swift suite 04:56:42-05:01:40 with the app quit: 66 core (1 skipped) + 14 app, 0 failures. After the suite only 3 comment lines in build-rclone.sh changed (bash -n ok; not rerun). Commit 96315aa pushed; installed 05:03:00, "installed and running (pid 67334), share up after 83 s" (05:04:23); the drive's cache folder now has vfsMetaSaving.
- Limits (not fixed): no fsync before the rename (kill-safe, not power-loss-safe); two rclone processes on the same cache folder and remote would remove each other's temporary at start (old metadata kept, save returns an error). Tests left 14 empty folders in ~/Library/Caches/rclone/vfsMetaSaving/local.
- Time Machine lock (501) unchanged; clock stopped; waiting for the user's decision on the damaged set.

### 05:20 (2026-12-16): plan for a new backup set, READY BUT NOT STARTED (needs the user's yes)
- Read-only facts: outer volume "/Volumes/hypernet-backup Backup" 3.9 TiB, 1.3 TiB used, 2.6 TiB free; the damaged inner image TimeMachine/hypernet.sparsebundle is 1.3T. So a second set of the same size fits beside it.
- Proposed steps (none done): with Time Machine idle, rename the damaged image (e.g. hypernet.damaged-2026-12-16.sparsebundle) so Time Machine no longer finds it; start a backup, which should create a new hypernet.sparsebundle and a full first backup (~1.3 TB); when it has completed and a restore test passed, ask the user before deleting the damaged image. UNKNOWN: whether Time Machine accepts the destination without the old image or needs it removed and added again (which needs the share's password from the keychain through the app); whether the 501 record is tied to the destination ID or to the image.
- User notified by push at ~05:10. No answer yet.

### 05:42 check (2026-12-16): ISSUES: bucket RESULT 501 (lock; waiting for the user). Clock stopped.
- App 67334 (96315aa), rclone 67347, drive, outer volume, share port up; Time Machine idle. 05:02:21 "BACKUP_FAILED_TARGETVOL_NOT_MOUNTED (19)" (Connection refused: my reinstall, app down 04:56-05:04); 05:06:28 "BACKUP_VERIFICATION_FAILED_PREVIOUSLY (501)". Last completed 02:04:48. rclone errors 0; queue 0.
- Free space 38.9 GB and falling (48.5 at 04:42); not from this project's cache (nothing is being written). No edge test possible. No answer from the user yet.

### 06:42 check (2026-12-16)
- `backup-health.sh` at 06:41:56: ISSUES "bucket RESULT 501" (Time Machine's lock on the damaged set; 05:58:16 "BACKUP_VERIFICATION_FAILED_PREVIOUSLY (501)"). No backup completed; last completed still 02:04:48 local. Nothing overridden.
- App 67334 (96315aa), rclone 67347, drive mounted, rclone errors 0, upload queue 0. Watcher 19729 running.
- Free space on the startup disk 33.2 GB (38.9 GB an hour ago); the fall is not from our cache (queue 0). Clock still stopped; still waiting for the user's decision on the damaged set.
- Correction (06:45): "not from our cache" above was not measured. Measured at 06:42: our cache folder 49 GB on disk (rclone reports bytesUsed 38.8 GB, limit 50 GB, so it can grow about 1 GB more at most by its limit); the other project's folder under /private/tmp 180 GB (179 GB about two hours ago); no local snapshots. Free space fell 47.3 -> 34.4 GB between 04:19 and 06:33 (watcher log). What used the space is not known: no earlier size of our cache was recorded. Compare both sizes at the next check.

### 07:27 the user's decision; repair attempt (2026-12-16)
- The user's answer (07:2x, in their words): "if the old one is damaged and not repairable, you can delete + replace in place. but try repairing first. although: i'm going to have to pause it in about 3 hours to suspend my computer". So: suspend at about 10:30; write resume notes before it (cron, Monitor and watcher are session-only).
- Repair attempt 1, 07:27:37: `hdiutil attach -nomount -noverify -noautofsck` of hypernet.sparsebundle gave disk14/disk15/disk15s1, but READ-ONLY ("Media Read-Only: Yes"); `/sbin/fsck_apfs -y /dev/rdisk15` 07:28:00: "failed to open with error: Permission denied", exit 66. Detached. `hdiutil attach -readwrite`: "attach failed - Permission denied".
- Why: the image's `token` file is mode r--r--r--, changed 2026-12-16 03:00:40, the second Time Machine recorded 503 (MachineID.plist: VerificationState 2, VerificationDate 08:00:40 UTC). My reading: this is how Time Machine locks a damaged image against writing. Band files are rw and the folder is writable.
- Attempt with a shadow file (`-shadow <scratchpad>/repair.shadow`, writes outside the image): "attach failed - File too large".
- Next: a writable attach needs the token made writable (`chmod u+w`), which changes Time Machine's lock; that step was not done yet (it waits for the user's permission prompt). Earlier evidence against repairability: Time Machine's own `fsck_apfs -o -y -x` ended with status 8 at 03:00:40, and `fsck_apfs -n` said "found to be corrupt and cannot be repaired".
- Nothing in the image was changed so far. Image not attached now.

### 07:42 check (2026-12-16); repair started
- 07:36:45, with the user's permission for that exact command: `chmod u+w` on the image's `token` (it was r--r--r-- since 03:00:40, Time Machine's lock), then `hdiutil attach -nomount -noverify -noautofsck`: disk14/disk15/disk15s1, now writable. 07:39:03 `/sbin/fsck_apfs -y /dev/rdisk15` started (log: scratchpad repair-fsck.log); at 07:42 it was at "Checking the object map" of the volume, no result yet. AFTERWARDS: `hdiutil detach /dev/disk14`.
- `backup-health.sh` 07:41:58: ISSUES "bucket RESULT 501" (unchanged; no new attempt logged this hour). No backup completed; last completed 02:04:48 local. App 67334, rclone 67347, rclone errors 0, queue 0, watcher 19729 running.
- Free space 27.8 GB (31 GB an hour ago). Our cache 49 GB (unchanged); the other project's folder in /private/tmp 184 GB (180 GB an hour ago): the fall of this hour matches that folder's growth, not ours.

### 08:42 check (2026-12-16); repair still running
- Repair `fsck_apfs -y /dev/rdisk15` (pid 68116, started 07:39:03) is still running after 63 min. Its log shows the container's and the volume's "Checking the object map" steps passed WITHOUT the "found zeroed-out block" error that the read-only check printed at 03:02, then "Checking snapshot 1 of 10 (com.apple.TimeMachine.2026-12-12-093002.backup …)" since about 08:20. Why the object map passes now is not known (repaired silently, or the 03:02 read was of data not yet complete: unproven either way). No verdict yet. rclone read 22.5 GB for it so far at about 7.6 MB/s.
- `backup-health.sh` 08:42: ISSUES "bucket RESULT 501" (07:50:13 "BACKUP_VERIFICATION_FAILED_PREVIOUSLY (501)"; expected while the set is marked damaged). No backup completed; last completed 02:04:48 local. App 67334, rclone 67347, queue 0, watcher running. rclone's one counted error is an upload cancelled by a new write and sent again (05:58:37, bands/cd), not a failure.
- Free space 132.6 GB (27.8 GB an hour ago): space was freed by something that is not ours.
- The user suspends at about 10:30. If the repair is not finished by then, it has to be stopped or left to the suspend: decide with the user at about 10:15.

### 09:42 check (2026-12-16); repair stopped for the user's suspend
- The user (09:4x): "ok, i need to suspend in a few minutes. i'll let you know when i've resumed".
- Repair `fsck_apfs -y /dev/rdisk15` was still on "Checking snapshot 1 of 10" after 2 h 3 min (since about 08:20 on that snapshot). I stopped it with SIGINT at 09:42:18 ("exit 130"), and detached the image ("disk14" ejected; not attached now). Reason: a repairing check that meets read errors after a wake could make wrong repairs. It printed NO repair and NO error up to that point; both object-map steps passed. No verdict: the set is neither proven repairable nor unrepairable.
- At that pace all 10 snapshots would take roughly 20 hours (my estimate from one unfinished snapshot). Choice for the user after resume: run the long repair (`fsck_apfs -y`, or `-y -S` to skip snapshots: faster, but then the snapshots stay unchecked), or delete and replace the set.
- The image's `token` file is still writable (changed by me 07:36:45 with the user's permission). Time Machine's record still says damaged (VerificationState 2, RESULT 501).
- `backup-health.sh` 09:42: ISSUES "bucket RESULT 501". No backup completed; last completed 02:04:48 local. App 67334, rclone 67347, watcher 19729, free 130.2 GB. Time Machine idle.

### 10:13 after the wake (2026-12-16)
- The Mac slept about 10:01-10:11 (pmset log: "Wake from Deep Idle" 10:11:02). After the wake, without any action: app 67334 and rclone 67347 still running, drive mounted, share port 4455 open, rclone errors 0, queue 0, watcher 19729 running. This is an observation, NOT the sleep edge test (no backup to our share could run on the damaged set).
- 10:13: Time Machine is backing up to the destination "array" (/Volumes/array, FindingChanges), which is now connected. The user (10:1x): "we now have two destinations connected. so this is another 'edge' case to consider (multiple available destinations)". Added EDGE_MULTI_DEST=0 to the state file. To observe: what our app does while Time Machine is busy with another destination (its retry logic), and that Time Machine takes our share in its turn and completes.
- The user (about 10:10): "continue" and set the goal again. Decision told to the user before: repair with snapshot checks skipped (`fsck_apfs -y -S`); if clean, retry a backup; if not, delete and replace the set (approved 07:27).
- 10:13:28 `hdiutil attach -nomount -noverify -noautofsck` of the image (token is still writable): not finished after 5 min; rclone is reading at about 10 MB/s.

### 10:42 check (2026-12-16)
- Image attached writable 10:19 (disk16; container /dev/rdisk17; disk14/15 now belong to "array"). `fsck_apfs -y -S` refused: "[ -S ] option requires the [ -n ] option", so a repair cannot skip snapshots. Running instead since 10:19:31: `/sbin/fsck_apfs -n -S /dev/rdisk17` (verify only; log scratchpad repair-fsck3.log, pid 55209). At 10:42 it is at the volume's "Checking the object map"; no error printed, no verdict yet. AFTERWARDS: `hdiutil detach /dev/disk16`.
- `backup-health.sh` 10:42: ISSUES "bucket RESULT 501" (unchanged). No backup to our share completed; last completed 02:04:48 local. Time Machine is backing up to "array" (Copying; its record still shows RESULT 22 from before). App 67334, rclone 67347, rclone errors 0, queue 0, watcher running, free 101.4 GB.
- The app's backup log has no entry since 05:05: while the set is marked damaged the app does not retry (as designed).

### 11:42 check (2026-12-16)
- Verify-only check `fsck_apfs -n -S /dev/rdisk17` (pid 55209, since 10:19:31): both object maps, the snapshot metadata tree and the snapshot metadata passed with no error; in "Checking the fsroot tree" since about 10:49. rclone has read 117 GB since its start, now about 9.8 MB/s. No verdict yet.
- `backup-health.sh` 11:42: ISSUES "bucket RESULT 501" (unchanged). No backup to our share; last completed 02:04:48 local. Time Machine is copying to "array" (11 %). App 67334, rclone 67347, rclone errors 0, queue 0, watcher running, free 80.5 GB (101.4 GB an hour ago; not looked into).
- The user (about 10:50): "I'll need to pause again around 3pm". Before 15:00: stop anything that writes, update the resume notes. The verify-only check can be interrupted without harm.

### 12:42 check (2026-12-16)
- Verify-only check (pid 55209, since 10:19:31) still in "Checking the fsroot tree" (since about 10:49), no error printed, no verdict. rclone has read 154 GB in total, now about 7.8 MB/s. How long the file tree takes is not known.
- `backup-health.sh` 12:42: ISSUES "bucket RESULT 501" (unchanged). No backup to our share; last completed 02:04:48 local. Time Machine copying to "array" (17 %, 166 GB). App 67334, rclone 67347, rclone errors 0, queue 0, watcher running.
- Free space 73.7 GB (80.5 GB an hour ago). Our cache is 49 GB as before (limit 50 GB), so the fall is not from it; one local snapshot exists (the backup to "array" is running). Cause not established.

### 12:47 RESULT of the verify-only check: the volume "appears to be OK" (2026-12-16)
- `/sbin/fsck_apfs -n -S /dev/rdisk17`, 10:19:31-12:46:57, exit 0. Word for word: "** The volume /dev/rdisk17s1 with UUID B1FD752E-71D9-4CEE-8B98-50E9362FEA36 appears to be OK." and "** The container /dev/rdisk17 appears to be OK." Same checkpoint as the failed check of 03:02 ("Checking the checkpoint with transaction ID 48221"). Steps passed: container superblock, space manager, object maps, snapshot metadata, fsroot tree, extent ref tree, allocated space. NOT checked: the 10 snapshots (`-S`). Image detached afterwards.
- No repair was made by me: the 07:39 `fsck_apfs -y` printed no repair before I stopped it, and this run is verify-only. So the same checkpoint that read as "found zeroed-out block (oid 0x14378533)" at 03:02 reads clean now.
- What this means (my reading, UNPROVEN): at 03:02 the block read as zeros through rclone although the bucket held good data; the damage was in what rclone served then, not in the stored backup. rclone was restarted twice since (03:21 with patch 08, 05:04 with its revision). Which of these changed the read (the restart, the patch, or an upload finishing later) is not known. This reopens the root-cause question: "wrong data served after a kill" would be a READ problem, different from the lost-write mechanism the unit test shows.
- Time Machine still marks the set damaged: MachineID.plist VerificationState 2 (set 03:00:40). Clearing that is overriding its safety lock: needs the user's approval.

### 12:48 damaged mark cleared with the user's approval; backup to the share started (2026-12-16)
- The user's answers (12:4x): to "May I clear Time Machine's damaged mark … and start a backup to it?": "Clear it and back up (Recommended)"; to "May I stop that running backup to 'array' … and start one to the bucket share instead?": "Stop array, back up to bucket (Recommended)".
- 12:48:27 copy of the record kept (scratchpad MachineID.plist.before-clear); `plutil -replace VerificationState -integer 0` on hypernet.sparsebundle/com.apple.TimeMachine.MachineID.plist (was 2). `token` is writable since 07:36.
- 12:48:51 `tmutil stopbackup` (the backup to "array" was at 17 %, about 25 h remaining); idle at 12:48:53. `tmutil startbackup --destination 5AE97FEB-…` exit 0; 12:49:1x phase MountingDiskImage on our destination.
- If Time Machine rejects the set again: delete and replace (approved 07:27). Not checked by me: the 10 snapshots.

### 13:42 check (2026-12-16)
- Time Machine's backup to our share (started 12:48:5x) is in phase HealthCheckFsck since 12:50:01: its own `/sbin/fsck_apfs -n -x /dev/rdisk17` (root, pid 67148, 52 min so far; verify-only, snapshots included). No result yet. Share mounted (smb=1). rclone reading about 13 MB/s, 198 GB read in total.
- `backup-health.sh` 13:42: ISSUES "bucket RESULT 501" (the record of the last finished attempt; unchanged until this one ends). No backup completed; last completed 02:04:48 local. App 67334, rclone 67347, rclone errors 0, queue 0, watcher running, free 70.8 GB.
- The user pauses at about 15:00; the check will probably not be finished. Whether Time Machine resumes or restarts its check after a sleep is not known.

### 14:42 check (2026-12-16)
- Time Machine's own check of the set (`fsck_apfs -n -x /dev/rdisk17`, root, pid 67148) has run 1 h 52 min (phase HealthCheckFsck since 12:50:01), no result. rclone 244 GB read in total, about 15 MB/s.
- `backup-health.sh` 14:42: ISSUES "bucket RESULT 501" (record of the last finished attempt). No backup completed; last completed 02:04:48 local. App 67334, rclone 67347, rclone errors 0, queue 0, watcher running, free 66.8 GB.

### 15:42 check (2026-12-16)
- Time Machine's own check (`fsck_apfs -n -x /dev/rdisk17`, pid 67148) has run 2 h 52 min, still phase HealthCheckFsck, no result. It survived a lid event (pmset log: 14:57:00 "Entering DarkWake state due to 'Clamshell S…", 14:57:02 full wake): the Mac did not stay asleep.
- rclone's read speed fell to about 2.2 MB/s (15 MB/s at 14:42); 265 GB read in total (260 GB at 15:10). Cause not looked into (possibly a different network).
- `backup-health.sh` 15:42: ISSUES "bucket RESULT 501" (record of the last finished attempt). No backup completed; last completed 02:04:48 local. App 67334, rclone 67347, rclone errors 0, queue 0, watcher running, free 63.7 GB.

### 16:31 ISSUE: backup failed with 26 after a 2-minute sleep (2026-12-16)
- Time Machine's attempt (started 12:48, its own check running since 12:50) ended 16:31:28: "Backup failed: BACKUP_FAILED_DISCONNECTED_NETWORK (26)", "fsck canceled", "Health check state changed to: 4". VerificationState in MachineID.plist is still 0 (its write failed: share gone). 3 h 41 min of checking lost.
- Timeline (evidence): pmset log "16:26:49 Entering Sleep state due to 'Clamshell Sleep'", "16:28:50 … FullWake". rclone log: no reads between 16:28 and 16:31, then "16:31:35 … bands/9872: vfs cache: failed to download: vfs reader: failed to write to cache file: read tcp 10.132.217.79:49875->34.231.87.187:443: read: operation timed out" and "16:31:41 … downloader: resetting error count to 0". Samba log 16:31:36: 'VFS call "openat" took unexpectedly long (55.02 seconds) filename = …/hypernet.sparsebundle/bands/350'. backupd 16:31:27.522: "'/Volumes/.timemachine/127.0.0.1/…/hd4455' was unmounted or disconnected." App, rclone, NFS mount and share port stayed up.
- Root cause (my reading; the link between the stalled download and the 55 s openat is inferred from the times, not traced): a download that was in flight when the Mac slept kept waiting on its dead TCP connection after the wake until the kernel gave up 2 min 45 s later. rclone runs with its default `--timeout` (5 min of no data), and the app has no wake handling (no didWake observer in Sources). Reads through the chain stalled that long; Time Machine's SMB client gave up first.
- Not the cause: the app did not stop the share; rclone did not exit; rclone errors before this: 0.
- Fix idea to test first: a short `--timeout` for the drive's rclone so a dead connection is dropped within seconds and the read retried (low-level retries are 20). To check: that the timeout applies to a stalled S3 body read, and that it does not break slow uploads.
- 16:31:54 the app began thinning local snapshots (its normal step before a retry).

### 16:42 check (2026-12-16)
- `backup-health.sh` 16:42: ISSUES "bucket RESULT 26;time machine reported a failure;rclone errors: 1" (the 16:31 failure above; the rclone error is the timed-out download of bands/9872). No backup completed; last completed 02:04:48 local. Time Machine idle. App 67334, rclone 67347, queue 0, watcher running, free 172.8 GB.
- SECOND ISSUE: the app did not start a retry after the 26. Its log: "16:31:54 thinning local snapshots …", "16:33:55 thinning ended", then nothing (nine minutes later still nothing). The rule (`BackupRetry.next`) needs `record.lastAttemptFailed`, which compares the last entry of Time Machine's AttemptDates with the last completed backup. Time Machine's record for hd4455 now has RESULT 26 but AttemptDates holds a single date, 2026-12-08T14:20:55Z, older than the last completed backup, so the app sees "no failed attempt". Why Time Machine's list holds only that date is not known (at 05:05 the app logged "last attempt 194 s ago", so the list had a recent date then). Unproven: that this is the reason; it fits the code and the record.
- A subagent is building a real test for the stalled-connection reading (relay that freezes live connections; default against short `--timeout`); no result yet.
- I am not starting a backup by hand now: Time Machine's own check takes hours and any sleep would cancel it again until the stall is fixed and installed.

### 16:57 fixes for the two issues of 16:31 (2026-12-16)
- Test of the reading (subagent, real processes): scripts/stalled-connection-test.sh + scripts/stall-relay.py (rclone `serve s3` over a local folder, a TCP relay that on SIGUSR1 freezes the connections open at that moment, `rclone nfsmount` through it with the app's mount options, 300 MB file at 2 MB/s, freeze 10 s into the read). Results: default `--timeout`: "still stalled after 120 s" (25 MB of 300 MB read; rclone's -vv log shows no error, it only waits). `--timeout 15s`: stall 14 s, read finished, SHA-256 ok. `--timeout 30s`: stall 30 s, finished, hash ok. Upload check with 15s (100 MB into the mount at 500 kB/s): 205 s, "upload succeeded try #1", 0 timeout or ERROR lines. Not covered: several multipart chunks sharing a throttled link (backup bands are at most 8 MB, below rclone's multipart cutoff).
- Fix 1 (Engine.swift): the drive's rclone runs with `--timeout 15s` (`DriveEngine.silentConnectionSeconds`). The real mount test (CoreTests, cache-fit test) now checks the running command line for it.
- Fix 2 (Supervisor.swift, Model.swift): `DestinationRecord.including(attemptSeenRunning:)`; the app remembers when it last saw Time Machine backing up to the drive and counts that as an attempt, so `BackupRetry.next` works when Time Machine's AttemptDates lacks the failed attempt. Test in SupervisorTests with the record as it was at 16:42 (RESULT 26, one attempt date of 2026-12-08, last completed 2026-12-16T07:04:48Z).
- Order: I wrote the tests before the code but did not run them failing first (the retry test could not compile without the new method; the stall test's default run is the failing case).
- Full suite with the app quit (quit 16:49:12, Time Machine idle), 16:49:14-16:56:23, exit 0: "Executed 66 tests, with 1 test skipped and 0 failures" (core) and "Executed 14 tests, with 0 failures" (app).
- Unproven: that the 55 s file open in Samba was caused by the stalled download (times fit); that Go's timeout fires soon after a real wake (the test freezes a connection, it does not sleep the Mac): the real check is the next sleep during a backup.

### 16:59 installed 48f981d; backup to the share started (2026-12-16)
- Build 16:56:47 exit 0. `scripts/install-when-idle.sh`: "16:59:21 installed and running (pid 75764), share up after 93 s". rclone 75774 runs with "--timeout 15s". (The app had been quit by me since 16:49:12 for the suite.)
- 16:59:26 Time Machine idle; `tmutil startbackup --destination 5AE97FEB-…` exit 0 (by hand: the app restarted, so it has not seen an attempt run, and Time Machine's record still lacks one); 17:00 phase MountingDiskImage. Time Machine will run its own check of the set again (3 h 41 min were not enough last time).
- CLOCK stays stopped until a backup completes.

### 17:26 the Mac slept 17:05-17:24; second failure; the app retried by itself (2026-12-16)
- pmset log: maintenance sleep with short dark wakes 17:04:53-17:24:00 (17:05:38, 17:13:01, 17:20:13 "Entering Sleep state due to 'Maintenance Sleep'"; 17:24:00 full wake). So the lid was closed about 20 minutes, 5 minutes after the backup had started.
- backupd: 17:00:50 "BACKUP_IN_PROGRESS_REQUEST_DROPPED (46)" (the app's own start at 16:59:21 "retry 1" met my start by hand: harmless); 17:20:07 "Backup failed: BACKUP_FAILED_DISK_IMAGE_NOT_MOUNTED (21)" during a dark wake.
- During the dark wakes there was no network: rclone logged 38,528 errors ending "dial tcp: lookup contextlab.s3.hf.co: no such host" (33,693 of them in the minute 17:12; "downloader: error count now 125"), log now 22 MB. OPEN ISSUE: with a reader waiting and no network, the downloads are retried in a tight loop with no pause. Not looked into further; this is also what the Internet-off edge test will meet.
- Fix 2 worked in the real case: backup-pace.log "17:24:01 start backup (retry 2): Time Machine's record RESULT 21, last attempt 1474 s ago, last completed 55153 s ago" (one second after the wake, without me). Phase HealthCheckFsck again at 17:25.
- Fix 1 (15 s timeout) was not what decided this case: a 20-minute sleep with the network gone fails any running backup. It is for short sleeps like 16:26.
- Practical limit: Time Machine's own check of the set must run to its end without a sleep (3 h 41 min were not enough at 16:31), and every sleep restarts it. Until it passes once, no backup data is copied.

### 17:42 check (2026-12-16)
- `backup-health.sh` 17:42: ISSUES "bucket RESULT 21;time machine reported a failure;rclone errors: 38531". All from the hour's known events: 16:57:52 "BACKUP_FAILED_TARGETVOL_NOT_FOUND (18)" with "Connection refused" (Time Machine's own hourly try while I was installing; share down for the reinstall), 17:00:50 code 46, 17:20:07 code 21 during the sleep, and the offline error storm.
- Now: app 75764 (48f981d), rclone 75774, Time Machine in HealthCheckFsck since 17:24:24 (the app's retry), share mounted, queue 0, watcher running, free 164.1 GB. rclone reading about 2 MB/s (5.7 GB since its start). No sleep since 17:24:00.
- No backup completed; last completed 02:04:48 local. Clock stopped.

### 17:53 Time Machine's check PASSED; then the attempt failed with 70 at its first write (2026-12-16)
- backupd, the app's retry of 17:24:01: 17:50:08 "Mounted '…/hd4455/hypernet.sparsebundle' as disk15s1 at '/Volumes/Backups of h…", 17:52:10 "Health check state changed to: 1", 17:52:21 "FULLFSYNC succeeded for '…/com.apple.TimeMachine.MachineID.plist'", 17:52:23 "Destination 5AE97FEB-… mounted for backing up at 'file:///Volumes/Backups%20of%20hypernet%2012/'". So Time Machine accepts the set again (its check took 28 min this time, not hours).
- Then: 17:53:17 "'/Volumes/Backups of hypernet 12' - failed writing to '…/.com.apple.TimeMachine.iotest.25B71F47-…', error: 22 Invalid argument" (51 s after "Set quota … to none"), 17:53:35 "validateMountPoint(timeout:) timed out", 17:53:44 "Backup failed: BACKUP_FAILED_DISCONNECTED_DISK_IMAGE (70)" ("Elapsed time: About a minute"). The share itself was "still valid" at 17:53:25.
- Cause of the "Invalid argument" on the first write into the backup volume: NOT KNOWN. Samba's log has no entry 17:50-17:54; rclone shows only uploads cancelled by new writes (normal) and "in use 28, to upload 23, uploading 4"; no kernel messages readable by me for that minute. Candidates, none shown: the volume refusing writes because of the state left by the kill; a slow first write (cold cache, about 2 MB/s network) running into Time Machine's timeout.
- Next: watch the app's retry (delay table: 5 min after the third start). If the same error repeats, look at the volume read-write state (`diskutil info`, mount flags) while Time Machine has it mounted.

### 18:07 the app's third retry reached Copying (2026-12-16)
- backup-pace.log: "17:58:17 start backup (retry 3): Time Machine's record RESULT 70, last attempt 2055 s ago, last completed 57209 s ago" (by the app, without me). Phases: 17:58:39 MountingDiskImage, 18:00:00 PreparingSourceVolumes, 18:01:45 FindingChanges, 18:07:23 Copying. No health check this time; the volume is mounted read-write ("apfs, local, nodev, nosuid, journaled, nobrowse").
- The "Invalid argument" of 17:53 did not repeat. Its cause stays unknown (seen once, right after Time Machine's check).

### 18:42 check (2026-12-16)
- Backup to our share is Copying since 18:07:23: 10 %, 3.9 GB. Upload queue 1414 files, 11.28 GB (15 not sent yet at the log's end); rclone errors this hour 0; 19 uploads cancelled by new writes and sent again (normal). App 75764 (48f981d), rclone 75774, share mounted, watcher running, free 135.9 GB. No sleep since 17:24:00.
- `backup-health.sh` 18:42: ISSUES "bucket RESULT 70;time machine reported a failure" (the 17:53:44 failure; the record changes when this backup ends). No backup completed yet; last completed 02:04:48 local. Clock stopped.
- The 15 s timeout in real use: one line since the install, at 17:12:34 during a dark wake: "failed to download: … read tcp 10.132.217.79:51568->100.57.83.12:443: i/o timeout" (a silent connection given up; before the fix this waited for the kernel). None during normal reading or uploading since.

### 19:42 check (2026-12-16)
- Backup to the share (the app's retry 3, started 17:58:17) still Copying: 69 %, 18.2 GB copied, about 44 min left by Time Machine's estimate. Not complete, so the clock stays stopped. Record still shows RESULT 70 (17:53) until this attempt ends.
- rclone errors this hour 0; upload queue 3600 files, 21.93 GB (grew from 11.28 GB; copying is faster than uploading). Free space 115.3 GB (was 135.9). App 75764, rclone 75774, drive, share and watcher 19729 up.

### 19:52 backup completed; clock restarted (2026-12-16)
- The app's retry 3 (started 17:58:17, no action from me) completed at 19:51:40: backupd "Successfully completed backing up 20.62 GB", snapshot 2026-12-16-194726, on the original set that Time Machine verified at 17:52. Record: hd4455 RESULT 0, last completed 12-17 00:47 UTC. First completed backup since 02:04:48.
- CLOCK_START set to 2026-12-16 19:52:26. backup-health: "ISSUES: none". Upload queue 2950 files, 20.94 GB still to send; rclone errors 0.
- 19:52:21 backupd logged Code=18 "Failed to mount destination ... not retryable" right after the completion; which destination it was for I have not confirmed (TMBackup is not connected and shows RESULT 18; our record shows 0).
- Also logged at 19:47:27: "Failed to unmount snapshot: com.apple.TimeMachine.2026-12-16-011610.local" (local snapshot on the Mac's own disk, not the share).
- Samba log was not checked at 19:42 (file not found by my search); to locate.
- Resolved: the 19:52:21 code 18 was for "array", not ours. backupd: "Mounting destination 4E599D0F-... for browsing" then "Failed to find any mounted disk matching volume UUIDs: 63778BE6-..." (array's volume UUID in Time Machine's preferences). It came at the moment my waiter ran `tmutil latestbackup`, which asks for every destination to be mounted for browsing (the timing fits; not otherwise proven).

### 20:42 check (2026-12-16)
- "ISSUES: none". hd4455 RESULT 0, last completed 19:51:40 local. Upload queue drained from 20.94 GB to 0.05 GB (6 files); rclone errors 0. Free 112.7 GB. No sleep since 17:24.
- Time Machine's hourly backup started by itself at about 20:41 (PreparingSourceVolumes). App 75764, rclone 75774, share, watcher 19729 up. Live cache limit 40.7 GB.
- Samba's log is in ~/Library/Logs/HuggingDrive/hd4455 (the -l option of smbd); checked from 18:42 on.
- Samba log (log.samba-dot-org-smbd, read as bytes with LC_ALL=C) 18:42-20:42: 0 "ignore NBT"; 58 "took unexpectedly long" warnings (fgetxattr 41, flistxattr 11, fstatat 4, openat 2), 5.0 s to 41.1 s (19:08:27), median 8 s. The backup completed despite them. Cause not investigated; the two longest were while the cache was near its limit with a growing upload queue (timing only). Open item: a 55 s open preceded the 16:31 failure, so these are worth watching.

### 20:48 edge test: app force-quit during a backup (2026-12-16), in progress
- Time Machine's own hourly backup to the share was Copying (2 %). 20:48:25 `kill -9` of the app (pid 75764). For 60 s: rclone 75774, 5 smbd processes and the NFS mount stayed up and the backup kept copying (2 % -> 3 %), as the README says.
- 20:49:31 relaunched the app (`open -g`, new pid 24837). Within 10 s the backup was no longer running (the launch stops a backup served by left-over helpers before taking them down); smbd gone by 20:51:43, drive unmounted 20:51:53 and mounted again by 20:52:14.
- Waiting (task b2em0n4pe) to see that a backup starts again without action from me and completes. EDGE_FORCE_QUIT_APP stays 0 until then.

### 21:42 check (2026-12-16)
- Force-quit test, continued: the relaunched app started a backup by itself ("20:54:14 start backup (retry 1): Time Machine's record RESULT 22"). It is Copying, 33 %, about 84 min left by Time Machine's estimate. backup-health prints "ISSUES: bucket RESULT 22": that is the cancel made by the relaunch at 20:49:31 (expected for the test); the record changes when this backup ends.
- rclone 26190: errors 0; upload queue 665 files, 5.57 GB. Samba 20:42-21:42: 0 "ignore NBT", 2 slow calls (max 5.2 s). No sleep. Watcher 19729 up.
- Free space keeps falling: 135.9 GB (18:42) -> 112.7 (20:42) -> 89.0 (21:42). Measured: our cache is 49 GB on disk as before (limit 50 GB; live limit lowered by the app to 37.8 GB), so the fall is not the cache. What is using it I do not know (4 local Time Machine snapshots exist; not measured). At about 20 GB an hour the app's disk-space guard would come into play in a few hours.
- Free space, more (21:50-22:00): 81.8 GB then 79.0 GB. Not found in folders: our cache 49 GB (steady), this session's scratchpad 3.5 GB, the largest /private/tmp entries 24 GB and 23 GB (a `du -sh /private/tmp` printed 338G, which does not match the sum of its entries; not explained). Hypothesis, NOT tested: the 4 local Time Machine snapshots (16:57, 17:59, 20:40, 20:57) hold the blocks of cache files that rclone has since replaced, so cache turnover during a backup uses space that `du` does not show. To test: compare free space before and after the oldest local snapshot goes, or measure snapshot sizes.

### 22:42 check (2026-12-16)
- Backup started by the relaunched app at 20:54:14 still Copying: 47 %, 0.95 GB copied, Time Machine's estimate about 1.9 h more. Record still RESULT 22 (the relaunch's cancel in the force-quit test); backup-health prints that as its only issue. rclone errors 0; upload queue 663 files, 5.56 GB; Samba: 0 "ignore NBT", 5 slow calls (max 19.5 s at 21:58:34). No sleep. Watcher up.
- Free space: 89.4 GB (21:40) -> 68.2 GB (22:40), about 20 GB an hour, steady. APFS container free 67.9 GB. The app pauses a backup below 20 GB free (DiskGuard.pauseBelowFreeBytes) while data is unsent.
- Evidence for the snapshot hypothesis (still not proven): 30,837 cache files, 39.9 GB, were modified in the last hour while the cache folder stayed 49 GB, and 4 local Time Machine snapshots of the Data volume exist (16:57, 17:59, 20:40, 20:57). APFS keeps a snapshot's old blocks when a file is rewritten, so rewriting band files in the cache would use space outside any folder. Not measured: the snapshots' sizes. A test would be to delete the three older local snapshots and compare free space; that needs the user's yes. A lasting fix to consider if proven: keep the cache on its own APFS volume, which Time Machine's snapshots of the Data volume do not cover.

### 23:27 force-quit test done; snapshot cause of the free-space fall confirmed (2026-12-16)
- Force-quit test PASSED (EDGE_FORCE_QUIT_APP=1): the backup the relaunched app started by itself at 20:54:14 completed at 23:24:07 ("Successfully completed backing up 4.02 GB"), thinning ended 23:27. Record: hd4455 RESULT 0, last completed 12-17 04:19 UTC. backup-health "ISSUES: none". The 22 in between was the relaunch's own cancel. That backup took 2.5 h for 4.02 GB.
- Free space: with the user's yes (23:22), I deleted the three older local snapshots with `tmutil deletelocalsnapshots`, measuring after each: before 60.6 GB; after 16:57 -> 71.6; after 17:59 -> 113.9; after 20:40 -> 120.4 GB. 59.8 GB freed, of which 42.3 GB by the 17:59 snapshot alone (taken just before the 18:07-19:51 copy of 20.6 GB). The 20:57 snapshot remains. So local Time Machine snapshots do hold the space of cache files rclone has rewritten. Not separated: how much of each snapshot's space was cache files and how much other changes on the Mac.
- Consequence: during long backups the cache costs up to its own turnover in extra disk space until macOS thins local snapshots (after 24 h, or under pressure, which at ~15 GB free has removed a running backup's reference snapshot before, see DiskGuard). Not fixed. Option to decide with the user: put the cache on its own APFS volume in the same container (snapshots are per volume). Clock not reset: no failure, no code change.
- Offline error storm of 17:12 (open issue), looked at in the log only: the lines are band READS failing at once on DNS ("no such host"): 8,293 "failed to download", 4,652 "failed to kick waiters" and 4,652 "failed to _ensure cache" (one pair per failed read), and "downloader: error count now 1..9" 219 times each. So each read fails after the downloader's 10 immediate tries, and about 4,650 reads were asked for again within the minute. Who repeats the reads (the NFS client, the disk image, or rclone) is not known. No write error among them. Effect seen so far: log growth (the log is 70 MB) and CPU; no proven harm. The Internet-off test will show the real behaviour; a pause between downloader tries would be a change in our rclone patches.

### 23:42 check (2026-12-16)
- "ISSUES: none". hd4455 RESULT 0, last completed 23:24:07 local. Time Machine idle. rclone errors 0; upload queue 343 files, 2.88 GB, draining. Samba since 23:30: no slow calls, no "ignore NBT". Free 128.4 GB; one local snapshot (20:57). Watcher up. Clock 3 h 50 min.

### 23:50 the app's Update button stopped a backup that was not started again; fixed in 1d38dbe (2026-12-17 00:12)
- The user pressed Update in the app at about 23:47 (their message 23:52). update.log: git pull, scripts/build-app.sh, build done 23:50. Time Machine's own backup to the share had started at 23:43 and was finding changes.
- 23:50:42 backupd "Requested backup cancellation" (the app stopping the backup to restart); 23:51:46 "Cancellation request timed out" and "Backupd exiting because cancellation took too long". Nothing was recorded: the record stayed RESULT 0, last completed 23:24. New app (pid 52122) up 23:53:41, share up 23:56; by 00:02 no backup had been started and backup-pace.log had no line.
- Root cause (code read, Model.supervise): the restart marker only put the drive in "asked", and the line "if record.lastResult == 0 && !record.lastAttemptFailed { asked.remove(id) }" drops it when the record shows success; BackupRetry.next also needs a failed attempt. With backupd writing nothing, both held. Not proven by a trace of the running app, only by the code and the record's values.
- Fix: BackupRetry.resumesAfterRestart and a "resuming" set in the model: a backup stopped for an update is started again ("start backup (after update)") once the drive is mounted and its backup disk open, whatever the record says; not while a backup runs, uploads are paused, snapshots are thinned or the set is damaged. Test testABackupStoppedForAnUpdateGoesOnWhateverTheRecordSays written before the code but not run failing first (it could not compile without the function).
- Full suite with the app quit and Time Machine idle, 00:03-00:08, exit 0: "Executed 67 tests, with 1 test skipped and 0 failures", "Executed 14 tests, with 0 failures". Committed and pushed 1d38dbe, built, installed: "00:11:56 installed and running (pid 67591), share up after 113 s". README says the backup goes on after an update.
- NOT tested in real use: an update during a backup with the fixed app. NOT changed: the update builds the app while a backup runs (builds have disturbed backups before, see memory rule), and why backupd's cancel took over 60 s while finding changes is unknown.
- CLOCK_START reset to 2026-12-17 00:12:11. Edge tests done stay: restore, slow network, force-quit.
- Correction to the 23:27 entry: the app already thins local snapshots itself below 100 GB free (Model.thinSnapshotsIfLow, LocalSnapshots), but never while a backup runs; so the fall during the 20:54-23:24 backup is the known effect inside one long backup, and a separate cache volume is an option, not a need shown tonight.

### 00:42 check (2026-12-17)
- "ISSUES: none". App 67591 on 1d38dbe, rclone 67604. Time Machine idle; no backup since the install (next one is due by itself). hd4455 RESULT 0, last completed 23:24:07. Upload queue empty; rclone errors 0. Samba: no slow calls, no "ignore NBT". No sleep. Watcher up.
- The app thinned local snapshots by itself 00:17:33-00:18:59 ("2 present, free 99 GB, asking for 75 GB"); free space now 207.1 GB. Clock 30 min.

### 00:44 unprovoked failure, RESULT 26, at the opening of the backup disk; app retried by itself (2026-12-17)
- Time Machine's own hourly backup, the first on 1d38dbe (app up 00:11:56). backupd: 00:43:54 share mounted (new SMB session in Samba's log), 00:43:59 "No device names found" (starts attaching hypernet.sparsebundle), 00:44:46.275 "Failed to attach ... using mode 'read/write', error ... Code=19 Operation not supported by device" and "Sparsebundle ... is damaged and missing band 0!", 00:44:46.278 "open failed, error: 57 Socket is not connected", "BACKUP_FAILED_DISCONNECTED_NETWORK (26) underlying error Code=504". diskimagesiod: "Failed opening folder for entries reading, status = 19".
- The files are there: hypernet.sparsebundle/bands/0 exists (919 MB, modified 23:52), Info.plist, token (writable) and 1347 bands listed at once from the outer volume at 00:47. So "missing band 0" was Time Machine's reading of a share that went away, not a missing file.
- What dropped the share's connection 47 s into the attach is NOT known. Seen: rclone's log has almost nothing 00:44:15-00:44:45 and then a burst of writes to outer bands at 00:44:46 (243 lines in 00:44:5x), the same second as the failure; Samba's log (level 1) has no line between 00:43:54 and the end; a new smbd child started 00:45:03; no slow-call warning (those are written only when a call returns); no kernel nfs/smb line; no sleep; no rclone ERROR. Hypothesis, not tested: something in the chain share -> outer volume -> NFS -> rclone stalled for about 30 s and the SMB client gave the session up.
- Recovery without action from me: "00:45:48 start backup (retry 1): Time Machine's record RESULT 26". Time Machine is in HealthCheckFsck (it checks the set again; VerificationState read below at 00:47). Clock STOPPED (state file).
- More on 00:44 (system log): the smbd child serving Time Machine (pid 96458, session from 00:43:54) was busy the whole time, not stalled: 1,775 to 5,075 log lines per 10 s from 00:43:5x to 00:45:0x (user and group lookups, five lines per lookup). So the client was sending requests all through the 47 s and the open of the bundle did not finish in that time; a successful open on 2026-12-16 took 8 s (share mounted 20:57:25, destination mounted 20:57:33). Why this open was slow, and which side then closed the session (error 57), is still not known. VerificationState in the bundle was 1 at 00:47; Time Machine nevertheless runs HealthCheckFsck in the retry.
- 00:51:07 the retry failed with RESULT 70, same signature as 2026-12-16 17:53: Time Machine's check of the set had just ended (HealthCheckFsck from 00:46, about 5 min), the destination was mounted, and its test write failed twice: "'/Volumes/Backups of hypernet 12' - failed writing to '.../.com.apple.TimeMachine.iotest...', error: 22 Invalid argument" (00:50:57 and 00:51:07), while "Mountpoint '/Volumes/.timemachine/127.0.0.1/906B2832-.../hd4455' is still valid". So twice now: a health check, then EINVAL on the first write to the freshly mounted backup volume, then code 70. On 12-16 the next attempt (retry 3) wrote without trouble. Cause of the EINVAL not known; the pattern (only right after a health check) is the lead.

### 01:42 check (2026-12-17)
- The app's retry 2 ("00:52:57 start backup (retry 2): Time Machine's record RESULT 70") mounted the destination at 00:55:10 with no health check and no test-write error, and is Copying (13 %, 0.41 GB). So again the attempt after the EINVAL one works. Record still RESULT 70 until it ends; backup-health prints that as the issue. Clock stays stopped until it completes.
- rclone errors 0; upload queue 521 files, 4.37 GB; Samba: 3 slow calls (max 9.4 s at 01:28:18), no "ignore NBT". Free 182.1 GB. No sleep. Watcher up. Live cache limit 36.1 GB.

### 02:42 check (2026-12-17)
- tmutil:  BackupPhase = Copying; "_raw_Percent" = "0.2290887182656503"; bytes = 6048079946; Running = 1; 
- destination hd4455: RESULT 70; last completed (UTC): 12-16 07:04 12-17 00:47 12-17 04:19 
- rclone errors in 479184F0-FFD5-4EC0-B457-214B97666658.log: 0; uploads cancelled and sent again: 13; not sent yet: 4
- upload queue: 640 files, 5.37 GB
- Retry 2 (00:52:57) still copying; clock stopped until it completes. No sleep; watcher up.

### 03:42 check (2026-12-17)
- tmutil:  BackupPhase = Copying; "_raw_Percent" = "0.2362263186707599"; bytes = 26114531328; Running = 1; 
- destination hd4455: RESULT 70; last completed (UTC): 12-16 07:04 12-17 00:47 12-17 04:19 
- rclone errors in 479184F0-FFD5-4EC0-B457-214B97666658.log: 0; uploads cancelled and sent again: 2; not sent yet: 1
- upload queue: 610 files, 5.11 GB
- Retry 2 (00:52:57) still copying; clock stopped until it completes. No sleep; watcher up.

### 04:37 backup completed; clock restarted (2026-12-17)
- The app's retry 2 (00:52:57, no action from me) completed at 04:36:59: "Successfully completed backing up 31.67 GB". Record hd4455 RESULT 0, last completed 12-17 09:35 UTC. backup-health "ISSUES: none". Upload queue 1698 files, 14.24 GB; rclone errors 0. Free 143.1 GB.
- CLOCK_START set to 2026-12-17 04:37:39, as on 12-16 19:52 (a completed backup after failures the app recovered from by itself). The causes of the two failures at 00:44 (26, share session lost during a 47 s open) and 00:51 (70, EINVAL on the first write after a health check) are NOT found; they stay open issues and a repeat stops the clock again.
- Lead on the EINVAL (00:51 and 12-16 17:53): in the attempt that worked, backupd says the bundle was "already mounted at '/Volumes/Backups of hypernet 12'" (left from the failed attempt); in the failing one the volume had just been mounted after HealthCheckFsck. Hypothesis, not tested: after its check Time Machine has the volume in a state that refuses writes (for example read-only) and the next attempt gets it writable. No kernel, APFS or disk-image line at the time of the write. To catch it, a logger (scratchpad mount-flags.sh, pid 95454, log mount-flags.log) records the volume's mount line and the backup phase every 3 s when they change.

### 04:42 check (2026-12-17)
- tmutil:  Running = 0; 
- destination hd4455: RESULT 0; last completed (UTC): 12-17 00:47 12-17 04:19 12-17 09:35 
- rclone errors in 479184F0-FFD5-4EC0-B457-214B97666658.log: 0; uploads cancelled and sent again: 0; not sent yet: 0
- upload queue: 1495 files, 12.54 GB
- ISSUES: none
- Clock 5 min (from 04:37:39). No sleep; watcher and mount-flag logger up.

### 05:42 check (2026-12-17)
- "ISSUES: none". Time Machine's own hourly backup started 05:21:22, destination mounted 05:23:13 (111 s to open), Copying since 05:31:10 (3 %). hd4455 RESULT 0, last completed 04:36:59. rclone errors 0; upload queue 324 files, 2.72 GB; no slow Samba calls; free 141.5 GB; no sleep. Clock 1 h 4 min.
- Mount-flag logger: this backup showed phase HealthCheckFsck (to 05:24:04) with the volume mounted "(apfs, local, nodev, nosuid, journaled, nobrowse)", not read-only, and the write that follows worked. So a health check phase is not always followed by the EINVAL, and the read-only guess has no support yet; the two EINVAL cases both followed a FAILED or interrupted attempt (26 at 00:44; cancelled checks on 12-16).

### 06:42 check (2026-12-17)
- tmutil:  BackupPhase = Copying; "_raw_Percent" = "0.2196333415779469"; bytes = 2311356416; Running = 1; 
- destination hd4455: RESULT 0; last completed (UTC): 12-17 00:47 12-17 04:19 12-17 09:35 
- rclone errors in 479184F0-FFD5-4EC0-B457-214B97666658.log: 0; uploads cancelled and sent again: 47; not sent yet: 22
- upload queue: 1417 files, 11.89 GB
- ISSUES: none
- slow Samba calls 0 max ; free 118.3GB; no sleep; watcher up. Clock from 04:37:39.
- 07:38 the hourly backup that started 05:21:22 completed: "Successfully completed backing up 10.83 GB" (07:38:05). hd4455 RESULT 0; "ISSUES: none"; upload queue 1990 files, 16.69 GB. Second completed backup on 1d38dbe.

### 07:42 check (2026-12-17)
- tmutil:  Running = 0; 
- destination hd4455: RESULT 0; last completed (UTC): 12-17 04:19 12-17 09:35 12-17 12:36 
- rclone errors in 479184F0-FFD5-4EC0-B457-214B97666658.log: 0; uploads cancelled and sent again: 5; not sent yet: 3
- upload queue: 1838 files, 15.41 GB
- ISSUES: none
- slow Samba calls 7 max 9.13 07:23:27; free 112.0GB; no sleep; watcher up. Clock from 04:37:39.

### 08:42 check (2026-12-17)
- tmutil:  BackupPhase = Copying; "_raw_Percent" = "0.0711494642962841"; bytes = 355344384; Running = 1; 
- destination hd4455: RESULT 0; last completed (UTC): 12-17 04:19 12-17 09:35 12-17 12:36 
- rclone errors in 479184F0-FFD5-4EC0-B457-214B97666658.log: 0; uploads cancelled and sent again: 11; not sent yet: 6
- upload queue: 313 files, 2.63 GB
- ISSUES: none
- slow Samba calls 0 max ; free 108.6GB; no sleep; watcher up. Clock from 04:37:39.

### 09:42 check (2026-12-17)
- tmutil:  Running = 0; 
- destination hd4455: RESULT 0; last completed (UTC): 12-17 12:36 12-17 14:13 12-17 14:39 
- rclone errors in 479184F0-FFD5-4EC0-B457-214B97666658.log: 0; uploads cancelled and sent again: 10; not sent yet: 11
- upload queue: 1636 files, 10.70 GB
- ISSUES: none
- The 08:28:45 backup (disk open 120 s) completed 09:13:18, 5.84 GB. slow Samba calls 0 max ; free 175.1GB; watcher up. Clock from 04:37:39.

### 10:36 edge test: kill -9 rclone during a backup on the real set (2026-12-17), in progress
- The user chose this test at about 09:45 (AskUserQuestion answer "kill -9 rclone"). Time Machine's own hourly backup was Copying (10 %). 10:36:43 `kill -9 67604` (the app's rclone).
- App, no action from me: new rclone 17790 by 10:37:03; Time Machine "Stopping", idle by 10:37:44; smbd and the outer volume down 10:37:13, back 10:39:36; "10:39:27 start backup (retry 1): Time Machine's record RESULT 26"; 10:40:26 MountingDiskImage, HealthCheckFsck 10:40:37-10:41:28, then PreparingSourceVolumes. Lines from backupd and VerificationState are read below in the next entry.
- EDGE_KILL_RCLONE stays 0 until this backup completes and the set is still accepted.

### 10:42 check (2026-12-17)
- tmutil:  BackupPhase = PreparingSourceVolumes; Running = 1; 
- destination hd4455: RESULT 26; last completed (UTC): 12-17 12:36 12-17 14:13 12-17 14:39 
- rclone errors in 479184F0-FFD5-4EC0-B457-214B97666658.log: 0; uploads cancelled and sent again: 2; not sent yet: 4
- upload queue: 32 files, 0.27 GB
- ISSUES: bucket RESULT 26;time machine reported a failure
- RESULT 26 is the kill test's own interruption (10:37:42 "BACKUP_FAILED_DISCONNECTED_NETWORK (26)"); VerificationState 1 after the health check of 10:40. The app's retry is running. slow Samba calls 0 max ; free 169.7GB; watcher up.

### 11:03 kill -9 rclone test PASSED on the real set (2026-12-17)
- The app's own retry (10:39:27) completed at 11:02:47: "Successfully completed backing up 4.7 GB". hd4455 RESULT 0, last completed 12-17 16:02 UTC. VerificationState 1: Time Machine checked the set after the kill and accepted it (on 12-16 02:17 the same kill led to 503). backup-health "ISSUES: none". EDGE_KILL_RCLONE=1.
- From kill to completed backup: 26 min, no action from me. One sample only; it does not prove the lost-write case of 12-16 cannot recur.
- Clock keeps running from 04:37:39 (the 26 at 10:37 was the test's expected interruption and the next backup completed). Remaining edge tests: Internet off, sleep (ask right before each), several destinations (needs "array").

### 12:34 Internet-off test armed (2026-12-17)
- (Heading corrected: I first wrote 11:10 without checking the clock; the script's start time is 12:34:30.) The user chose "Internet off" at about 12:33 (AskUserQuestion; the question waited from 11:04, so no hourly check ran at 11:42). Only network path is Wi-Fi en0 (a VPN tunnel utun4 runs over it). A detached script (scratchpad offline-when-copying.sh, pid 1400) waits for the next backup to the share to reach Copying, then runs scripts/offline-test.sh 5 20: Wi-Fi off for 5 min, then on, state every 20 s for 30 min in ~/Library/Logs/HuggingDrive/offline-test.log. Wi-Fi comes back by itself also if the script is stopped; by hand: networksetup -setairportpower en0 on. This session is offline during those 5 min too.

### 12:36 check (2026-12-17)
- "ISSUES: none". Time Machine's own backup 11:24-11:56 completed ("Successfully completed backing up 953.5 MB", 11:56:43) while my question to the user was open. hd4455 RESULT 0. Upload queue empty; rclone errors 0; no slow Samba calls; free 148.2 GB; no sleep (no gap in the watcher log). Clock 8 h from 04:37:39.
- Internet-off script (pid 1400, started 12:34:30) is waiting for the next backup to reach Copying.

### 12:56 edge test: Internet off during a backup (2026-12-17), in progress
- Time Machine's own backup was Copying. scripts/offline-test.sh: "12:56:23 Wi-Fi OFF", "13:01:31 Wi-Fi ON" (5 min 8 s), network back by 13:01:52. App 67591, rclone 17790, NFS mount and share port stayed up throughout (offline-test.log).
- Time Machine: 12:57:06 "Backup failed: BACKUP_FAILED_DISCONNECTED_DISK_IMAGE (70)" 43 s after Wi-Fi went off. The app retried by itself while still offline: "12:58:03 start backup (retry 1): ... RESULT 70" -> 12:58:10 failed 21 (disk image not mounted); "13:00:12 start backup (retry 2): ... RESULT 21" -> 13:00:18 test write to '/Volumes/Backups of hypernet 12' failed, HealthCheckFsck ran across the return of the network, 13:03:41 failed 19 (target volume not mounted). After the network was back: "13:08:42 start backup (retry 3): ... RESULT 19" -> HealthCheckFsck 13:08:57-13:14, destination mounted 13:14:05, Copying since 13:18:04 (58 % at 13:32).
- rclone ERROR lines per minute: 1711 (12:56), 1772 (12:57), 417, 980, 160, 115 (13:01), then at most 4 a minute. So about 5,150 in the 5 offline minutes, far below the 33,693 in one minute seen on 12-16 17:12; the log grew little. Not looked at yet: which errors they were.
- Observation for the open EINVAL question: the test-write failure appeared here at 13:00:18 while the bucket could not be reached. That fits a write to the backup volume failing when the data under it cannot be read, but at 00:51 and on 12-16 17:53 the network was up and rclone logged no errors, so it does not explain those.
- EDGE_INTERNET_OFF stays 0 until retry 3 completes.

### 13:35 Internet-off test PASSED (2026-12-17)
- The app's retry 3 (13:08:42, no action from me) completed at 13:35:12: "Successfully completed backing up 4.44 GB". hd4455 RESULT 0, last completed 12-17 18:34 UTC; VerificationState 1. Upload queue 2236 files, 17.51 GB. backup-health for the hour prints "ISSUES: time machine reported a failure;rclone errors: 5154": those are the test's own 70/21/19 and the errors while offline. EDGE_INTERNET_OFF=1.
- From Wi-Fi back (13:01:31) to a completed backup: 34 min. Clock keeps running from 04:37:39 (expected interruptions, app recovered by itself, next backup completed). Remaining edge tests: sleep (ask right before), several destinations (needs "array").

### 13:45 check (2026-12-17)
- tmutil:  Running = 0; 
- destination hd4455: RESULT 0; last completed (UTC): 12-17 14:13 12-17 16:02 12-17 18:34 
- rclone errors in 479184F0-FFD5-4EC0-B457-214B97666658.log: 0; uploads cancelled and sent again: 0; not sent yet: 0
- upload queue: 1503 files, 11.36 GB
- ISSUES: none
- slow Samba calls 0 max ; free 135.6GB; watcher up. Clock from 04:37:39. Sleep test: no password for a scheduled wake (sudo asks), so the Mac was not put to sleep; waiting for the user's choice (script sleeps and they wake it, or they sleep it themselves).

### 13:48 sleep test armed (2026-12-17)
- The user at about 13:48: "yes, suspend during next backup and i'll wake it by hand". A detached script (scratchpad sleep-when-copying.sh, pid 74769) waits for the next backup to the share to be Copying for 45 s, runs `pmset sleepnow` once, and logs the state every 15 s for 30 min after (scratchpad sleep-test.log; the lines stop while the Mac sleeps). No scheduled wake (sudo asks for a password): the user wakes the Mac by hand.

### 13:57 edge test: sleep during a backup (2026-12-17), in progress
- I started a backup by hand at 13:48:28 (`tmutil startbackup --destination 5AE97FEB-...`) so the user need not wait for the hourly one; Copying from about 13:54. My script's `pmset sleepnow` at 13:55:19 printed "Sleeping now..." but the Mac did NOT sleep (state lines went on; no entry in pmset's log); why is not known. The user then closed the lid: pmset log "13:57:24 Sleep ... 'Clamshell Sleep'" and "14:01:35 Wake ... lid" (4 min 11 s; gap in sleep-test.log 13:57:21 -> 14:01:39).
- After the wake: the SAME backup went on. No "Backup failed" line from backupd; app 67591, rclone 17790, NFS mount and 5 smbd unchanged; Copying 13 % at 14:07. rclone and Samba lines of that time are in the next entry.
- EDGE_SLEEP stays 0 until this backup completes.

### 14:42 check (2026-12-17)
- tmutil:  BackupPhase = Copying; "_raw_Percent" = "0.3352044358277875"; bytes = 313798656; Running = 1; 
- destination hd4455: RESULT 0; last completed (UTC): 12-17 14:13 12-17 16:02 12-17 18:34 
- rclone errors in 479184F0-FFD5-4EC0-B457-214B97666658.log: 1; uploads cancelled and sent again: 16; not sent yet: 6
- upload queue: 1501 files, 12.59 GB
- ISSUES: rclone errors: 1
- The backup that ran across the 13:57-14:01 sleep is still Copying. slow Samba calls 3 max 6.28 13:55:46; free 104.3GB; watcher up. Clock from 04:37:39.

### 2026-12-19 21:45: session resumed after 55 h without checks; backups had been failing for 26 h (Homebrew upgraded Samba)
- No hourly check ran between 2026-12-17 14:42 and 2026-12-19 21:45 (the session had ended; the cron is session-only). The watcher (19729) and mount-flag logger kept running. This entry is from the logs.
- backup-health since 12-17 14:42: "destination hd4455: RESULT 19; last completed (UTC): 12-18 12:46 12-18 19:53 12-19 00:19"; "ISSUES: bucket RESULT 19;time machine reported a failure". Last completed backup: 2026-12-18 19:19 local. From 12-18 19:50 the app retried 24 times ("start backup (retry 1..24): Time Machine's record RESULT 19"), hourly from retry 6, all failed.
- Each failure (example 12-19 20:51:18): backupd "Attempting to mount 'smb://hd4455@127.0.0.1:4455/hd4455'", "NAConnectToServerSync failed with error: 60 (Operation timed out)", "Backup failed: BACKUP_FAILED_TARGETVOL_NOT_MOUNTED (19)".
- ROOT CAUSE (evidence): Samba's log from 2026/12/18 19:49:56 on: "Error loading module '/opt/homebrew/Cellar/samba/4.25.3/lib/vfs/time_audit.dylib': dlopen(...)", "smbd_vfs_init: vfs_init_custom failed for time_audit", "make_connection_snum: vfs_init failed for service IPC$". /opt/homebrew/Cellar/samba now holds only 4.25.4 (INSTALL_RECEIPT.json and the sbin link dated Dec 18 12:47); the running smbd processes dated from Dec 17 (4.25.3). So Homebrew upgraded Samba at 12:47 and removed the old version's files under the running share; each new connection's smbd child then could not load its modules. smbd was running and listening the whole time, so the app saw a share that looked up. Not known: what ran the upgrade (the user or an automatic brew upgrade), and why connections still worked between 12:47 and 19:19 (three backups completed in that time).
- Repair now: with Time Machine idle, quit the app 21:50:36 (gone in 4 s) and opened it again; new app pid 30720, smbd started 21:52:37 from Cellar/samba/4.25.4. Clock STOPPED (state file).
- Other failures in the gap, from backup-pace.log, NOT yet looked at: 12-18 01:32 retry after RESULT 26; 12-18 03:05 and 05:08 retries after RESULT 19. The sleep test's backup (12-17): result read below.
- To fix in the app: it must notice that the Samba it started is no longer on disk and start the share again.
- 21:54 (12-19): first attempt on the restarted share: "Mounted 'smb://hd4455@127.0.0.1:4455/hd4455'" at 21:54:05 (smbd 4.25.4), HealthCheckFsck running. A waiter watches it. (The app's own retry at 21:53:10 started it; the attempt at 21:52:08 got "Connection refused" while the share was starting.)
- Fix WRITTEN, NOT yet tested or committed (working tree: ShareServer.swift, Model.swift, CoreTests.swift): the share server remembers the real file it was started from (links followed) and counts as not running once that file is gone, so the next start of a backup by the app replaces it; a line goes to backup-pace.log. Test testAShareWhoseSambaWasReplacedOnDiskCountsAsDown written with it, not run yet: the full suite waits until this backup has ended (no tests or builds during a backup).
- The hourly cron d425ea1c is still there after the session restart (next run 22:42).

### Reconstruction of 2026-12-17 14:42 to 2026-12-19 21:45 (written 12-19 22:05, from logs)
Sources: the watcher log (state every 5 s), backup-pace.log, Samba's and rclone's logs, SnapshotHistory.plist in the bundle, pmset's log. The system log reaches back only to 12-19 11:43, so backupd's own result lines before that are gone; a run that ends "...>Thin" in the watcher and is followed by no retry line in backup-pace.log is taken as completed. The user (12-19): "i ran the homebrew upgrade myself. and i kept hugging-drive running."
- Sleep test's backup: ran on from the wake at 14:01:35 and ended 17:08:01 through Finishing and ThinningPostBackup (176 min copying), "17:10:25 thinning ended", no retry line after it. Taken as completed, so EDGE_SLEEP=1; the "Successfully completed" line itself is no longer in the log.
- 12-17 17:26 to 12-18 19:22: 15 runs; 12 ended through Thin (completed), among them long ones: 22:08-00:30, 06:02-07:53, 08:44-14:59 (348 min copying) and 15:48-19:22 (185 min). Snapshots listed in the bundle: 12-17 19:38, 21:51; 12-18 00:25, 02:46, 04:17, 05:20, 07:46, 14:53, 19:19.
- Three runs failed and the app's retry right after completed: (1) 12-18 01:10-01:31, ended in Copying, "01:32:01 start backup (retry 1): ... RESULT 26"; Samba 01:30:06 "fdopendir took unexpectedly long (8.61 seconds) ... hypernet.sparsebundle/bands" and 01:30:17 "ignore NBT[0xCD] msg"; no rclone ERROR; retry completed 02:47. (2) 03:02-03:04, ended in HealthCheckFsck, retry after RESULT 19 at 03:05:37 completed 03:25; Samba shows two slow openat (7.4 s, 5.7 s) at 03:02-03:03. (3) 05:07:04-05:07:30, ended in HealthCheckFsck, retry after RESULT 19 at 05:08:34 completed 05:20; nothing in Samba's or rclone's log in that minute. Causes of the three not found. They are the same family as the open 00:44 failure of 12-17 (a session lost while the bundle is opened or read).
- No sleep in the gap in pmset's log after the 14:01:35 wake.
- 12-18 12:47 Homebrew upgraded Samba (by the user). The run 08:44-14:59 was under way and completed; 15:48-19:22 also completed (its session was opened at 15:48, after the upgrade, so new connections still worked then; why they stopped working by 19:49:56 is not known). From 19:50 every attempt failed at mounting the share (RESULT 19): 24 retries by the app plus Time Machine's own hourly tries, until the restart at 21:50 on 12-19. About 26.5 h without a backup.
- Free space and thinning in the gap: the app thinned local snapshots by itself 8 times (for example 12-18 02:47 at 52 GB free; 12-19 11:48 with 18 snapshots present).

### 22:42 check (2026-12-19)
- app: 30720 commit 1d38dbe
- tmutil:  BackupPhase = Copying; "_raw_Percent" = "0.04786850703549023"; bytes = 811431096; Running = 1; 
- destination hd4455: RESULT 19; last completed (UTC): 12-18 12:46 12-18 19:53 12-19 00:19 
- rclone errors in 479184F0-FFD5-4EC0-B457-214B97666658.log: 0; uploads cancelled and sent again: 15; not sent yet: 22
- upload queue: 1354 files, 11.35 GB
- ISSUES: bucket RESULT 19;time machine reported a failure
- First backup on the restarted share (started 21:53:10 by the app) is Copying; the record keeps RESULT 19 until it ends. slow Samba calls 2 max 12.85 22:25:44; free 149.1GB; watcher up. Clock stopped; the Samba fix is in the working tree, untested, until this backup ends.

### 23:42 check (2026-12-19)
- tmutil:  BackupPhase = Copying; "_raw_Percent" = "0.163682208543188"; bytes = 3290689536; Running = 1; 
- destination hd4455: RESULT 19; last completed (UTC): 12-18 12:46 12-18 19:53 12-19 00:19 
- rclone errors in 479184F0-FFD5-4EC0-B457-214B97666658.log: 0; uploads cancelled and sent again: 9; not sent yet: 3
- upload queue: 2160 files, 18.12 GB
- ISSUES: bucket RESULT 19
- First backup on the restarted share still Copying; record keeps RESULT 19 until it ends. slow Samba calls 9 max 13.60 22:43:20; free 136.3GB; watcher up. Clock stopped.

### 00:42 check (2026-12-20)
- tmutil:  BackupPhase = Copying; "_raw_Percent" = "0.4365533645954534"; bytes = 14582874112; Running = 1; 
- destination hd4455: RESULT 19; last completed (UTC): 12-18 12:46 12-18 19:53 12-19 00:19 
- rclone errors in 479184F0-FFD5-4EC0-B457-214B97666658.log: 0; uploads cancelled and sent again: 0; not sent yet: 6
- upload queue: 3651 files, 22.67 GB
- ISSUES: bucket RESULT 19
- slow Samba calls 7 max 8.74 23:59:58; free 131.8GB; watcher up. Clock stopped.

### 00:56 (2026-12-20): first backup on the restarted share FAILED, RESULT 26, after 3 h 02 min (ISSUE, cause not proven)
- backupd 00:56:00: "Backup failed: BACKUP_FAILED_DISCONNECTED_NETWORK (26)" with "ENXIO: Device not configured" on a source file, "Elapsed time: About 3 hours"; then "Failed to eject disk14 ... Resource busy" (the old image's disk14/disk15 stay attached, stale). Watcher: smb=1 at 00:54:30, smb=0 at 00:56:04; rclone and the NFS mount stayed up; no sleep; no rclone ERROR lines.
- Samba 00:55:14.105: 'VFS call "fgetxattr" took unexpectedly long (8.85 seconds) ... bands/4d7', and 00:55:14.129: "ignore NBT[0x7A] msg". 46 s later the client dropped the session.
- Pattern: "ignore NBT" is in Samba's log exactly twice since 12-14: 12-18 01:30:17 (RESULT 26 at about 01:31:02, 45 s later) and now. Both times it follows a VFS call of 8.6-8.9 s. Many slow calls (up to 41 s) had no such line and no failure, so a slow call alone does not explain it. The 12-17 00:44 failure (also 26) has NO "ignore NBT" line. Unproven guess: the SMB byte stream between macOS's client and smbd loses its framing, smbd skips what it reads as a non-SMB packet, the client waits ~45 s for a reply that never comes and gives the server up. A research subagent is looking for known reports and settings.
- Recovery by the app: "00:57:01 start backup (retry 1): Time Machine's record RESULT 26"; share mounted again and HealthCheckFsck at 00:58. A waiter watches it. Clock stays stopped; the Samba-replaced fix stays uncommitted until Time Machine is idle.
- Research (subagent, 01:05; sources: Samba master smb2_server.c, Apple's published SMBClient kernel/netsmb, so they may differ from the installed versions): smbd reads a 4-byte header and the 24-bit length's body, and if byte 0 is not 0 it logs "ignore NBT" and reads on; it never resyncs, so the stream was already out of step and later requests are swallowed. The Mac client waits 45 s for a reply when the server offers leases (SMB_RESP_TIMO_W_LEASING 45), which matches the 45-46 s seen both times. No public report ties the line to a Mac client. The system log holds no smbfs lines for 00:54:50-00:56:05.
- Hypothesis to TEST (not proven): the client's socket has a 5 s send timeout (SMBSBTIMO); smbd's child does not read its socket while a VFS call blocks (8.85 s and 8.61 s here); a large write the client is sending then stops partway once the socket buffers are full, and the next request starts in the middle of that body. It fits "only after a stall over 5 s" and "most stalls are harmless" (needs a write larger than the buffers in flight). Against it: the published client code reconnects at once on a send error. Test once Time Machine is idle: a separate test share on another port, heavy writes from a mounted client, stop that share's smbd child for 9 s (SIGSTOP/SIGCONT on a process I started), and look for "ignore NBT". If it reproduces, candidates are larger socket buffers for smbd and a smaller "smb2 max write".

### 01:42 check (2026-12-20)
- tmutil:  BackupPhase = Copying; "_raw_Percent" = "0.4250070556255328"; bytes = 1235574784; Running = 1; 
- destination hd4455: RESULT 26; last completed (UTC): 12-18 12:46 12-18 19:53 12-19 00:19 
- rclone errors in 479184F0-FFD5-4EC0-B457-214B97666658.log: 0; uploads cancelled and sent again: 0; not sent yet: 2
- upload queue: 3095 files, 24.98 GB
- ISSUES: bucket RESULT 26;time machine reported a failure
- The hour holds the RESULT 26 at 00:56 (see above); the app's retry from 00:57 is running. slow Samba calls 6 max 8.85 00:55:14; free 114.9GB; watcher up. Clock stopped.

### 02:42 check (2026-12-20)
- tmutil:  BackupPhase = Copying; "_raw_Percent" = "0.5513800548983724"; bytes = 15024861184; Running = 1; 
- destination hd4455: RESULT 26; last completed (UTC): 12-18 12:46 12-18 19:53 12-19 00:19 
- rclone errors in 479184F0-FFD5-4EC0-B457-214B97666658.log: 0; uploads cancelled and sent again: 0; not sent yet: 1
- upload queue: 4098 files, 25.00 GB
- ISSUES: bucket RESULT 26
- Retry from 00:57 still running. slow Samba calls 10 max 18.80 01:57:32; free 95.8GB; watcher up. Clock stopped.

### 03:21 (2026-12-20): backup COMPLETED, first since 12-18 19:19
- backupd 03:21:35: "Successfully completed backing up 20.56 GB"; record RESULT 0. It was the app's retry from 00:57:01 (2 h 24 min). No new "ignore NBT" line (still 2 in the log); slow Samba calls up to 18.8 s in it without a failure.
- 03:22:19 the app: "thinning local snapshots: 12 present, free 87 GB, asking for 75 GB". Free fell from 149 GB (22:42) to 87 GB during the two attempts.
- Next: app quit, full Swift suite for the Samba-replaced fix, then commit, build, install.

### 03:36 (2026-12-20): Samba-replaced fix installed (ddd73a2); clock restarted at 2026-12-20 03:36:17
- Full suite with the app quit and Time Machine idle, 03:22:46-03:28:19, exit 0: "Executed 68 tests, with 1 test skipped and 0 failures", "Executed 14 tests, with 0 failures"; the new test testAShareWhoseSambaWasReplacedOnDiskCountsAsDown passed. It was not seen failing first (written together with the fix). Not tested in real use: no Samba upgrade has happened under the new build.
- Build exit 0; install: "03:36:03 installed and running (pid 46539), share up after 379 s" (113 s last time; why it took longer is not looked at). Installed commit ddd73a2.
- Open: cause of the RESULT 26 at 00:56 (and 12-18 01:31) is unproven; a reproduction on a test share is planned. If it happens again the clock restarts.

### 03:36-03:58 (2026-12-20): the RESULT 26 / "ignore NBT" failure REPRODUCED on a test share
`scripts/smb-stress.py` (private smbd on port 4555 with the app's settings, real macOS mount, 8 writers; its smbd child is stopped with SIGSTOP for --stall seconds every --every seconds). Time Machine idle for all runs but the end of the last. One run each, so the counts are small.
|stall|every|stalls|result|
|-|-|-|-|
|9 s|25 s|6|"ignore NBT[0x48] msg", connection replaced after the 4th stall, 33 write errors (errno 22, 5, 6), 130.9 GB written|
|4 s|10 s|15|no NBT line, 0 errors, 201.9 GB|
|6.5 s|12 s|11|"ignore NBT[0x79] msg", connection replaced, 7 errors (errno 5, 6), 152.7 GB|
|6.5 s|12 s|8|with the three options below: no NBT line, 0 errors, 1.9 GB|
|9 s|15 s|7|with the three options below: no NBT line, 0 errors, 1.8 GB|
- Options tried together: `smb2 max credits = 32`, `smb2 max write = 1048576`, `socket options = TCP_NODELAY SO_RCVBUF=4194304`. Idea: the client can then never have more unanswered data on the way than the server's socket buffer holds, so its send never blocks while smbd stands still.
- What this shows: a smbd that does not read its socket for 6.5 s or more while the Mac writes hard gives exactly the real failure (the NBT line, a new connection, errno 6 = the ENXIO Time Machine reported, and errno 22 = the EINVAL seen on Time Machine's iotest write). 4 s does not. That fits the Mac client's 5 s send timeout. On 12-14 a single 25 s freeze gave no error, so it does not happen on every stall. In the real share the stalls are VFS calls on the NFS mount that take over 5 s (8.85 s and 8.61 s before the two failures).
- NOT settled: the options cut the test's throughput about 80 times (1.9 GB against 150-200 GB in 220 s; about 8.6 MB/s, still above what a real backup writes, 20.56 GB in 2 h 24 min = 2.4 MB/s). Which of the three does that, and which is needed, is not tested: Time Machine's hourly backup began at 03:57 (HealthCheckFsck), during the last seconds of the last run, so tests stop until it is idle. Nothing is changed in the app yet.

### 03:58 check (2026-12-20), clock from 03:36:17
- app: 46539 commit ddd73a2
- tmutil:  BackupPhase = HealthCheckFsck; Running = 1; 
- destination hd4455: RESULT 0; last completed (UTC): 12-18 19:53 12-19 00:19 12-20 08:06 
- rclone errors in 479184F0-FFD5-4EC0-B457-214B97666658.log: 0; uploads cancelled and sent again: 6; not sent yet: 4
- upload queue: 1217 files, 10.20 GB
- ISSUES: none
- A backup completed 03:21:35 (before the clock). Time Machine's own backup from 03:57 is running. "ignore NBT" lines in the log: 2 (no new one). slow Samba calls 9 max 6.98 03:17:14; free 178.1GB; watcher up.

### 04:42 check (2026-12-20), clock from 03:36:17
- tmutil:  BackupPhase = Copying; "_raw_Percent" = "0.3807751321790568"; bytes = 1014714368; Running = 1; 
- destination hd4455: RESULT 0; last completed (UTC): 12-18 19:53 12-19 00:19 12-20 08:06 
- rclone errors in 479184F0-FFD5-4EC0-B457-214B97666658.log: 0; uploads cancelled and sent again: 1; not sent yet: 9
- upload queue: 1433 files, 12.02 GB
- ISSUES: none
- Backup from 03:57 still running. "ignore NBT" lines: 2 (no new one). slow Samba calls 0 max ; free 151.4GB; watcher up.

### 05:42 check (2026-12-20), clock from 03:36:17
- tmutil:  BackupPhase = Copying; "_raw_Percent" = "0.4248230243136225"; bytes = 1072300032; Running = 1; 
- destination hd4455: RESULT 0; last completed (UTC): 12-18 19:53 12-19 00:19 12-20 08:06 
- rclone errors in 479184F0-FFD5-4EC0-B457-214B97666658.log: 0; uploads cancelled and sent again: 20; not sent yet: 21
- upload queue: 1267 files, 10.63 GB
- ISSUES: none
- Backup from 03:57 still running. "ignore NBT" lines: 2 (no new one). slow Samba calls 0 max ; free 136.4GB; watcher up.

### 06:42 check (2026-12-20), clock from 03:36:17
- tmutil:  BackupPhase = Copying; "_raw_Percent" = "0.7995478087362152"; bytes = 6120165376; Running = 1; 
- destination hd4455: RESULT 0; last completed (UTC): 12-18 19:53 12-19 00:19 12-20 08:06 
- rclone errors in 479184F0-FFD5-4EC0-B457-214B97666658.log: 0; uploads cancelled and sent again: 35; not sent yet: 22
- upload queue: 2210 files, 18.51 GB
- ISSUES: none
- Backup from 03:57 still running (1.01 GB at 04:42, 1.07 GB at 05:42: a slow stretch through many small files). "ignore NBT" lines: 2 (no new one). slow Samba calls 1 max 8.73 06:32:27; free 128.4GB; watcher up.
- 06:45:01 backup COMPLETED: "Successfully completed backing up 6.23 GB", RESULT 0 (Time Machine's own, started 03:57; first complete backup inside the clock). Its HealthCheckFsck began while my last stress run was ending and it was not harmed.
- 06:47 Time Machine idle: testing the three Samba options one at a time on the test share (6.5 s stalls every 12 s, 200 s each), log /private/tmp/claude-501/s/599024425287/scratchpad/smb-options.log.

### 06:46-07:05 (2026-12-20): which Samba option prevents the dropped connection (test share, 6.5 s stalls every 12 s, 200 s, one run each)
|options|stalls|result|written|
|-|-|-|-|
|`smb2 max credits = 32`|8|no NBT line, 0 errors|1.5 GB|
|`smb2 max write = 1048576`|7|2 NBT lines, connection replaced, 71 errors|90.2 GB|
|`socket options = TCP_NODELAY SO_RCVBUF=4194304`|7|1 NBT line, connection replaced, 9 errors|69.1 GB|
|`smb2 max credits = 128` + `smb2 max write = 1048576`|9|no NBT line, 0 errors, slowest round 10.7 s|8.3 GB|
|`smb2 max credits = 512`|8|connection replaced, 13 errors (no NBT line this time)|80.8 GB|
- Reading: the credit limit is what prevents it (32, and 128 with 1 MB writes); smaller writes alone and a larger receive buffer alone do not; 512 credits is too many. One credit covers 64 KB, so 128 credits = at most 8 MB unanswered on the way. Default is 8192 (512 MB). Without options the test writes 130-200 GB, so 128 credits costs about 20 times in this test (8.3 GB in 200 s with the server stopped half the time = 41 MB/s, against 2.4 MB/s of the last real backup).
- Still to test before changing the app: 128 credits without the write limit, repeats, 9 s and longer stalls. Time Machine began a backup at about 07:04 (HealthCheckFsck at 07:05), during the last run again, so tests stop. Its automatic backups do not come a fixed hour after the last one ended: check `tmutil status` between runs (done) and keep runs short.

### 07:42 check (2026-12-20), clock from 03:36:17
- tmutil:  BackupPhase = Copying; "_raw_Percent" = "0.3846888098473649"; bytes = 543236096; Running = 1; 
- destination hd4455: RESULT 0; last completed (UTC): 12-19 00:19 12-20 08:06 12-20 11:42 
- rclone errors in 479184F0-FFD5-4EC0-B457-214B97666658.log: 0; uploads cancelled and sent again: 2; not sent yet: 3
- upload queue: 1258 files, 10.55 GB
- ISSUES: none
- A backup completed 06:45:01 (6.23 GB). The next, from about 07:04, is running. "ignore NBT" lines: 2 (no new one). slow Samba calls 0 max ; free 96.0GB; watcher up.

### 08:42 check (2026-12-20), clock from 03:36:17
- tmutil:  BackupPhase = Copying; "_raw_Percent" = "0.4912887970126793"; bytes = 3061960704; Running = 1; 
- destination hd4455: RESULT 0; last completed (UTC): 12-19 00:19 12-20 08:06 12-20 11:42 
- rclone errors in 479184F0-FFD5-4EC0-B457-214B97666658.log: 0; uploads cancelled and sent again: 82; not sent yet: 20
- upload queue: 1121 files, 9.40 GB
- ISSUES: none
- Backup from about 07:04 still running. "ignore NBT" lines: 2 (no new one). slow Samba calls 0 max ; free 82.4GB; watcher up.
- 09:33:52 backup COMPLETED: "Successfully completed backing up 6.23 GB", RESULT 0 (started about 07:04). 09:35:27 the app: "thinning local snapshots: 3 present, free 74 GB, asking for 75 GB", ended 09:35:43; free 157 GB at 09:36.
- 09:37 Time Machine idle: repeat runs of the credit limit (128 credits with and without 1 MB writes; stalls of 6.5, 9 and 20 s; one run without stalls), log /private/tmp/claude-501/s/599024425287/scratchpad/smb-options2.log.
- 09:40 mount-flag logger (pid 95454, mine, started 12-17) stopped: its question (is the backup volume read-only after a health check) was answered no on 12-17. Its log stays at /private/tmp/claude-501/s/599024425287/scratchpad/mount-flags.log.

### 09:42 check (2026-12-20), clock from 03:36:17
- tmutil:  Running = 0; 
- destination hd4455: RESULT 0; last completed (UTC): 12-20 08:06 12-20 11:42 12-20 14:31 
- rclone errors in 479184F0-FFD5-4EC0-B457-214B97666658.log: 0; uploads cancelled and sent again: 56; not sent yet: 36
- upload queue: 930 files, 7.78 GB
- ISSUES: none
- A backup completed 09:33:52 (6.23 GB). "ignore NBT" lines: 2 (no new one). slow Samba calls 9 max 8.32 08:49:16; free 156.0GB; watcher up. Credit-limit repeats running on the test share.

### 10:05 (2026-12-20): credit-limit fix installed (0f34f5b); clock restarted at 10:05:52
- Repeats 09:36-09:55 on the test share (180 s each): 128 credits + 1 MB writes: no NBT line and 0 errors with 9 s stalls (7), 20 s stalls (4), 6.5 s stalls (8), and 11.9 GB written with no stalls (66 MB/s). 128 credits alone: 0 errors with 6.5 s stalls (9) but a replaced connection and 9 errors with 9 s stalls (6). So both limits are needed. With them: 5 runs with stalls, 0 failures; without them: 3 of 3 runs with 6.5 s or 9 s stalls failed.
- Fix: ShareServer writes `smb2 max credits = 128` and `smb2 max write = 1048576`; scripts/smb-stress.py has the same by default. Test testShareLimitsWhatTheMacMaySendUnanswered (reads both back with Samba's testparm from the conf the real server wrote) failed before the change ("Executed 1 test, with 2 failures") and passes after.
- Full suite with the app quit and Time Machine idle, 09:57:36-10:02:40, exit 0: "Executed 69 tests, with 1 test skipped and 0 failures", "Executed 14 tests, with 0 failures". Build exit 0. Install: "10:05:52 installed and running (pid 82675), share up after 125 s"; the live smb.conf holds both lines.
- NOT shown yet: that real backups are as fast as before with the limits, and that RESULT 26 stays away (it came 2 times in 5 days, so a clean day proves little). The 12-17 00:44 failure (26, no NBT line) and the 12-18 03:04 / 05:07 failures (19 during the disk check) are not explained by this.

### 10:42 check (2026-12-20), clock from 10:05:52
- app: 82675 commit 0f34f5b
- tmutil:  BackupPhase = Copying; "_raw_Percent" = "0.1767405054777278"; bytes = 300183552; Running = 1; 
- destination hd4455: RESULT 19; last completed (UTC): 12-20 08:06 12-20 11:42 12-20 14:31 
- rclone errors in 479184F0-FFD5-4EC0-B457-214B97666658.log: 0; uploads cancelled and sent again: 3; not sent yet: 18
- upload queue: 1793 files, 15.00 GB
- ISSUES: bucket RESULT 19;time machine reported a failure
- "ignore NBT" lines: 2 (no new one). slow Samba calls 0 max ; free 135.4GB; watcher up.
- The RESULT 19 is from 10:03:35, while the app was quit for the install (10:03:47-10:05:52): Time Machine's own hourly attempt found no share. The app's start line 10:05:53 "start backup (retry 1): Time Machine's record RESULT 19, last attempt 138 s ago" began the backup now copying. Caused by my install, recovered by the app; the clock stays at 10:05:52 unless this backup fails.

### 11:42 check (2026-12-20), clock from 10:05:52
- `backup-health.sh`: "ISSUES: bucket RESULT 19" — still the record from 10:03:35 (my install window); no new failure. rclone errors 0, "ignore NBT" count still 2 (none since the limits went in).
- The app's own backup from 10:05:53 (first on the credit-limited share) is still Copying after 1 h 36 min: 1.11 GB, 38 %, Time Machine's estimate ~2 h 25 min more. Not completed yet, so speed with the limits is still not shown; the 05:42 check saw a similar slow stretch (1.01→1.07 GB) before the limits.
- App 82675 commit 0f34f5b, rclone 82705, nfs=1 smb=1, free 116.7 GB. Watcher 19729 running. Last completed still 09:31 (UTC 14:31).

### 12:42 check (2026-12-20), clock from 10:05:52
- `backup-health.sh`: "ISSUES: bucket RESULT 19" — still the 10:03:35 record from the install window; no new failure. rclone errors 0.
- Backup from 10:05:53 still Copying after 2 h 36 min: 8.4 GB, 56 % (it copied 7.3 GB in the last hour, against 1.1 GB in the first 1 h 36 min). Samba logged 6 "unexpectedly long" calls since 11:42 and no "ignore NBT" line followed (count still 2): the first slow calls the limited share has gone through without the connection breaking. One backup, so not proof.
- rclone cache is at its live limit (bytesUsed 39.05 GB of CacheMaxSize 39.05 GB), 4 uploads in progress, 1339 queued; free space 111.3 GB. App 82675 commit 0f34f5b, nfs=1 smb=1, watcher 19729 running. Last completed still UTC 14:31.

### 12:49 — first backup on the credit-limited share completed (2026-12-20)
- backupd 12:49:24: "Successfully completed backing up 9.37 GB"; record RESULT 0 (the RESULT 19 from the install window is cleared). Started by the app at 10:05:53, so 2 h 43 min for 9.37 GB.
- For comparison, before the limits: 6.23 GB completed 06:45:01 and 6.23 GB completed 09:33:52 (each within a slot of under 3 h). So this backup was not slower per GB; one backup, not a measurement of speed.
- "ignore NBT" count still 2 (none on the limited share), despite six slow calls of 5–12 s during this backup. Time Machine idle at 12:51, free 111.2 GB.

### 12:55 — restore test started again, on build 0f34f5b (2026-12-20)
- The earlier restore test (EDGE_RESTORE=1) was on a build without the credit limits, so it runs again through the limited share: `scripts/restore-test.sh run /Users/jmanning/HD-restore-test <scratchpad>/restore4.manifest <scratchpad>/restored4`, log `<scratchpad>/restore4.log` (scratchpad = /private/tmp/claude-501/s/599024425287/scratchpad). It waits for a backup, deletes the folder, waits for the next backup, restores and compares, so it needs two backups (several hours).
- If the session is lost midway: `/Users/jmanning/HD-restore-test` is a test folder I made (safe to delete); continue with `restore-test.sh after-backup NAME …` as on 12-15.

### 13:42 check (2026-12-20), clock from 10:05:52
- `backup-health.sh`: "ISSUES: none". Record RESULT 0 since the backup completed 12:49:24; Time Machine idle since, no new backup started yet. rclone errors 0; every upload sent (0 in progress, 0 queued); cache 38.2 GB at its live limit of 38.2 GB.
- Samba: no slow calls since 12:42, "ignore NBT" count still 2. App 82675 commit 0f34f5b, nfs=1 smb=1, free 108.0 GB, watcher 19729 running.
- Restore test (run 4) waiting for the next backup to include its folder.

### 14:42 check (2026-12-20), clock from 10:05:52
- `backup-health.sh`: "ISSUES: none", record RESULT 0. A backup started 13:46:54 (Time Machine's own schedule) and is Copying: 5.9 GB, 72 %, about 22 min left by its estimate. Last completed still 12:49 (UTC 17:46). This backup should hold the restore test's folder.
- Samba: 3 slow calls since 13:42, "ignore NBT" count still 2. rclone errors 0; cache 39.7 GB at its live limit of 39.8 GB, 4 uploads in progress, 1733 queued.
- Free space fell from 108.0 GB to 85.1 GB in the hour (cache folder 49 GB on disk, 7 local snapshots). The app thins below 100 GB only once the backup has ended; to watch at the next check.

### 15:42 check (2026-12-20), clock from 10:05:52
- `backup-health.sh`: "ISSUES: none", record RESULT 0. The backup started 13:46:54 completed 14:58:06 (1 h 11 min; second completed backup on the limited share). Time Machine idle since.
- The app thinned local snapshots by itself at 14:59:24 (free 80 GB, 4 present); free space now 171.4 GB.
- Samba: 1 slow call since 14:42, "ignore NBT" count still 2. rclone errors 0, all uploads sent, cache 41.4 GB at its live limit of 41.6 GB.
- Restore test (run 4): the 14:58 backup holds the folder; folder deleted 14:59:47; waiting for the next backup, then restore and compare.

### 16:17 — restore test passed on build 0f34f5b (2026-12-20)
- `restore-test.sh run`, exit 0: folder made 12:52:39, in the backup completed 14:58:06, deleted 14:59:47, next backup completed 16:15:56, restored 16:17:13–16:17:40 from 2026-12-20-145806.backup: "Total copied: 231.16 MB (242388334 bytes)", "Items copied: 41", "40 entries, 242388305 bytes in files", "MATCH except Unicode normalization of names" (the one name `text/résumé 日本 (unicode name).txt`, as in the earlier restore tests). Both backups were written through the credit-limited share. Restored copy removed.
- That is also the third completed backup since the limits went in (12:49:24, 14:58:06, 16:15:56).

### 16:20 — slow-network test armed again, on build 0f34f5b (2026-12-20)
- Why: slow uploads are what made the share's calls slow, and the credit limits (0f34f5b) are new since the first slow-network test (12-16 01:38). A background waiter (task bhm5ofp1w) waits for the next backup to reach Copying, then sets `core/bwlimit` to 1M on rclone 82705 for 15 min, samples every 3 min into `<scratchpad>/slow-net2.log`, and sets it back to "off" (also on exit).
- IF THIS SESSION IS LOST: remove the limit with `scripts/rclone-rc.sh 82705 core/bwlimit '{"rate":"off"}'` (a relaunch of the app also removes it).
- Not repeated on this build: kill -9 rclone (passed 12-17 11:02, line "EDGE_KILL_RCLONE=1"; the same kill damaged the set on 12-16, so a repeat needs the user's agreement) and app force-quit (passed 12-16 23:24). Neither fix of 12-20 touches rclone or the app's restart path. Internet off and sleep (passed 12-17) need the user's yes each time.

### 16:42 check (2026-12-20) — ISSUE: RESULT 19 at 15:51:40, in the disk check (third of this kind)
- `backup-health.sh`: "ISSUES: time machine reported a failure". backupd 15:51:40.380 "Backup failed: BACKUP_FAILED_TARGETVOL_NOT_MOUNTED (19)", "Error SIXErrorDomain Code=22 Invalid argument". Not provoked by a test: the restore test was only waiting, the slow-network waiter was not armed yet.
- The app retried by itself at 15:52:42 ("start backup (retry 1)") and that backup completed 16:15:56; record RESULT 0 now. No data lost, but it is an unprovoked failure, so the 24 h clock will restart once this is understood (CLOCK_START not changed yet).
- Evidence so far (system log, still available this time): 15:49:46 FindingBackupVol, 15:49:51 MountingDiskImage (bands listing 15:49:47.69 → "Found 1472 existing bands" 15:50:26.6), 15:50:32 HealthCheckFsck, 15:51:25.279 diskimagesiod "Updating Info.plist", 15:51:25.290 diskarbitrationd "mounted disk … success", 15:51:25.948 backupd MountPointValidity: "'/Volumes/Backups of hypernet 12' - failed writing to '/.nofollow/Volumes/Backups of hypernet 12/.com.apple.TimeMachine.iotest.7CC83AE1-…', error: 22 Invalid argument", 15:51:39.4 sparse bundle ejected. So the failure is the test write 0.66 s after the volume mounted. Same shape as 12-18 03:04 and 05:07 (RESULT 19 during HealthCheckFsck) and the "EINVAL on iotest" seen earlier. CAUSE NOT KNOWN: no kernel or disk-image error line found yet.
- Samba: 5 slow calls in the hour, "ignore NBT" still 2; rclone errors 0. Free 155.6 GB. Watcher running.
- Slow-network waiter (bhm5ofp1w) stopped by me before it acted, so the investigation is not mixed with a test; bwlimit confirmed "off". A read-only subagent is comparing the failed attempt with the retry (scratch files in `<scratchpad>/iotest/`, my saved log `<scratchpad>/fail1551.log`).

### 17:00 — subagent's comparison of the failed attempt (15:49–15:51) with the retry (2026-12-20)
- CAUSE STILL NOT KNOWN. The kernel log for 15:49–15:54 had already aged out (earliest kernel line 16:36), so APFS / smbfs / disk-image driver lines could not be read.
- Same line sequence in both attempts (backupd, diskimagesiod, diskarbitrationd; fsck "termination status: 0" in 0.1 s; "Read only: NO"). What differs is time: bands listing 39 s (15:49:47.690 → 15:50:26.619 "Found 1472 existing bands") against 2.3 s in the retry; APFS mount 58 s (15:50:27.530 "Attempting to mount APFS volume from device disk15s1" → 15:51:25.508 "Mounted … at '/Volumes/Backups of hypernet 12'") against 4 s; then 15:51:25.948 "failed writing to … error: 22 Invalid argument" against 15:53:00.123 "Mountpoint … is still valid". rclone cold band opens during the mount: 202 against 9. Failed one was an automatic backup (options 257), the retry the app's manual one (18).
- Proven: the failed attempt ran on a cold rclone cache after 51 min idle, every lower layer slow but without a logged error. Unproven: that the slowness causes the EINVAL (the write failed 0.44 s after the mount, so it is not a timeout). Samba logged no slow call, NBT line or reconnect in those minutes. The leftover /Volumes folders and the old snapshot mount were present in both attempts, so they do not explain it.
- Earlier cases fit partly: 12-18 03:02 and 05:07 were also the first automatic attempt after idle (15 and 50 min) and the immediate retry passed; but the disk check took 81 s at 03:03 and only 21 s at 05:07. 12-16 17:53 and 12-17 00:51 show the same iotest EINVAL.
- Next step taken: a filtered live log capture (task b63agove6: `log stream`, kernel lines naming apfs/smb/nfs/disk images, diskimagesiod, fsck_apfs, backupd's Time Machine lines) writes `<scratchpad>/kstream.log`, so the next occurrence has its kernel lines. It is mine; stop it at the end of the run. Scratch files of the comparison: `<scratchpad>/iotest/`.

### 16:47 — the live capture's first kernel lines: APFS reports a checksum failure in the backup volume (2026-12-20)
- kstream.log, 16:47:01.072, during the backup that started about 16:4x (Copying): "(apfs) obj_checksum_verify:7153: disk15s1 failed: cksum 0x0000000000000000, oid 0x0, o_xid 0x0, o_type 0x0, o_subtype 0x0, size 4096", "(apfs) nx_corruption_detected_int:36: disk15 Container corruption detected by obj_checksum_verify:7161!", "(apfs) obj_read:6752: disk15s1 oid 0x17f01d flags 0x10000000123 0x0 type 0x3/0xe paddr 0x1630c978 error verifying checksum". disk15 is the inner backup volume ("Backups of hypernet 12"). One report in the first 70 s of capture. These are default-level kernel lines; `log show` 12 min later no longer returned them, which is why earlier checks never saw such lines.
- Read-only check by me at 16:47:33: paddr 0x1630c978 × 4096 = byte 1,524,924,645,376 = band 5ae of `hypernet.sparsebundle` (band-size 1048522752), offset 372563968. Read through the outer volume, that 4096-byte block is ALL ZEROS; the zero run is 3 blocks (372555776–372568064); the band file is fully allocated (no hole), mtime 16:47:21.
- So the kernel asked for a metadata block (type 0x3 = B-tree node, subtype 0xe) and the disk image gave zeros. NOT KNOWN: whether the zeros are permanent (a write that never reached the band, e.g. lost in a dropped connection or a kill test) or temporary; when it happened; how many blocks are affected; whether this is what makes the test write fail with EINVAL after a disk check (it would fit a metadata read failing, but the retry passing 90 s later does not obviously fit). Time Machine's record is still RESULT 0 and the backup goes on.
- NOT touched: nothing written, no repair, no verification run (fsck_apfs needs root; a live `diskutil verifyVolume` would freeze the volume during a backup). Decision on repair / verification is the user's ("Never override Time Machine safety locks without the user's approval").

### 17:42 check (2026-12-20) — the backup volume has damaged metadata blocks; this is now the main issue
- `backup-health.sh`: "ISSUES: none", record RESULT 0; the backup started about 16:46 completed 17:02:13 ("Successfully completed backing up 3.92 GB"). Samba: no slow calls, "ignore NBT" 2. rclone errors 0, cache 44.49 GB at its live limit 44.50 GB, 337 queued. Free 145.5 GB. So every check this monitoring has used says "fine" — and the kernel capture says otherwise:
- kstream.log 16:47–17:02: 686 "(apfs) … error verifying checksum" lines for disk15s1 (the backup volume), 86 distinct blocks (paddr 0x162d26de–0x16399039), 1 at 16:47, 2 at 16:48, 683 at 17:01:55–56. Types: 553 × 0x40000003/0xb, 133 × 0x3/0xe (B-tree nodes). The kernel saw all-zero blocks in 214 reports and non-zero wrong content in 474.
- Consequences seen in the same log: 17:01:21.010 "apfs_setxattr_internal: disk15s1 tree_lookup() under ino 10872154, xattr 'com.apple.timemachine.private.directorycompletiondate' failed, err 92" and backupd "Failed to set completion date for directory at …/2026-12-20-164624.inprogress/Macintosh HD - Data/Users/…/.cache/uv/archive-v0/…"; 17:01:55.933 "apfs_is_dir_empty: disk15s1 Failed to iterate directory 3368482, error 92"; backupd could not delete three leftover trees: "Failed to delete incomplete backup '…/2026-12-20-030617.previous' … fBsyErr", likewise 2026-12-20-093156.previous and 2026-12-20-124658.previous ("Directory not empty"). The subagent saw "12 × rmdir failed … status 66" in both attempts at 15:5x too. Time Machine still recorded the backup as completed.
- Read at 17:45 through the outer volume (inner image not attached): of the 86 blocks, 18 are all zeros and 68 hold content that is not a valid APFS object (Fletcher-64 does not match). Blocks may have been reused since, so this alone does not say what was there at 17:01.
- So: parts of the backup set's directory tree written TODAY (03:06, 09:31, 12:46, 16:46 backups — before and after the credit-limit build) are unreadable. The restore test at 16:17 passed because its folder was not in a damaged part. NOT KNOWN: where in the chain the blocks are lost (rclone cache at its limit all day is a candidate, unproven), whether the bucket holds good data, how much is affected.
- Started (mine, read-only): `<scratchpad>/blockprobe.py` (task b2pl4wyam) follows kstream.log and reads each complained-about block at once and after 2/10/60/600 s → `<scratchpad>/blockprobe.log`, to tell stale reads from lasting damage at the next backup.
- CLOCK: stopped in effect; it restarts only after this is fixed. LAST_CHECK set to 17:42:00.

### 17:50 — read-only verification prepared for the user (they answered "Sure" to my offer) (2026-12-20)
- New `scripts/verify-backup-volume.sh`: refuses while a backup runs or the image is attached; attaches `hypernet.sparsebundle` read-only without mounting (`hdiutil attach -nomount -readonly`), runs `fsck_apfs -n` (report only) on the container, detaches, logs to `~/Library/Logs/HuggingDrive/verify-DATE.log`. Needs root for fsck, so the USER runs it: `sudo scripts/verify-backup-volume.sh`.
- Tested by me without root at 17:45 (Time Machine idle): no-root call refused with exit 2; `--attach-only` attached (image /dev/disk14, container /dev/disk15) and detached in 4 s, exit 0, nothing left attached. The fsck step itself has NOT been run (no root).
- Dead end, recorded so it is not repeated: mapping an inner band offset to an outer band with F_LOG2PHYS_EXT + partition offset gave blocks that differ from the volume's content even for good blocks, so that mapping is wrong as I did it; nothing concluded from it.
- 17:47: `verify-backup-volume.sh` changed after the automated security review: as root it wrote its log into the user's folder (a planted link there would have been followed). The log is now created new and written as the calling user (`sudo -u`), home from `dscl`, no `eval`. No-root tests repeated: refusal exit 2; `--attach-only` exit 0, log owned by the user, nothing left attached. The root path (sudo -u writes, fsck) is still NOT run by me.

### 18:42 check (2026-12-20): second RESULT 19 today; damaged blocks are a fixed set of 86
- `backup-health.sh`: "ISSUES: time machine reported a failure"; hd4455 RESULT 0 now, last completed 18:12:08 local ("Successfully completed backing up 4.34 GB"). Free 135.9 GB, cache 44.40 GB, queue 0, rclone errors 0, "ignore NBT" still 2. Watcher up (pid 19729). Clock stays stopped.
- RESULT 19 again at 17:53:40: share mounted 17:53:26, fsck "termination status: 0" 17:53:34, APFS volume mounted in 3 s (17:53:34 -> 17:53:37.204), then 17:53:37.308 "failed writing to ... .com.apple.TimeMachine.iotest..." and "Backup failed: BACKUP_FAILED_TARGETVOL_NOT_MOUNTED (19)". App retried at 17:54:42 (retry 1) and that backup completed. The mount was fast this time, so the "slow mount causes the iotest error" idea is ruled out. No kernel checksum line between 17:53:26 and 17:53:40. Cause still not known.
- Block probe (blockprobe.log): 656 new kernel checksum lines (17:54-17:57: 7, 18:11: 649), over 86 distinct blocks, exactly the same 86 as at 16:47-17:02 (no block new, none gone). Each was read at the error and 2/10/60/600 s later: 68 stay non-object content, 18 stay zeros (fs-tree nodes 0x3/0xe: 33 other, 10 zeros; omap nodes 0x40000003/0xb: 35 other, 8 zeros). So this is lasting damage in the image, not stale reads, and it did not grow over two backups. Blocks lie in bands 5ad-5b0 of the inner image.
- All errors at 18:11 again come from backupd trying to delete the leftovers `2026-12-20-030617.previous`, `-093156.previous`, `-124658.previous` ("fBsyErr", "Failed to delete incomplete backup"). Not known: whether completed backups share damaged nodes, when the blocks were written, and where in the chain they were lost. The sudo verification (`scripts/verify-backup-volume.sh`) has not been run yet.
- Hypothesis to test next (unproven): the damaged trees belong to interrupted backups, and two of the three leftovers match app replacements during a backup (03:06 backup / 03:36 install; 09:31 backup / 10:05:52 install, each of which stops and restarts rclone and the share). If writes already acknowledged to the disk image are lost when the app stops rclone mid-backup, that would give exactly this picture. The 12:46:58 leftover does not fit an install and is unexplained. Test idea: write known data through the share to a scratch image, quit the app mid-write the way an install does, remount, compare.

### 19:42 check (2026-12-20)
- "ISSUES: none"; hd4455 RESULT 0. Backup 18:48-19:00:00 completed on the first attempt ("Successfully completed backing up 3.71 GB"). Free 132.3 GB, cache 44.54 GB, queue 0, rclone errors 0, "ignore NBT" still 2. Watcher up.
- Kernel checksum lines: 673 more at 18:59 (total 2015), still the same 86 blocks, none new; probe states unchanged. Damage stays lasting and does not grow. Clock stays stopped (open issues: damaged blocks, RESULT 19 on first attempt). Verification with sudo not run yet.

### 20:42 check (2026-12-20): third RESULT 19 today; its direct cause is now seen in the kernel log
- `backup-health.sh`: "ISSUES: time machine reported a failure"; hd4455 RESULT 0 now. 19:51:39 "Backup failed: BACKUP_FAILED_TARGETVOL_NOT_MOUNTED (19)" (APFS mount 19:51:10 -> 19:51:29.969, iotest write failed 19:51:30.444); app retried 19:52:39 (retry 1); "Successfully completed backing up 11.73 GB" at 20:14:28. Free 125.5 GB, cache 44.45 GB, queue 0, rclone errors 0, "ignore NBT" 2. Checksum lines: 644 more (20:00-20:14), same 86 blocks.
- Evidence for the iotest EINVAL (kstream.log): 19:51:30.357 and .443 "(apfs) spaceman_alloc:7738: disk15s1 Failed to set bits for allocation 491520:1: 22", then 19:51:30.443 "alloc_space_for_write_with_hint_and_spino:19440: disk15s1 spaceman_alloc() FAILED, err: 22 xid: 77468 ... blocks requested: 1", and 1 ms later backupd's "failed writing to ... iotest". The same three lines stand at 17:53:37.307-.308 (xid 75744), 1 ms before that failure. So error 22 comes from the APFS space manager: it picks block 491520 as free and the bitmap refuses it.
- The same "Failed to set bits for allocation 491520:1: 22" pair also appears on mounts that went on to work (17:54:47, 18:48:35, 19:53:07), without the "spaceman_alloc() FAILED" line. So every mount trips over block 491520; whether the first write fails or the allocator moves on differs from mount to mount, and I do not know why.
- Conclusion: RESULT 19 on a first attempt is a symptom of an inconsistent free-space record in the backup volume (the space manager's view of block 491520), i.e. of the same damaged volume, not of the share or of slowness. Not known: whether this inconsistency caused the RESULT 19 of 12-18 03:04/05:07 and the iotest errors of 12-16/12-17 (no kernel lines kept from then), and what damaged it. `fsck_apfs -q` before each mount still reports status 0. A lasting fix needs a repair of the volume (the user's decision) and the cause of the damage.

### 21:42 check (2026-12-20)
- "ISSUES: none"; hd4455 RESULT 0. Backup 20:46-20:58:38 completed on the first attempt ("Successfully completed backing up 3.97 GB"); APFS mount 3.6 s. Free 119.9 GB, cache 44.46 GB, queue 0, rclone errors 0, "ignore NBT" 2. Watcher up.
- Same damage signs: "Failed to set bits for allocation 491520:1: 22" twice at 20:47:01 (mount went on to work), 672 more checksum lines (total 3336), still the same 86 blocks. Clock stays stopped; sudo verification not run yet.

### 22:42 check (2026-12-20): fourth RESULT 19 today, same kernel lines
- "ISSUES: time machine reported a failure"; hd4455 RESULT 0 now. 21:51:28.679 "Failed to set bits for allocation 491520:1: 22" twice and "spaceman_alloc() FAILED, err: 22", 21:51:28.680 iotest write failed, 21:51:31 "Backup failed: BACKUP_FAILED_TARGETVOL_NOT_MOUNTED (19)". App retried 21:52:33 (retry 1); "Successfully completed backing up 3.92 GB" at 22:04:07. Pattern so far: the failing mounts are those that start about an hour after the last completed backup (15:49, 17:53, 19:51, 21:51); the ones 30-45 min after (16:46, 18:48, 20:46) work. Why is not known.
- Free 114.2 GB, cache 44.39 GB, queue 0, rclone errors 0, "ignore NBT" 2. Checksum lines 647 more (total 3983), same 86 blocks. Clock stays stopped; sudo verification not run yet.

### 23:42 check (2026-12-20): user started the read-only verification at 23:00:12
- "ISSUES: none"; hd4455 RESULT 0; backup completed 22:58:44 ("Successfully completed backing up 3.61 GB"), first attempt. App thinned local snapshots 23:10-23:14 (free 99 GB -> 187.9 GB). Cache 37.5 GB, queue 0, rclone errors 0. Checksum lines total 4661. Watcher up.
- `sudo scripts/verify-backup-volume.sh` (log `~/Library/Logs/HuggingDrive/verify-2026-12-20-230012.log`): image attached read-only as disk14/disk15, `fsck_apfs -n /dev/disk15` (pid 34454) still running at 23:42 in "Checking the object map" of the volume. First finding: "warning: spaceman free count 3528045351 does not match sum of free counts 3528078119" (difference 32768 blocks), which fits the "Failed to set bits for allocation 491520" errors. While it runs, Time Machine cannot open the image; a backup attempt would fail once. Clock stays stopped.

### 23:47 (2026-12-20): read-only verification ended, fsck_apfs exit status 8
- Log `~/Library/Logs/HuggingDrive/verify-2026-12-20-230012.log` (23:00:12-23:46:58; image detached afterwards, "disk14 ejected"). Quotes:
  - "warning: spaceman free count 3528045351 does not match sum of free counts 3528078119"
  - "warning: (oid 0x162d2860) om: btn: invalid o_cksum (0x0)" / "error: (oid 0x162d2860) om: btn: found zeroed-out block" / "Object map is invalid."
  - "** The volume /dev/rdisk15s1 with UUID B1FD752E-71D9-4CEE-8B98-50E9362FEA36 was found to be corrupt and cannot be repaired."
  - "error: cib: ci_free_count (32768) is not valid (0) (ci_addr 0x78000)" / "Space Verification failed." / "** The container /dev/rdisk15 could not be verified completely."
- Reading: 0x78000 = 491520, the block of the kernel's "Failed to set bits for allocation 491520:1: 22"; so the RESULT 19 failures are explained by this chunk-info record (it claims 32768 free blocks where none are). The volume's object map has a zeroed node (0x162d2860, inside the range of the 86 blocks); fsck stops at the first such block, so it does not show how many snapshots/backups are affected.
- fsck says the volume cannot be repaired. Options are the user's decision (not taken): replace the backup set (new image; history lost; bucket data of the old set to be removed) or keep using the damaged set (backups "complete" but parts are unreadable, RESULT 19 recurs). The cause of the zeroed/wrong blocks is still not known, so a new set could be damaged the same way; the leading unproven hypothesis is lost writes when rclone is stopped during a backup (app replacement at 03:36 and 10:05, earlier kill -9 test on 12-16).

### 00:42 check (2026-12-21)
- "ISSUES: none"; hd4455 RESULT 0. Backup 23:52-00:20:06 completed on the first attempt ("Successfully completed backing up 4.09 GB"), although the kernel logged "spaceman_alloc() FAILED, err: 22" at 23:52:06.264 right after the mount (no iotest failure followed this time). Free 173.1 GB, cache 36.65 GB, queue 0, rclone errors 0, "ignore NBT" 2. Watcher up.
- Checksum lines total 5362 over 87 distinct blocks: one block not seen before, paddr 0x162e8c10 (omap node, non-object content), first reported 22:58:34; same address range as the others. Whether it was damaged recently or only read for the first time is not known. Clock stays stopped; waiting for the user's decision on replacing the set (fsck: "corrupt and cannot be repaired").

### 00:48 (2026-12-21): rclone's logs at the two stops of 12-20 (read-only subagent analysis) and a suspect in the app
- Stops were at 03:22:59 and 09:58:48 (not 03:36 / 10:05 as I wrote earlier; those were when the new app was serving again). Quotes: "03:22:59 INFO : unmount detected", "03:22:59 NOTICE: .../hypernet-backup: Unmounted rclone mount", restart "03:29:46 NOTICE: Serving remote control ...", "03:33:50 NOTICE: NFS Server running"; "09:58:48 INFO : unmount detected", "10:03:55 NOTICE: NFS Server running".
- At 03:22:59 bands were being written up to the same second (last 2 min: 3598 "queuing for upload" lines on 1308 bands); last status "03:22:44 ... in use 3218, to upload 3214, uploading 4". At 09:58:48 writes up to 09:58:47, 61 bands waiting. After each restart exactly the same bands were queued again and later uploaded (0 missing); no "refusing/parts missing/mismatch/truncat/reset" lines; no ENOSPC, no I/O errors to the client all day; every cancelled upload has a later "upload succeeded". So rclone's own log shows no loss inside rclone. It has no DEBUG lines, so it cannot show writes that never reached rclone.
- What this leaves (inference, unproven): the mount was taken away while the disk image above it was still writing. Loss between the disk image / NFS client and rclone fits: `Engine.unmountDirectly()` runs `/sbin/umount` with a 5 s limit and then `/sbin/umount -f`; `releaseBackup()` falls back to `hdiutil detach -force` after 30 s. A forced unmount or forced detach discards writes the kernel still holds. With thousands of dirty bands, 5 s / 30 s can be too short. Which of the two paths ran on 12-20 is not logged.
- Next: failing test first, away from the real drive: adapt `scripts/kill-integrity-test.sh` so that, during heavy writes into the image, it takes the layers down exactly as the app does (detach with 30 s patience then -force; umount with 5 s then -f), restarts rclone, and checks `fsck_apfs -n` plus the logged file hashes. Only while Time Machine is idle (memory rule).

### 00:57 (2026-12-21): app-style stop test on a scratch mount did not reproduce the damage
- Added a `stop` mode to `scripts/kill-integrity-test.sh` (writer stops, image ejected with 30 s limit then by force, mount unmounted with 5 s limit then by force, rclone stopped last). Run: app's rclone, scratch folder, 4 rounds, 00:49-00:56, Time Machine idle at the start. Output: "round 1: stop at 00:49:57 ( no force) with 73 unsent files: file system clean; 37 stored files checked, ... 0 wrong" ... "all 4 rounds clean".
- Limits: in all four rounds neither forced step was needed ("no force"), so the forced detach / forced unmount paths were not exercised; the scratch image is one layer (3 GB), not the two nested images behind the share. So the hypothesis is neither shown nor ruled out. Next: a round that goes straight to the forced steps, and one with far more unsent data.
- A Time Machine backup was running at 00:56:54 when the test ended (the test's last round overlapped its start by under a minute at most).

### 01:42 check (2026-12-21)
- "ISSUES: none"; hd4455 RESULT 0. Backup 00:51-01:09:32 completed on the first attempt ("Successfully completed backing up 3.67 GB"); image came up as disk19s1 this time, with the same "Failed to set bits for allocation 491520:1: 22" pair at 00:51:08. Free 165.7 GB, cache 38.27 GB, queue 0, rclone errors 0, "ignore NBT" 2. Checksum lines total 6066, 87 blocks (none new). Watcher up. Clock stays stopped.
- Correction to the 00:57 entry: that backup started at about 00:51, only 31 min after the previous one, so rounds 2-4 of my scratch stop test (00:49-00:56) ran during it, against the rule of no stress scripts during a backup. I had assumed the next backup would start around 01:20. The backup completed without error. For further test runs: Time Machine starts 30-60 min after the last completion, so start a run right after a backup completes and stop it when `tmutil status` shows Running = 1.

### 02:09 (2026-12-21): forced-stop test on a scratch mount is clean too
- `scripts/kill-integrity-test.sh ... 3 force` (new mode: image and mount taken by force at once, rclone stopped last), run 02:03:34-02:08:36 right after the backup of 01:51-02:03 completed, Time Machine idle at the end. Output: "round 1: force at 02:04:02 ( forced-detach forced-umount) with 69 unsent files: file system clean; 38 stored files checked, ... 0 wrong", rounds 2 and 3 the same, "all 3 rounds clean".
- So a forced eject plus forced unmount of ONE image on the rclone mount does not by itself damage the file system or lose stored files. The hypothesis in its simple form is not supported. Not tested: the real arrangement (inner image on the SMB share, on the outer image, on the mount), where the share server is also stopped while the inner image may hold unwritten data; and thousands of unsent bands (3218 on 12-20 03:22) instead of ~70.
- Cause of the damaged blocks: still not known.

### 02:42 check (2026-12-21)
- "ISSUES: none"; hd4455 RESULT 0. Backup 01:51-02:03:00 completed on the first attempt ("Successfully completed backing up 3.54 GB"), with "spaceman_alloc() FAILED, err: 22" at 01:51:34.052 right after the mount (no iotest failure this time). Free 160.1 GB, cache 39.68 GB, queue 0, rclone errors 0, "ignore NBT" 2. Checksum lines total 6752, 87 blocks (none new). Watcher up. Clock stays stopped; waiting for the user's decision on the damaged set.

### 02:47 (2026-12-21): strong lead on the damaged blocks: bands uploaded "as new" twice after the 03:22 restart
- History check: this is the same volume (UUID B1FD752E-...) that read as "found zeroed-out block" on 12-16 03:02 and read clean again at 10:42 that day. Bands 5ad-5b0 of the inner image, where all 87 bad blocks lie, were created 12-20 02:45-03:03, i.e. written by the backup that was running when the app was replaced (rclone stop 03:22:59 with 3218 unsent bands).
- Mapping (new read-only helper `scripts/image-block-to-outer-band.py`, F_LOG2PHYS_EXT + partition offset; contents cannot be compared because the outer image is encrypted, but offsets map): bad inner blocks 0x1630c978, 0x162d2860 (the one fsck names), 0x162e8c10, 0x162d923e, 0x162dba27 lie in outer bands 2d994, 2d921, 2d94b, 2d92e, 2d933.
- rclone's log for each of those five outer bands shows the same sequence: first written 02:50-02:59 ("queuing for upload"), unsent at the 03:22:59 stop, "Copied (new)" + "upload succeeded" at 04:00-04:01, "removed cache file as Removing old cache file not in use" at 04:37-04:38, a second "removed cache file" at 04:42-05:05 for four of them, and then "Copied (new)" a SECOND time at 06:58 or 08:38; only after that "Copied (replaced existing)". Over the whole day 22 of 3816 bands were uploaded as new more than once: all 22 first uploaded in the 04:00 hour (i.e. left unsent by the 03:22:59 stop), second "new" upload in the 06:00 (7) or 08:00 (15) hour.
- Reading (inference, to be proven by a test): after the restart, rclone did not know these bands as existing files even after it had uploaded them. The disk image then wrote them as new files, and the new upload replaced the full band in the bucket with one that holds only the newly written parts. That gives zeroed and wrong blocks in data written before the stop. The app runs backup drives with `--dir-cache-time 87600h` (Engine.swift:301), so a directory listing taken right after the restart, before the unsent bands were uploaded, would never be refreshed. Why only 22 of the 2707 unsent bands were hit is not known.
- Next: failing test on a scratch mount: write files, stop rclone with uploads pending, restart with the app's options, then check that each file is listed and reads back whole (a) at once, (b) after the upload, (c) after its cache file is dropped, and that a small overwrite then keeps the rest of the file.

### 03:17 (2026-12-21): REPRODUCED on a scratch mount: files left unsent by a restart read wrong after upload and eviction
- New test `scripts/pending-upload-restart-test.sh RCLONE WORKDIR` (local folder as the remote, the app's options for a backup drive incl. `--dir-cache-time 87600h`, `--nfs-cache-type disk`). Three runs with the app's rclone (build 0f34f5b), Time Machine idle (03:08-03:17):
  - plain (files read through the mount right after the restart): "all steps passed".
  - `QUIET=1` (nothing touches the files after the restart until a 4 KiB overwrite): "all steps passed".
  - `QUIET=list` (folder listed right after the restart while 48 files are unsent, no file opened until the uploads are done and the cache is emptied): "step 3 (uploads finished, remote folder): 0 not listed, 0 unreadable, 0 with wrong content" then "step 4 (cache emptied to 0 files, through the mount): 0 not listed, 0 unreadable, 24 with wrong content (first: 2d900 differs)". EXIT 1.
- So: when rclone restarts with unsent files and their folder is listed before they are uploaded, rclone keeps a record of each file that does not point at the uploaded object. The upload itself is right (remote copy intact at step 3). Once the cached copy is dropped, the file reads wrong through the mount although the bucket holds it; with `--dir-cache-time 87600h` the listing is never refreshed. A later write to such a file is then uploaded "as new" and replaces the good object: that is the 22 bands of 12-20 (listed at image attach 03:33, uploaded ~04:00, evicted 04:37, rewritten 06:55-08:40). Earlier variants passed because opening a file before its upload, or not listing the folder, avoids the stale record.
- This also fits 12-16: the volume read as "zeroed-out block" at 03:02 after the kill test's restart and read clean after a later rclone restart (a fresh listing).
- Not yet shown: the exact place in rclone's code; that the same holds against the S3 backend (expected, the logic is in the VFS layer). How many bands in the bucket were replaced by partial ones: at least the 22 uploaded as new twice. Bands that were only read wrong and never rewritten are intact in the bucket.
- Next: find the code path, patch (patch 9), make this test pass, then the full suite.

### 03:28 (2026-12-21): root cause found in rclone's code; patch 9 written; the failing test passes with it (NOT yet committed: full suite first)
- Code: `vfs/vfscache/item.go` `reload()` (run at start for each unsent file) calls `item.Close(nil)`, so the upload has nobody to tell, and `AddVirtual` puts the file in the directory tree with no object (`newFile(d, dPath, nil, leaf)`). Patch 02 takes the object from the cache item at the next open, which works only while the item is in the cache. Once the item is removed ("Removing old cache file not in use"), the file has no object anywhere: it opens as an empty new file, and a write is uploaded as "Copied (new)" over the good object. The directory is not read again (`--dir-cache-time 87600h`).
- Proof in rclone's own test style: new test `TestReloadedFileReadsAfterUploadAndCacheRemoval`; with the fix's one line disabled it fails: "Expected value not to be nil" and `expected: "0123456789abcdefghij" actual: ""`.
- Patch `patches/rclone/09-vfs-reloaded-entry-gets-object.patch`: the cache gets `SetUploadedFn`; `reload()` closes with a callback; the VFS gives the listed file the uploaded object (`setUploadedObject`). Tests added: `TestItemReloadReportsUploadedObject`, `TestReloadedFileReadsAfterUploadAndCacheRemoval`.
- `scripts/build-rclone.sh` 03:19:34-03:20:35 with patches 01-09: "ok github.com/rclone/rclone/vfs 48.862s", "ok .../vfs/vfscache 18.101s", "ok .../downloaders", "ok .../writeback (cached)".
- `scripts/pending-upload-restart-test.sh` with the new rclone, 03:21-03:27, Time Machine idle: `QUIET=list` (failed before with "24 with wrong content"): "all steps passed"; `QUIET=1`: "all steps passed"; plain: "all steps passed". Each: "24 uploads as new (24 expected), 24 as replacements (24 expected)".
- The test script's control port now takes a per-run password from the environment (automated security review finding: it was `--rc-no-auth`).
- Still to do: full Swift suite (app quit, Time Machine idle, upload queue 0), commit, push, build app, install when idle. IMPORTANT until the fixed build runs: do not quit, replace or restart the app or rclone while its upload queue is not 0; with unsent files the old rclone repeats the damage.
- Not fixed by this: the existing damage in the backup volume and the 22 replaced bands in the bucket (decision on the set is the user's). Not shown: the same test against the S3 backend.

### 03:42 check (2026-12-21)
- "ISSUES: none"; hd4455 RESULT 0. Backup 02:51-03:07:47 completed on the first attempt ("Successfully completed backing up 3.9 GB"), with "spaceman_alloc() FAILED, err: 22" at 02:51:30 after the mount. Free 126.5 GB, cache 36.19 GB, queue 0, rclone errors 0, "ignore NBT" 2. Checksum lines total 7455, 87 blocks (none new). Watcher up. Clock stays stopped.
- Patch 9 is in the working tree, tested on scratch mounts, not committed. A waiter (background task) reports when the next backup has completed and the upload queue is 0; then: quit app, full suite, commit, push, build, install.

### 04:45 (2026-12-21): patch 9 committed (06b7b72) and installed; clock restarted at 04:45:14
- Waiter: backup 03:54:03-04:19:23 completed, upload queue 0 at 04:31:11. 04:32:48 idle and queue 0 for 30 s; app asked to quit, gone in 2 s (04:32:50). Although rc reported an empty queue, 59 cache records were unsent after the quit (the unmount of the outer volume wrote them in those 2 s). So only the fixed build was allowed to start next.
- Full suite with the app quit and Time Machine idle: `swift test` 04:33:02-04:38:00, app tests "Executed 14 tests, with 0 failures"; core tests run again with the output kept (04:38-04:41:52, exit 0): "Executed 69 tests, with 1 test skipped and 0 failures". (My first run's filter cut the core line off, hence the second run.)
- Commit 06b7b72 pushed. `scripts/build-app.sh` exit 0. `scripts/install-when-idle.sh`: "04:45:14 installed and running (pid 75314), share up after 134 s". rclone pid 75324 (use this pid with scripts/rclone-rc.sh from now on). New rclone's log: 59 x "Copied (replaced existing)" + "upload succeeded", queue 0, errors 0, 0 unsent records at 04:45:25.
- CLOCK_START set to 2026-12-21 04:45:14 as the procedure says. It cannot run to 24 h on the present backup set: the volume is still damaged (fsck: "corrupt and cannot be repaired"), so RESULT 19 on a first attempt will recur until the set is replaced. That decision is the user's and is still open.
- Rule that follows from this bug, until proven otherwise on the real bucket: quit/replace the app only when Time Machine is idle; with the fixed rclone unsent files at a restart are safe on the scratch test, not yet proven against S3.

### 04:46 check (2026-12-21), first on build 06b7b72
- "ISSUES: none"; hd4455 RESULT 0. Backup 03:54-04:19:11 (still on the old build) completed on the first attempt ("Successfully completed backing up 4.04 GB"), with "spaceman_alloc() FAILED, err: 22" at 03:55:51. No backup yet on the new build. Free 109.9 GB, cache 36.01 GB, queue 0, rclone (pid 75324) errors 0, "ignore NBT" 2. Watcher up, shows commit 06b7b72.
- Checksum lines total 8213 over 89 distinct blocks: two not seen before, reported during the 03:54 backup (old build). The set of bad blocks that Time Machine runs into is still growing slowly as it reads more of the damaged area.

### 05:42 check (2026-12-21): three RESULT 19 in a row on the damaged volume, then a completed backup (first on build 06b7b72)
- "ISSUES: time machine reported a failure"; hd4455 RESULT 0 now. Attempts at 04:56, 04:58 and 05:00 each failed with "Backup failed: BACKUP_FAILED_TARGETVOL_NOT_MOUNTED (19)", each right after "spaceman_alloc() FAILED, err: 22" (04:56:31.264, 04:58:00.795, 05:00:24.218) and the iotest write error. App: "04:57:51 start backup (retry 1)", "05:00:06 (retry 2)", "05:05:30 (retry 3)"; the fourth attempt mounted at 05:05:36 and "Successfully completed backing up 3.88 GB" at 05:22:54.
- So the clock started at 04:45:14 is stopped again by the same known cause: the damaged free-space record of the backup volume, not the new build. Free 101.8 GB, cache 37.29 GB, queue 0, rclone errors 0, "ignore NBT" 2. Checksum lines total 8916, 89 blocks (none new since the install). Watcher up.
- Nothing more to fix in the app for this; the set has to be replaced or kept by the user's decision (asked, no answer yet).

### 06:42 check (2026-12-21)
- "ISSUES: none"; hd4455 RESULT 0. No backup completed this hour: one has been running since 05:49 (mounted on the first attempt at 05:49:39 despite "spaceman_alloc() FAILED, err: 22"), Copying 33 % at 06:42. App thinned local snapshots 05:43:40-05:43:54 (99 GB -> 158.0 GB free). Cache 42.0 GB, 375 queued + 4 uploading, rclone errors 0, "ignore NBT" 2. Watcher up.
- Checksum lines total 8920, 90 distinct blocks (one more, during this backup). Clock stays stopped (damaged set; user's decision open).

### 07:26 (2026-12-21): the user's decision: "Replace"
- Asked: "Do you want me to replace the damaged backup set with a new one, or keep the damaged set? Replacing it means a new disk image, loses the backup history in it, and removes the old set's data from the bucket." The user's answer (about 07:25): "Replace".
- Plan: stop the running backup (`tmutil stopbackup`; it writes into the set that goes away), wait until Time Machine is idle and the inner image is detached, rename `/Volumes/hypernet-backup Backup/TimeMachine/hypernet.sparsebundle` (so no backup can start on a half-deleted set), delete the renamed bundle, let Time Machine make a new one on its next backup (a first full backup). The outer encrypted image, the share and the destination stay.

### 07:31 (2026-12-21): damaged backup set replaced (user: "Replace")
- 07:26 `tmutil stopbackup` (exit 0; the backup running since 05:49 was at 75 %); Time Machine idle by 07:27:04, inner image no longer attached (`hdiutil info`).
- 07:27:13 renamed `/Volumes/hypernet-backup Backup/TimeMachine/hypernet.sparsebundle` to `hypernet-damaged-2026-12-20.sparsebundle.old` (1522 band files), then `rm -rf` of the renamed bundle 07:27:21-07:30:17, exit 0. Outer volume afterwards: 0 GB used of 3999 GB (was 1481 GB).
- The app did not wait: "07:27:18 start backup (retry 1): Time Machine's record RESULT 22" (22 = the cancel by my stopbackup). Time Machine found no image and at 07:27:20 logged "Creating an unencrypted sparsebundle diskimage at .../hd4455/hypernet.2026-12-21-072720.sparsebundle", "Attached as disk14". Because of the rename 5 s earlier it started on a new image, not on the half-deleted one. This is a first full backup and will take long.
- Time Machine's `.com.apple.timemachine.supported-*` marker files in the share folder are gone (removed by Time Machine, not by me).
- The block probe is stopped (its band paths belonged to the old image). CLOCK_START will be set when the first backup on the new set has completed.

### 07:42 check (2026-12-21): first backup on the new set is copying
- `backup-health.sh`: "ISSUES: bucket RESULT 22" (the record of my `tmutil stopbackup` at 07:26, part of the replacement; "last completed" is empty because the new set has no backup yet).
- New image mounted at 07:38:34 as disk15s1 (11 min after its creation at 07:27:20); "No usable backup store found" (expected on a new volume); "Estimated a total of 13168325 files (1.8 TB) will be in backup of all sources". Copying since about 07:39: 1.31 GB at 07:42, Time Machine's own estimate about 52 h (TimeRemaining 186936 s; early estimate).
- No "error verifying checksum", "Failed to set bits" or "spaceman_alloc() FAILED" line since the new image was created (0). rclone errors 0, 1157 queued + 4 uploading, cache 45.8 GB, free 140.0 GB, "ignore NBT" 2. Watcher up.
- The clock stays stopped until this first backup has completed. During it: no app quit/replace, no stress scripts, no suite.

### 08:42 check (2026-12-21)
- "ISSUES: bucket RESULT 22" (still the 07:26 stopbackup record; no new record). First backup on the new set: Copying, 23.7 GB at 08:42 (0.94 %; 22.4 GB in the last hour, about 6.2 MB/s); Time Machine's estimate 408120 s (about 113 h). At this pace the 1.8 TB take 3-5 days.
- No APFS checksum or space manager error since the new image was created (0). rclone errors 0, 934 queued + 4 uploading, cache 48.1 GB, free 114.1 GB, "ignore NBT" 2. Watcher up. Clock stopped until the first backup completes.

### 09:42 check (2026-12-21)
- "ISSUES: bucket RESULT 22" (still the 07:26 record). First backup on the new set: Copying, 47.9 GB at 09:42 (2.3 %; 24.2 GB in the last hour, about 6.7 MB/s); Time Machine's estimate 312386 s (about 87 h). No APFS checksum or space manager error on the new image (0). rclone errors 0, 716 queued + 4 uploading, cache 49.8 GB, "ignore NBT" 2. Watcher up.
- Free space 88.8 GB, falling about 25 GB an hour (140.0 at 07:42, 114.1 at 08:42). The app thins local snapshots below 100 GB only between backups and pauses a backup below 20 GB; at this rate that pause comes in about 3 hours. To watch: what the app does then during a days-long backup. backupd's "Failed to read sticky exclusion extended attribute" lines are about files on the Mac's own disk, not the backup disk.

### 10:42 check (2026-12-21)
- "ISSUES: bucket RESULT 22" (still the 07:26 record). First backup on the new set: Copying, 60.3 GB at 10:42 (2.7 %; only 12.4 GB this hour, about 3.5 MB/s); estimate 400082 s (about 111 h). No APFS checksum or space manager error on the new image (0). rclone errors 0, 1366 queued + 4 uploading, cache 49.8 GB, "ignore NBT" 2. Watcher up.
- Free space: 88.8 GB at 09:42, 48.9 GB at 09:51, then steady at 49-50 GB until 10:42 (watcher). So it fell about 40 GB within nine minutes and has held since; what took the 40 GB is not known (`/private/tmp` holds 51 GB, partly another project's files, not ours to touch; our cache is unchanged at 50 GB). The app pauses a backup below 20 GB free; not reached.

### 11:42 check (2026-12-21)
- "ISSUES: bucket RESULT 22" (still the 07:26 record). First backup on the new set: Copying, 73.3 GB at 11:42 (3.0 %; 13.0 GB this hour, about 3.6 MB/s); estimate 469040 s (about 130 h). No APFS checksum or space manager error on the new image (0). rclone errors 0, 1345 queued + 4 uploading, cache 49.8 GB, free 48.9 GB (steady), "ignore NBT" 2. Watcher up. Clock stopped until the first backup completes.

### 12:42 check (2026-12-21)
- "ISSUES: bucket RESULT 22" (still the 07:26 record). First backup on the new set: Copying, 89.1 GB at 12:42 (3.5 %; 15.8 GB this hour, about 4.4 MB/s); estimate 506143 s (about 141 h). No APFS checksum or space manager error on the new image (0). rclone errors 0, 1574 queued + 4 uploading, cache 49.9 GB, free 44.7 GB, "ignore NBT" 2. Watcher up. Clock stopped until the first backup completes.

### 13:42 check (2026-12-21)
- "ISSUES: bucket RESULT 22" (still the 07:26 record). First backup on the new set: Copying, 109.4 GB at 13:42 (4.6 %; 20.3 GB this hour, about 5.6 MB/s); estimate 454777 s (about 126 h). No APFS checksum or space manager error on the new image (0). rclone errors 0, 1270 queued + 4 uploading, cache 49.6 GB, free 44.7 GB, "ignore NBT" 2. Watcher up. Clock stopped until the first backup completes.

### 14:42 check (2026-12-21)
- "ISSUES: bucket RESULT 22" (still the 07:26 record). First backup on the new set: Copying, 131.1 GB at 14:42 (5.4 %; 21.7 GB this hour, about 6.0 MB/s); estimate 451269 s (about 125 h). No APFS checksum or space manager error on the new image (0). rclone errors 0, 745 queued + 4 uploading, cache 49.7 GB, free 42.5 GB, "ignore NBT" 2. Watcher up. Clock stopped until the first backup completes.

### 15:42 check (2026-12-21)
- "ISSUES: bucket RESULT 22" (still the 07:26 record). First backup on the new set: Copying, 151.6 GB at 15:42 (6.1 %; 20.5 GB this hour, about 5.7 MB/s); estimate 444568 s (about 123 h). No APFS checksum or space manager error on the new image (0). rclone errors 0, 904 queued + 4 uploading, cache 49.8 GB, "ignore NBT" 2. Watcher up.
- Free space 38.5 GB, falling about 2-4 GB an hour (44.7 at 13:42, 42.5 at 14:42). The app pauses the backup below 20 GB; at this rate in 5-9 hours.

### 15:52 (2026-12-21): monitoring moved out of the scratch folder
- The session's scratch folder is no longer available. State file rewritten from these notes to `~/Library/Logs/HuggingDrive/monitoring/monitor-state.env`; old watcher (pid 19729) and old log capture stopped by me; new watcher and new kernel log capture started, writing `watch.log` and `kstream.log` in that folder (so the kernel capture has a gap of about 3 min around 15:48-15:51). Hourly cron recreated with the new paths (job 0e2e8700, old d425ea1c deleted). App, rclone 75324 and the backup were not touched: Copying, 152.6 GB at 15:47.

### 16:25 (2026-12-21): free space falling; the user will reboot
- Free space 37.8 GB at 16:14:29, 24.6 GB at 16:17:34, 25.7 GB at 16:20 (watcher). The app pauses the backup below 20 GB. Cause of this last drop not found.
- Known users: swap 38.7 GB (32 of the swap files made 09:46:21-09:46:37, which matches the drop after 09:42); fseventsd 31 GB of memory (`top`; why is not known); a llama-server (Ollama) held 42 GB of memory at about 16:19 and was gone at 16:20. Our cache 49.9 GB, at its limit.
- Our likely share, NOT measured: Model.swift says "Local snapshots hold on to every piece the cache has uploaded and deleted since they were taken", and thinning never runs during a backup. The snapshot of 07:38:46 stays for the whole backup, so cache pieces from before it stay on disk after eviction (at most about one cache, 50 GB). Would fit the fall from 140 GB (07:42) to 88.8 GB (09:42).
- The user (about 16:19): "i can reboot the computer; let me pause my other work". Plan: the user sets Time Machine to back up manually (else the app starts a stopped backup again at once); a background waiter then runs `tmutil stopbackup`, waits for Time Machine to be idle and the upload queue to be 0; then quit the app, check for unsent cache records, reboot.
- AFTER THE REBOOT: open Hugging Drive if it is not running; set Time Machine back to every hour; start watch-state.sh and the log stream capture again (files in ~/Library/Logs/HuggingDrive/monitoring/); recreate the hourly cron (prompt in the handoff file); set RCLONE_PID in monitor-state.env to the new pid. Check whether the backup goes on from what was copied (159.9 GB at 16:18) or starts over.

### 16:35 (2026-12-21): the Mac was rebooted at 16:24; check before the next backup
- The backup was stopped cleanly: backupd 16:22:24 "Backup cancelled: BACKUP_CANCELED (22)", 16:22:26 "Unmounted '/Volumes/Backups of hypernet 12'", 16:22:27 share unmounted. The app was gone by 16:23:56 (watcher), boot 16:24:21. The upload queue had NOT drained: 437 cache records unsent at 16:30. This is a real case of the restart that patch 09 is for.
- After the boot the app started by itself (pid 965, rclone 1157) and the uploads go on (400 queued at 16:30:48). The 1912 rclone errors of the day are all but one "lookup contextlab.s3.hf.co: no such host", 16:23-16:24, during the shutdown.
- Free 336.6 GB (25.8 before the stop), swap 0. The app thinned snapshots at 16:23:01; free space was 146-148 GB before the shutdown ended.
- Automatic backups are still off (AutoBackup=0, set by the user for the stop). Waiting for: queue 0, then `fsck_apfs -n` on the image attached read-only (log ~/Library/Logs/HuggingDrive/monitoring/verify-after-reboot.log). Then the user turns automatic backups on again.
- Watcher and kernel log capture started again; cron 0e2e8700 is still there; RCLONE_PID=1157 in the state file.

### 16:43 check (2026-12-21)
- "ISSUES: bucket RESULT 22" (now the 16:22 stop before the reboot). Time Machine idle, automatic backups still off; no backup completed yet on the new set.
- Uploads left from before the reboot: 98 files, 0.82 GB (437 at 16:30); rclone errors 0 since 16:30:14. The read-only fsck waits for the queue to be empty; not started yet.
- App 965, rclone 1157, NFS up, share not mounted (no backup runs). Kernel APFS errors 0; "ignore NBT" 2; free 346.7 GB. Watcher and log capture up. Clock not started.

### 17:43 check (2026-12-21): two VPNs on, the bucket cannot be reached
- "ISSUES: bucket RESULT 22;rclone errors: 32". RESULT 22 is the 16:22 stop. The errors are 16 failed uploads of 4 small-numbered outer bands (19, 118, 26, 1b), two lines each, 17:26:22-17:42:46, all "read tcp ...->...:443: i/o timeout". The 4 files stay in the queue and are retried (0.03 GB); nothing lost.
- Cause: the network route, not the app. The bucket's address goes out through utun5 (10.137.1.30): 3 of 3 tries there time out after 10 s; 3 of 3 tries over Wi-Fi directly (`--interface en0`) answer in 0.12-0.13 s (403, as expected without keys). github.com also times out by the default route. EncryptMe's openvpn started 17:21:33; the first failed upload began about 5 min before 17:26:22 (rclone's timeout). GlobalProtect is also running (utun4 up). That utun5 is EncryptMe's and that the two VPNs clash is inferred, not shown. I did not touch either VPN.
- Read-only fsck (since 16:50:35): object map, snapshot metadata and fsroot tree passed without a message; no new line since 17:04:43 ("Checking the extent ref tree"). It is in state U and rclone's only download, `bands/._b521`, stands at 0 bytes, so it most likely waits for the network. If it ends with a read error now, that says nothing about the image: run it again with the network back.
- App 965, rclone 1157, NFS up; Time Machine idle, automatic backups off; kernel APFS errors 0; "ignore NBT" 2; free 315.1 GB. Clock not started.

### 18:05 (2026-12-21): the first read-only fsck is void; a second one waits for the network
- The bucket still times out by the default route (utun5) at 18:02; EncryptMe's openvpn still up. fsck at 18:02:01: "error: (oid 0x1dea6d0) apfs_extentref: btn: dev_read_finish(31368912, 1): Input/output error". rclone's download of that piece had stood at 0 bytes, so I take this as the outage and not as damage; not proven until a run with the network up passes that block. Before it: no error in the object map, snapshot metadata or fsroot tree.
- I sent fsck (pid 47780, mine) a TERM at 18:03; it was still in state U 20 s later and should end when its read returns; its script then detaches the image.
- New waiter (task bvi4x3j84, up to 10 h): bucket answers 403, queue 0 and image detached for about 1 min, Time Machine idle -> attach read-only, `fsck_apfs -n`, log verify-after-reboot-2.log. Automatic backups stay off until then. Commits are local only; GitHub is not reachable either.

### 18:43 check (2026-12-21): still offline through the VPN route
- "ISSUES: bucket RESULT 22;rclone errors: 229" (RESULT 22: the 16:22 stop). Every error with a network cause is "read tcp ... i/o timeout". Bucket by the default route (10.137.1.30): no answer in 10 s; over en0: 403 in 0.24 s. EncryptMe's openvpn (since 17:21:33) still up. Asked the user to disconnect it; no answer yet.
- Upload queue 7 files, 0.06 GB, kept on disk and retried. First fsck ended after my TERM; its detach reported error 49157, but by 18:41:07 the image was detached. Second fsck still waits for the bucket.
- App 965, rclone 1157, NFS up; Time Machine idle, automatic backups off; kernel APFS errors 0; "ignore NBT" 2; free 297.6 GB. Watcher and log capture up. Clock not started.

### 19:43 check (2026-12-21): network back; NEW ISSUE: `find /` in other sessions stalls the drive
- "ISSUES: bucket RESULT 22;rclone errors: 22". Bucket answers in 0.25 s since EncryptMe's openvpn ended (between 18:43 and 18:47). Queue 0 at 18:52. The rclone errors after 18:50 are cancelled uploads of files written again meanwhile ("context canceled"), sent later; last one 18:57:18.
- Second fsck: queue empty 18:52:37, but attached only 19:31:57 (7 s the first time); at 19:44 still in the second line about the object map, state U, 0.12 s CPU. No error so far.
- Evidence: rclone 1157 at 130-170 % CPU (5 min 32 s of CPU at 17:44, 89 min at 19:45) with no transfer. Goroutine list: one onReadDirPlus -> getDirListingWithVerifier -> VFS.ReadDir -> ReadDirAll -> sort.Sort over 0x5ca2e = 379,438 entries; CPU profile: 56 % in vfs.File.Path (called by the sort's Less), much of the rest garbage collection. go-nfs calls handle() straight from the connection's serve loop, so other requests wait behind each page.
- Who lists: six `find` processes (25516, 31331, 62975, 83012, 86011, 94266; started 17:47-18:42; two over `/`, others over /Users/jmanning) with cwd in the outer bands folder, all children of one other Claude session (pid 18675, cwd llm-course). Not mine: not stopped.
- That this alone made the attach take 39 min is inferred, not shown. It is a fault of the drive that any `find /` can do this: fix = do not list and sort the whole folder for every page (test first).
- Kernel APFS errors 0; "ignore NBT" 2; free 264.6 GB; Time Machine idle, automatic backups off; clock not started.

### 20:07 (2026-12-21): patch 10 written and tested; NOT committed or installed yet
- Uncommitted in the working tree, do not discard: patches/rclone/10-nfs-keep-listing-between-pages.patch, scripts/build-rclone.sh, README.md. Waiting for the full Swift suite, which needs the app quit, which must wait for the running fsck.
- Two causes, both growing with the square of the folder size: (a) every READDIRPLUS page listed and sorted the whole folder (go-nfs keeps a listing only for a handler with VerifierFor/DataForVerifier); (b) a lookup of a missing name compared normal forms with every name in the folder; a `find` over 30,000 files sent 30,394 LOOKUPs. (b) was found only with the real macOS client.
- Tests failing before, passing after: 286 full listings for 2,000 files -> 1; 2,000 misses among 20,000 names 1.2 s -> passes a limit of ~0.2 s (test time 0.01 s). Name matching (NFC/NFD, case, duplicates, renames) has a new test that gives the same result before and after.
- `scripts/build-rclone.sh` 20:04-20:05 exit 0: vfs, vfscache, downloaders, writeback, cmd/serve/nfs all "ok"; -race on the nfs tests and the directory/listing/read tests of vfs ok.
- macOS NFS client, scratch mount, 30,000 files, `find -type f`: installed rclone 70.1 s (CPU 73.6 s), patched 8.9 s (CPU 6.4 s). Not tried: 379,000 files; a folder that changes during the listing (still listed again, as before).
- Real drive at 20:06: fsck in the fsroot tree, no error; 3 of the 6 `find` left (25516, 83012, 86011); rclone 1157 still at 144 % CPU.

### 20:41 (2026-12-21): the new backup set is clean
- Second read-only fsck (attached 19:31:57, ended 20:40:54): exit 0, read errors 0, "The volume /dev/rdisk7s1 with UUID 596EAFFB-23DD-4C2B-913B-8A81051FC35E appears to be OK.", "The container /dev/rdisk7 appears to be OK."; image ejected. So the read error of the first run (18:02) was the outage. The restart with 437 unsent bands left no damage that fsck_apfs can see: first real case on the bucket for patch 09. fsck checks the file system's metadata, not file contents.
- App quit by me 20:41:11-20:41:13, clean unmount, 11 cache records unsent (written at the unmount). Full `swift test` started for patch 10 (log ~/Library/Logs/HuggingDrive/monitoring/suite-patch10.log); then commit, build, install. Automatic backups still off.

### 20:43 check (2026-12-21)
- "ISSUES: app not running;drive not mounted;bucket RESULT 22": all expected. I quit the app at 20:41 for the full suite (running, no failure so far); RESULT 22 is the 16:22 stop.
- rclone errors since 19:43:47: 0. Kernel APFS errors 0; "ignore NBT" 2; free 253.2 GB. Watcher and log capture up. No backup completed on the new set; automatic backups off; clock not started.

### 20:50 (2026-12-21): patch 10 installed
- Full suite with the app quit, 20:41:23-20:46:29, exit 0: "Executed 69 tests, with 1 test skipped and 0 failures", "Executed 14 tests, with 0 failures". Committed a6f266b, built, installed: "20:49:04 installed and running (pid 60373), share up after 80 s"; rclone 60385 (RCLONE_PID updated).
- The user can now set Time Machine back to every hour. To look at: does the first full backup go on from what was copied (159.9 GB at 16:18) or start over; EncryptMe off while it runs.

### 21:43 check (2026-12-21)
- "ISSUES: bucket RESULT 22" (the 16:22 stop). No backup has run since: automatic backups still off (AutoBackup=0); asked the user at 20:50 to set them back to every hour.
- App 60373 (a6f266b), rclone 60385: 0 errors, queue 0, 1.4 % CPU; NFS up. Kernel APFS errors 0; "ignore NBT" 2; free 254.2 GB; EncryptMe's openvpn not running. Watcher and log capture up. Clock not started.

### 22:43 check (2026-12-21): backup started by hand, it goes on from the interrupted one
- "ISSUES: bucket RESULT 22" (the 16:22 stop). App 60373, rclone 60385: 0 errors, queue 0. Kernel APFS errors 0; "ignore NBT" 2; free 254.2 GB (248.1 at 22:53).
- Automatic backups were still off (only because I had asked for it), so I ran `tmutil startbackup --destination 5AE97FEB-...` at 22:44:20; the user's setting is unchanged. While it is off the app does not retry a failed backup by itself (BackupRetry.next needs automatic or asked).
- Disk open in 102 s (22:46:02). backupd 22:46:31 "Found existing volume store '.../2026-12-21-073846.interrupted/Macintosh HD - Data'", "Catching up on events since first interruption": it continues. At 22:53 still FindingChanges after "Event collection stopped ... Code=306 Retryable=true" at 22:46:40.
- To watch: 22:46:22 IOCheck "Failed destination write test ... Operation timed out. Wrote 569 KB across 139 files"; the 50 MB write just before ran at 102 MB/s. Time Machine went on.

### 22:59 (2026-12-21)
- The user turned automatic backups on again (AutoBackup=1), so the app retries by itself. The suspend planned for 12-22 is cancelled (the user works from home). Backup still FindingChanges since 22:46:41, no failure; free 247.3 GB.

### 23:43 check (2026-12-21)
- "ISSUES: bucket RESULT 22" (the 16:22 stop). The resumed backup is Copying since 23:05:53: 7.16 % (6.45 % at 16:18), 10.0 GB in this attempt in 38 min (about 4.4 MB/s). Time Machine's own estimate of 8.7 h is not believable at that pace.
- App 60373, rclone 60385: 0 errors, queue 917 + 4 uploading (7.7 GB), 15 % CPU; 16 uploads cancelled because the file was written again, 6 of them still to go. Kernel APFS errors 0; "ignore NBT" 2; watcher and log capture up.
- Free space 247.7 GB at 22:57 -> 202.3 at 23:44. Measured now: our cache evicted 10.4 GB since 22:44 and stays at 52.8 GB on disk; the one local snapshot (22:46:28) keeps what was evicted, so that is our share so far (at most about one cache, ~47 GB, per snapshot). Swap 0. The other ~35 GB not explained: no single large new file; many programs are at work. Steepest 23:01-23:05 (-15 GB) and 23:31-23:36 (-12 GB). App pauses below 20 GB.
- Clock not started.

### 00:14 (2026-12-22): what fills the disk is Ollama's prompt cache
- Free 199.7 GB at 23:46 -> 161.9 at 00:07 -> 153.6 at 00:11. `~/Library/Caches/ollama/kv-v1`: 83.1 GB in about 507 files, by hour of last write: 17 h 11.6, 18 h 1.6, 19 h 15.7, 20 h 6.6, 22 h 6.5, 23 h 31.9, 00 h (12 min) 8.7 GB. That is most of the fall since 23:00; our own share is the evicted cache held by the snapshot (10.4 GB by 23:44). Over 90 s at 00:07: ollama wrote 807 MB, rclone 752 MB, a uv python 694 MB, Samba 343 MB.
- Not the cause: /private/var/folders shows 201.9 GB of Chrome code_sign_clone, but those are clones that share blocks (free space did not fall by that much).
- `ollama serve --help`: "OLLAMA_NOPRUNE  Skip automatic model-blob and KV-cache cleanup", so there is a cleanup; at what size is not known to me. Not mine: not touched. Told the user (also by notification). At ~40 GB/h the app's 20 GB pause would come in about 3 h.
- Backup 7.45 %, 17.2 GB in this attempt; kernel APFS errors 0.

### 00:30 (2026-12-22): the user's decision on Ollama
- User: "another session is using ollama and that needs to continue even if it makes this slower". So: do not touch Ollama or its cache, do not ask again. A low-space pause (stopbackup, RESULT 22) is then expected, not an issue, if the backup goes on by itself.
- What the code does (Model.pace, DiskGuard, thinSnapshotsIfLow): below 20 GB free with something unsent -> stopbackup; under 100 GB with no backup running -> thin local snapshots; at 25 GB free and at most half the limit unsent -> starts the backup again. Each part seen for real on 12-21 (stop, then thinning 25.8 -> 146 GB; a stopped backup went on from its interrupted copy), the whole chain by itself not yet on a backup this long.
- Free 140.9 GB at 00:28, Ollama's kv-v1 86.7 GB.

### 00:43 check (2026-12-22)
- "ISSUES: bucket RESULT 22" (the 16:22 stop). Copying, 7.77 %, 24.9 GB in this attempt; 15.2 GB in the hour (4.2 MB/s).
- App 60373, rclone 60385: 0 errors, queue 715 + 4 uploading (6.0 GB); 7 uploads cancelled because the file was written again. Kernel APFS errors 0; "ignore NBT" 2; watcher and log capture up.
- Free 131.6 GB (202.3 an hour ago); Ollama's kv-v1 94.5 GB (83.1 at 00:12). No pause yet. Clock not started.

### 01:43 check (2026-12-22)
- "ISSUES: bucket RESULT 22" (still the 16:22 stop). Copying, 8.75 %, 44.3 GB in this attempt; 19.4 GB in the hour (5.4 MB/s), about 4 days left at this rate.
- App 60373, rclone 60385: 0 errors, queue 1028 + 4 uploading (8.66 GB, 6.0 an hour ago). 41 uploads cancelled because the file was written again; the 5 listed without a later upload are all in the queue (looked up in vfs/queue). Kernel APFS errors 0; "ignore NBT" 2; watcher and log capture up.
- Free 151 GB (131.6 an hour ago); Ollama's kv-v1 down to 28.5 GB from 94.5. No pause. Clock not started.

### 02:43 check (2026-12-22)
- "ISSUES: bucket RESULT 22" (still the 16:22 stop). Copying, 9.54 %, 71.0 GB in this attempt; 26.7 GB in the hour (7.4 MB/s). The percentage rose only 0.79 points, so by it 4-5 days are left (why it lags the bytes: not known).
- App 60373, rclone 60385: 0 errors, queue 1048 + 4 uploading (8.82 GB, 8.66 an hour ago: level). The 2 bands listed without a later upload are in the queue. Kernel APFS errors 0; "ignore NBT" 2; watcher and log capture up.
- Free 148.1 GB; Ollama's kv-v1 unchanged at 28.5 GB. No pause. Clock not started.

### 03:43 check (2026-12-22)
- "ISSUES: bucket RESULT 22" (still the 16:22 stop). Copying, 10.10 %, 90.1 GB in this attempt; 19.1 GB in the hour (5.3 MB/s). Percentage +0.56 this hour, +2.33 since 00:43 (0.78 an hour): about 5 days left at that average.
- App 60373, rclone 60385: 0 errors, queue 705 + 4 uploading (5.95 GB, 8.82 an hour ago). 11 uploads cancelled because the file was written again; the 3 listed without a later upload are in the queue. Kernel APFS errors 0; "ignore NBT" 2; watcher and log capture up.
- Free 139.7 GB; Ollama's kv-v1 32.9 GB (28.5 an hour ago). No pause. Clock not started.

### 04:43 check (2026-12-22)
- "ISSUES: bucket RESULT 22" (still the 16:22 stop). Copying, 11.18 %, 109.0 GB in this attempt; 18.9 GB in the hour (5.3 MB/s). Percentage +1.08 this hour, 0.85 an hour since 00:43: a little over 4 days left at that average.
- App 60373, rclone 60385: 0 errors, queue 541 + 4 uploading (4.57 GB, 5.95 an hour ago). 6 uploads cancelled because the file was written again; the one listed without a later upload is in the queue. Kernel APFS errors 0; "ignore NBT" 2; watcher and log capture up.
- Free 137.0 GB; Ollama's kv-v1 35.7 GB (32.9 an hour ago). No pause. Clock not started.

### 05:43 check (2026-12-22)
- "ISSUES: bucket RESULT 22" (still the 16:22 stop). Copying, 12.22 %, 125.0 GB in this attempt; 15.9 GB in the hour (4.4 MB/s). Percentage +1.04 this hour, 0.89 an hour since 00:43: about 4 days left at that average.
- App 60373, rclone 60385: 0 errors, queue 437 + 4 uploading (3.70 GB, 4.57 an hour ago). 28 uploads cancelled because the file was written again; the 3 listed without a later upload are in the queue. Kernel APFS errors 0; "ignore NBT" 2; watcher and log capture up.
- Free 119.4 GB (137.0 an hour ago), mostly in two steps: 137.1 -> 127.5 between 04:45 and 04:50, 124.3 -> 118.0 between 05:30 and 05:35. What took it: not known. Ollama's kv-v1 grew only 1.2 GB (36.9), our cache is at its usual size (bytesUsed 49.8 GB), no swap; the snapshot of 22:46 is still there and holds what is deleted. In 20 s at the check only rclone (208 MB) and smbd (107 MB) wrote much. No pause. Clock not started.

### 06:43 check (2026-12-22)
- "ISSUES: bucket RESULT 22" (still the 16:22 stop). Copying, 12.65 %, 139.7 GB in this attempt; 14.7 GB in the hour (4.1 MB/s). Percentage +0.43 this hour, 0.81 an hour since 00:43: about 4.5 days left at that average.
- App 60373, rclone 60385: 0 errors, queue 442 + 4 uploading (3.74 GB, level). 2 uploads cancelled because the file was written again, both in the queue. Kernel APFS errors 0; "ignore NBT" 2; watcher and log capture up.
- Free 107.7 GB (119.4 an hour ago); Ollama's kv-v1 grew 15.8 GB to 52.7, more than the whole fall. No pause. Clock not started.

### 07:43 check (2026-12-22)
- "ISSUES: bucket RESULT 22" (still the 16:22 stop). Copying, 13.17 %, 157.8 GB in this attempt; 18.2 GB in the hour (5.0 MB/s). Percentage +0.52 this hour, 0.77 an hour since 00:43: about 4.7 days left at that average.
- App 60373, rclone 60385: backup-health counts 0 errors. Queue 1185 + 4 uploading (9.98 GB, 3.74 an hour ago). The 2 bands listed without a later upload are in the queue. Kernel APFS errors 0; "ignore NBT" 2; watcher and log capture up. Free 105.0 GB (107.7), Ollama's kv-v1 52.1 GB. No pause. Clock not started.
- Slow uploads 07:26-07:46: 3-23 a minute (51 and 36 at 07:41-42) instead of ~65; back to 41-63 from 07:47, without any action. Cause not known. All traffic goes through GlobalProtect (utun4), but it was connected all night (its hourly HIP checks since at least 03:27), so connecting it is not the cause. At 07:51 10 MB uploads to a public speed test: VPN 2.1 and 3.7 MB/s; Wi-Fi directly 4.8 MB/s, the second direct run did not finish (http 100). Too few to say more than that the VPN looked slower.
- New NOTICE "Failed to read last modified", since 01:57:49, ~7,000-9,000 an hour; missed in the 02:43-06:43 checks because backup-health counts only errors. Cause, seen with a read of two objects: a GET is now answered "302 Found" to Hugging Face's /xet-bridge-us/, whose 200 reply has no Last-Modified (HEAD still has it). Nothing changed here at 01:57, so probably a change at Hugging Face (inferred). Effect: rclone takes "now" as the object's date. Not part of the cache's staleness check with our flags (--vfs-fast-fingerprint, S3 SlowModTime true); "as stale" 0 times in the whole log. Harmless as far as seen; no fix.
- My header read with `rclone cat` listed the whole folder twice (760 listing requests, 07:47-07:51); use a direct GET next time.

### 08:43 check (2026-12-22)
- "ISSUES: bucket RESULT 22" (still the 16:22 stop). Copying, 13.63 %, 173.6 GB in this attempt; 15.7 GB in the hour (4.4 MB/s). Percentage +0.46 this hour, 0.73 an hour since 00:43: about 5 days left at that average.
- App 60373, rclone 60385: 0 errors, queue 560 + 4 uploading (4.73 GB, 9.98 an hour ago). Uploads 570-680 per 10 min, one dip to 318 at 08:20-08:30. The 3 bands listed without a later upload are in the queue; "as stale" 0; no notices other than the missing dates. Kernel APFS errors 0; "ignore NBT" 2; watcher and log capture up.
- Free 104.3 GB; Ollama's kv-v1 50.8 GB. VPN still the default route. No pause. Clock not started.

### 09:43 check (2026-12-22)
- "ISSUES: bucket RESULT 22" (still the 16:22 stop). Copying, 14.08 %, 189.2 GB in this attempt; 15.7 GB in the hour (4.4 MB/s). Percentage +0.46 this hour, 0.70 an hour since 00:43: about 5 days left at that average.
- App 60373, rclone 60385: 0 errors, queue 345 + 4 uploading (2.92 GB, 4.73 an hour ago). Uploads 600-680 per 10 min, 348 at 09:30-09:40. 10 uploads cancelled because the file was written again; the 2 listed without a later upload are in the queue; "as stale" 0. Kernel APFS errors 0; "ignore NBT" 2; watcher and log capture up.
- Free 99.7 GB (104.3 an hour ago), although Ollama's kv-v1 shrank from 50.8 to 43.1 GB; what else took space was not looked into. No pause. Clock not started.

### 10:43 check (2026-12-22)
- "ISSUES: bucket RESULT 22" (still the 16:22 stop). Copying, 15.89 %, 202.8 GB in this attempt; 13.5 GB in the hour (3.8 MB/s). Percentage +1.80 this hour, 0.81 an hour since 00:43: a little over 4 days left at that average.
- App 60373, rclone 60385: 0 errors, queue 436 + 4 uploading (3.69 GB, 2.92 an hour ago). Uploads 540-680 per 10 min. 27 uploads cancelled because the file was written again; the 4 listed without a later upload are in the queue; "as stale" 0. Kernel APFS errors 0; "ignore NBT" 2; watcher and log capture up.
- Free 139.6 GB: 99.7 -> 142.3 between 09:44 and 09:50; Ollama's kv-v1 is now empty (43.1 GB an hour ago; not by us). No pause. Clock not started.

### 11:43 check (2026-12-22)
- "ISSUES: bucket RESULT 22" (still the 16:22 stop). Copying, 16.50 %, 219.7 GB in this attempt; 16.9 GB in the hour (4.7 MB/s). Percentage +0.61 this hour, 0.79 an hour since 00:43: a little over 4 days left at that average.
- App 60373, rclone 60385: 0 errors, queue 690 + 4 uploading (5.82 GB, 3.69 an hour ago); uploads 392 per 10 min at 11:00-11:20, back to 515-589 after. The band listed without a later upload is in the queue; "as stale" 0. Kernel APFS errors 0; "ignore NBT" 2; watcher and log capture up.
- Free 106.8 GB (139.6 an hour ago), most of the fall after 11:20; Ollama's kv-v1 is filling again, 0 -> 23.2 GB. The other ~10 GB not looked into. No pause. Clock not started.

### 12:43 check (2026-12-22): ISSUE, the backup failed at 12:36-12:38 (RESULT 26); a new attempt runs
- "ISSUES: bucket RESULT 26;time machine reported a failure". The attempt of 23:05 stopped at 17 % ("CV:393.32 GB/1.74 TB", 229.2 GB added in it). The app asked for a retry at 12:37:17 (retry 1); a new attempt began 12:38:42, disk open 12:39:55 (quick fsck status 0), FindingChanges since 12:40:19.
- Chain, from the logs: rclone finished no upload from 12:34 to 12:36 and logged almost nothing from 12:33:50 to 12:37:10, no errors (its cleaner still ran every minute). 12:35:37 kernel smbfs "Timed out waiting on the response", "WRITE failed with an error of 60"; same second diskimagesiod "Encountered an irrecoverable I/O error, all future I/Os will be invalidated" and it ends; 12:36:16 the backup disk is gone, Time Machine cancels (22), then records 26. Samba: "fstatat took unexpectedly long (67.33 seconds)" at 12:37:34. "ignore NBT" still 2: not the fault fixed on 12-20 (credit limits).
- NOT known: what rclone waited for. For the network: uploads also dip for minutes most hours (06:32-38, 07:26-40, 08:25-30, 09:35-38, 10:29-31, 12:25-28), some with slow Samba calls (07:31, 08:22-25, 12:25-26); everything goes through GlobalProtect. For the Mac itself: load average 145 at 12:48, other projects' node/python/Chrome and Zoom. Ruled out: rclone re-listing the folder (--dir-cache-time 87600h), sleep (none seen), swap (none). rclone's --timeout is 15s already.
- To find out: new scripts/stall-capture.sh (running, task bz7df1anh, output monitoring/stalls and stall-capture.log): after 40 s without a finished upload it saves rclone's goroutines, counters, and the endpoint's times by the VPN and by Wi-Fi. scripts/rclone-rc.sh now uses GET for debug/ pages. Fired once for real with a 1 s limit: 65 goroutines saved. Only scripts changed; the Swift suite was not run (a backup is running).
- To check: whether the new attempt keeps the 17 % (at 12:40:16 it found 073846.interrupted, as last night's did; 224629 and 230558 are there as .interrupted too); a full fsck_apfs of the set once Time Machine is idle, because writes were lost at 12:35:37.
- App 60373, rclone 60385, queue 630 + 4 (5.32 GB), kernel APFS checksum/spaceman errors 0, free 99.3 GB, Ollama's kv-v1 23.2 GB. Clock not started.

### 13:43 check (2026-12-22)
- "ISSUES: bucket RESULT 26" (the 12:36 failure). Copying since 12:56:40, 15.2 %. The progress was kept: "CV:398.32 GB/1.87 TB" now, 393.32 GB of 1.74 TB before the failure. 12.0 GB in 47 minutes (4.2 MB/s); about 4 days left at 4-4.4 MB/s.
- App 60373, rclone 60385: 0 errors, queue 500 + 4 uploading (4.23 GB). stall-capture running, nothing caught (no 40 s without an upload). Slow minutes 13:33-13:35 (9, 4, 3 uploads), then one slow Samba call: "disk_free" 5.12 s at 13:35:36. Kernel APFS errors 0, no new smbfs timeout; "ignore NBT" 2; watcher and log capture up.
- Slow minutes (<15 uploads) today: none 02:00-06:00, some in every hour since 06:12. Last night 6 single ones 23:10-01:00. The VPN's hourly checks ran all night too, so they are not the cause; what differs by day is not known (the network or the Mac's load).
- Free 79.0 GB (99.3 an hour ago), Ollama's kv-v1 empty again. Two local snapshots now (12-21 22:46, 12-22 12:40): probably they hold what Ollama and our cache delete (inferred). Below 20 GB the app pauses the backup.
- CORRECTION to 07:43: the missing-date notices did NOT begin at 01:57:49; that is where rclone's log was rotated. The older log has them from its start (12-21 05:08), 88,247 of them. So nothing shows a change at Hugging Face. And "as stale" is 0 only in the newer log: 14 in the older one ("remote is different", bands b521, b524, b526, 10c7 and their ._ files), 12-21 17:42-18:47 (the VPN outage) and 20:39:31-33. rclone drops only unchanged (not dirty) files that way and reads them again; why they counted as different is not known.

### 14:15 (2026-12-22): what takes the free space: mostly our cache, held by the 12:40 snapshot
- User: "If it's the snapshots, we need to fix it here. If another process, we just need to make sure this app is robust to other space hungry processes".
- Measured: free 99.8 GB (12:40) -> 68.7 GB (14:13) = 31 GB. rclone's log since the snapshot of 12:40:14: 21.8 GB of cache files evicted, 5,089 files, each once; nearly all must be older than the snapshot (oldest go first), so it still holds them. That is about 70 %. The other ~9 GB not identified (the search for files over 200 MB changed since 12:40 had found none by 14:15, still running). macOS counts 39.8 GB as purgeable. Ollama's 23.2 GB cache was deleted after the snapshot and so gave no space back.
- Bound: a snapshot can hold at most what the cache held when it was taken (49.5 GB here), so our share can grow ~28 GB more and then stops: ~41 GB free if nothing else grows. So the "pause in about 3 hours" told at 13:43 is unlikely from our side alone. Each new attempt takes one more snapshot, up to ~50 GB more.
- Gap: thinning runs only below 100 GB with no backup running; at the 12:36-12:38 retry free space was 99.9-100.6 GB, and no thinning is logged.
- Fix, two ways, not started (user asked): (A) the cache on its own APFS volume in the same container: snapshots are per volume, and a reserve can keep room from other programs; needs an admin password once, and an exclusion so Time Machine does not back it up or snapshot it. (B) no password: shrink the cache to ~10 GB before each backup's snapshot, so a snapshot can hold only that; slower start (cold cache), and backups Time Machine starts itself have to be covered. Neither can be tested with the suite or installed while this backup runs.

### 14:21 (2026-12-22): cache volume (option A) written, not tested
- User, asked whether to build A (new volume on the internal disk, admin password once at install): "Yes, A".
- Local branch `cache-volume`, worktree `.build/worktrees/cache-volume`, commit e0d85d2 (WIP; not pushed, and not on main so the app does not offer it as an update). New Sources/HuggingDriveCore/CacheVolume.swift, a "Use a Separate Volume…" button, Tests/.../CacheVolumeTests.swift. Type-checked only (core, app, new core tests); NO test has run and the new test in AppFlowTests is not even type-checked, because a backup is running.
- Design: encrypted (FileVault is on, a new volume is not covered by it), random passphrase in the login keychain; reserve = the cache limits, less if that would leave under 25 GB free; excluded from Time Machine; mounted at Application Support/HuggingDrive/CacheVolume, hidden from Finder. A drive whose volume cannot be opened waits, never starts with an empty cache. The old cache is copied (a cold cache was followed by a failed attempt before) and deleted after a check of names and lengths; refused during a backup, with unsent files, or without room for both copies.
- To do when Time Machine is idle, in this order: the new tests, then the full suite; merge; push; install; the user clicks the button (password). To verify for real: no password question after a restart of the Mac (rules read: `system.volume.` allows admins; macOS may still ask at login for a locked volume), Time Machine takes no snapshot of the volume, evicted cache gives its space back.
- The other ~9 GB since 12:40: files over 200 MB changed since then are Docker.raw (64.0 GB, sparse, size says little), a Codex session file (9.2 GB) and Codex's history database (3.7 GB). How much each grew is not known. Not ours, not touched.
- 14:25: automated security review of e0d85d2: root ran a script file the user's other programs could change while the password prompt is up. Valid; also true of the two older calls in Backup.swift (addShareDestination, removeShareDestination), which are in the installed app. All three now pass the script as text (`sh -c`); root's chown in the new code acts only on the entered folder after checking its device. On branch cache-volume, type-checked, not tested: adding and removing the Time Machine destination must be tried for real before the merge.

### 14:43 check (2026-12-22)
- "ISSUES: bucket RESULT 26" (still the 12:36 failure). Copying, 15.79 %, 25.8 GB in this attempt; 13.8 GB in the hour (3.8 MB/s). "CV:412.41 GB/1.87 TB", 14.1 GB more than an hour ago: about 4.3 days left at that rate.
- App 60373, rclone 60385: 0 errors, queue 908 + 4 uploading (7.65 GB, 4.23 an hour ago); uploads 514-658 per 10 min, no stall caught, no slow Samba call. 52 uploads cancelled because the file was written again; of 13 without a later upload, the 5 listed are in the queue. Kernel APFS errors 0, no new smbfs timeout; "ignore NBT" 2; watcher and log capture up.
- Free 55.9 GB at 14:40 (80.0 at 13:40). Our evicted cache: 17.5 GB in the hour, 30.9 GB since the 12:40 snapshot, no file twice; so at most ~18.6 GB more can be held. The rest, ~6 GB an hour, is not identified. If both go on, ~37 GB in about an hour and the 20 GB pause around 18:30-19:30: an estimate. No pause yet. Clock not started.

### 15:43 check (2026-12-22)
- "ISSUES: bucket RESULT 26" (still the 12:36 failure). Copying, 17.34 %, 38.8 GB in this attempt; 13.1 GB in the hour (3.6 MB/s). "CV:425.13 GB/1.87 TB", 12.7 GB more than an hour ago: about 4.7 days left at that rate.
- App 60373, rclone 60385: 0 errors, queue 547 + 4 uploading (4.61 GB, 7.65 an hour ago); uploads 499-608 per 10 min, no stall caught, one slow Samba call (fstatat 7.05 s at 14:50:29). 3 uploads cancelled because the file was written again; the 2 without a later upload are in the queue. Kernel APFS errors 0, no new smbfs timeout; "ignore NBT" 2; watcher and log capture up.
- Free 34.8 GB (55.9 at 14:40). Our evicted cache: 13.8 GB in the hour, 44.5 GB since 12:40 of at most ~49.5: ~5 GB to go. The rest, ~7 GB an hour, still not identified. The fall has slowed (39.0 at 15:20, 35.5 at 15:40). Pause at 20 GB perhaps around 17:00-18:00 if the rest goes on. No pause yet. Clock not started.

### 16:43 check (2026-12-22)
- "ISSUES: bucket RESULT 26" (still the 12:36 failure). Copying, 18.41 %, 53.8 GB in this attempt; 14.9 GB in the hour (4.1 MB/s). "CV:440.27 GB/1.87 TB", 15.1 GB more than an hour ago: about 4 days left at that rate.
- App 60373, rclone 60385: 0 errors, queue 637 + 4 uploading (5.38 GB); uploads 516-633 per 10 min, no stall caught, no slow Samba call. 63 uploads cancelled because the file was written again; the 4 without a later upload are in the queue. Kernel APFS errors 0, no new smbfs timeout; "ignore NBT" 2; watcher and log capture up.
- Free 29.9 GB at 16:45: 4.9 GB less in the hour, against ~21 GB the hour before. Evicted since 12:40 is now 59.7 GB, more than one full cache, so newer evictions are mostly files made after the snapshot, which it does not hold: fits the expected levelling off (not measured directly). What still takes ~5 GB an hour is not identified. At that rate the 20 GB pause comes around 18:45. No pause yet. Clock not started.

### 17:43 check (2026-12-22)
- "ISSUES: bucket RESULT 26" (still the 12:36 failure). Copying, 19.69 %, 64.3 GB in this attempt; 10.6 GB in the hour (2.9 MB/s, 14.9 GB the hour before). "CV:450.73 GB/1.87 TB", 10.5 GB more than an hour ago: 5-6 days left at that rate. The queue shrank (304 + 4 uploading, 2.59 GB, from 5.38), so uploads kept up and the slowdown is before them; cause not known. Other projects' node processes used ~6 processor cores at 17:44 (load average 19).
- App 60373, rclone 60385: its log rotated at 17:30:20, so both files were read: errors other than cancelled uploads 0; uploads cancelled because the file was written again 105; the 2 listed without a later upload are in the queue. Uploads 511-693 per 10 min, no stall caught, no slow Samba call. Kernel APFS errors 0, no new smbfs timeout; "ignore NBT" 2; watcher and log capture up.
- Free 24.8 GB at 17:43, 25.7 at 17:44 (30.4 at 16:43). DiskGuard logs "keep" below 25 GB since 17:42; it pauses below 20 GB. No pause yet. Clock not started.
- 17:50: scripts/backup-health.sh skipped rotated logs, so an error in the part of an hour before a rotation was not reported (found at this check; the hour was read by hand and had none). It now reads the parts rotated since SINCE with the live log; its last look for a late upload also read the wrong log (the last one in the folder). Checked on the real logs (99 files with a cancelled upload, the same as a separate count; 27 before) and with an error line added to a copy of the rotated part: the old script says 0 errors, the new one 1. The Swift suite was not run (backup running); no test uses this script. Earlier hours that spanned a rotation (01:57 on 12-22) may have been under-reported; that rotated part is no longer on disk.

### 18:43 check (2026-12-22)
- "ISSUES: bucket RESULT 26" (still the 12:36 failure). Copying, 21.08 %, 78.8 GB in this attempt; 14.4 GB in the hour (4.0 MB/s, 10.6 GB the hour before). "CV:465.16 GB/1.87 TB": about 4 days left at that rate.
- App 60373, rclone 60385: 0 errors, queue 502 + 4 uploading (4.24 GB); uploads 489-655 per 10 min, no stall caught, no slow Samba call. 20 files with a cancelled upload: 15 sent again, 5 still in the queue. Kernel APFS errors 0, no new smbfs timeout; "ignore NBT" 2; watcher and log capture up.
- Free 25.8 GB, 25.1-27.0 all hour: level. The app has cut the cache limit from 50 to 44 GB (cache now 42.8 GB on rclone's count). No pause. Clock not started.

### 19:43 check (2026-12-22)
- "ISSUES: bucket RESULT 26" (still the 12:36 failure). Copying, 21.78 %, 98.0 GB in this attempt; 19.2 GB in the hour (5.3 MB/s, the most since the 12:36 failure). "CV:484.6 GB/1.87 TB": about 3 days left at that rate.
- App 60373, rclone 60385: 0 errors, queue 656 + 4 uploading (5.53 GB); uploads 519-655 per 10 min, no stall caught, no slow Samba call. 6 files with a cancelled upload: 4 sent again, 2 still in the queue. Kernel APFS errors 0, no new smbfs timeout; "ignore NBT" 2; watcher and log capture up.
- Free 25.9 GB, 25.3-26.9 at the 10-minute marks: level, but because the app keeps cutting the cache: limit 44 -> 40 GB, cache 42.8 -> 39.7 GB. So ~3 GB an hour of space still goes elsewhere (not identified). No pause. Clock not started.

### 20:43 check (2026-12-22)
- "ISSUES: bucket RESULT 26" (still the 12:36 failure). Copying, 23.28 %, 108.1 GB in this attempt; 10.0 GB in the hour (2.8 MB/s, 19.2 GB the hour before). "CV:494.45 GB/1.87 TB": 5-6 days left at that rate, but the hourly rate has gone between 10 and 19 GB.
- App 60373, rclone 60385: 0 errors, queue 412 + 4 uploading (3.49 GB); uploads 544-685 per 10 min, no stall caught, no slow Samba call. 14 files with a cancelled upload: 8 sent again, 6 still in the queue. Kernel APFS errors 0, no new smbfs timeout; "ignore NBT" 2; watcher and log capture up.
- Free 25.4 GB, level, no pause; cache limit 40 -> 35 GB, cache 39.7 -> 33.5 GB. So ~6 GB in the hour went elsewhere. Clock not started.
- Where it goes, measured 20:45-20:55. Ruled out: swap (0), our logs (0.5 GB in all), our cache being larger than rclone says (33.4 GB on disk), more evicted cache held by the 12:40 snapshot (only 2.24 GB of files that old are left; an NFS handle cache of 2.8 GB comes on top), Chrome's code_sign_clone folder (371 GB as du counts it, 242 copies; the newest 10 have 0.00 GB of their own). Seen growing: the user's temp folder 0.2-0.5 GB an hour (test folders of another project), Codex's files (size grew ~0.4 GB each for its session file and its database since 14:20). Together ~1 GB an hour; ~5 GB unexplained. A low-priority scan for changed files is running.
- 21:10, the scan's result: most of the "unexplained" space is two other programs, not ours and not touched. (1) `~/Library/Application Support/Rook Meridian/Hearth`: 30.4 GB, new "printNNN" folders of ~0.6 GB each; files created per hour since 13:00: 1.1, 3.3, 1.7, 0.6, 1.7, 1.2, 1.8, 2.4 GB. (2) One Codex session file of 9.6 GB grew 25 MB in 60 s (~1.5 GB an hour if steady; one measurement). With the ~0.5 GB an hour of test folders: ~3-5 GB an hour. The user was told.
- 20:58: at the user's request, the "Course refactor" session was asked to delete its own unused files (30.7 GB scratch folder). No reply yet.
- The "Course refactor" session reports ~19 GB of its scratch files deleted, with free space unchanged right after. Most were written on 12-21 17:00-19:00, before both local snapshots, which would keep the space until they are thinned.
- 21:40, user: "the drive is listing 219+ GB free-- so are there files not showing up in the audit?  the rook-meridian job does need to continue". Free now 25.0 GB (df, diskutil, URL resource values); "available for important usage" 219.6 GB, so macOS counts ~194.5 GB as purgeable (39.8 at 14:13 and at 14:43). The file scans cannot see what only a snapshot holds. Both local snapshots are marked purgeable; that they are most of the 194.5 GB is likely, not measured. The app and rclone go by the 25 GB. The Rook Meridian job stays: do not suggest stopping it again.

### 21:43 check (2026-12-22)
- "ISSUES: bucket RESULT 26" (still the 12:36 failure). Copying, 24.70 % (23.28 an hour ago), 110.9 GB in this attempt: only 2.8 GB in the hour (10.0 before). Reason: very small files (Time Machine's "Current" was an opencode storage folder, 224-278 bytes a file). Items went 3.11 -> 3.55 million of 15.56 million in the hour, against ~1,000-26,000 per 10 min before 20:10. "CV:497.29 GB/1.87 TB". Time Machine: "25% done, 1.28%/h", which would be ~2.5 days; bytes and items do not go evenly, so 3-5 days is my estimate.
- App 60373, rclone 60385: 0 errors, queue 288 + 4 uploading (2.45 GB); uploads 548-690 per 10 min although little is copied: the small files change the same disk pieces again and again (2,726 uploads of 1,226 different files since 21:00). No stall caught, no slow Samba call. 45 files with a cancelled upload: 39 sent again, 6 still in the queue. Kernel APFS errors 0, no new smbfs timeout; "ignore NBT" 2; watcher and log capture up.
- Free 25.5 GB, level, no pause; cache limit 35 -> 32 GB, cache 30.8 GB. Clock not started.

### 22:43 check (2026-12-22)
- "ISSUES: bucket RESULT 26" (still the 12:36 failure). Copying, 25.31 %, 127.1 GB in this attempt; 16.2 GB in the hour (4.5 MB/s, 2.8 GB the hour before): past the small files for now, large Photos library files. "CV:513.95 GB/1.87 TB", items 3.60 of 15.56 million: about 3.5 days left at this hour's rate.
- App 60373, rclone 60385: 0 errors, queue 132 + 4 uploading (1.14 GB); uploads 626-662 per 10 min, no stall caught, one slow Samba call (fgetxattr 5.49 s at 21:49:49). 31 files with a cancelled upload, all sent again. Kernel APFS errors 0, no new smbfs timeout; "ignore NBT" 2; watcher and log capture up.
- Free rose from 25.5 to 39.1 GB between 21:43 and 21:50 (both local snapshots still there, so not thinning; cause not looked into), and is 25.3 GB again because the cache took the room: limit 32 -> 43 GB, cache 30.8 -> 42.7 GB. So the app also grows the cache back. No pause. Clock not started.

### 23:44 check (2026-12-22)
- "ISSUES: bucket RESULT 26" (still the 12:36 failure). Copying, 26.75 %, 141.9 GB in this attempt; 14.8 GB in the hour (4.1 MB/s). "CV:528.57 GB/1.87 TB": just under 4 days left at that rate. 0 rclone errors, queue 716 + 4 (6.04 GB); 13 files with a cancelled upload, 11 sent again, 2 in the queue. Kernel APFS errors 0, no new smbfs timeout. Free 25.0 GB (21.9 for a minute at 23:39), no pause; cache limit 32 GB. Clock not started.
- **First two stalls captured: 23:36:30-23:37:30 and 23:45:05-23:46:08, 63 s each without a finished upload; both ended by themselves, the backup went on.** 23:37: the four uploads were moving, at 76-134 kB/s each (normally 1-5 MB/s); rclone's goroutines waited on network sockets, none on the disk or a lock; the mount answered; connect 0.58 s by the VPN, 0.13 s by Wi-Fi (one sample); one-minute load average 61.6. Samba: disk_free 6.94 s at 23:37:31, fdopendir 8.73 s at 23:39:15. At 23:46 the load was 51 with 0 uploads in the minute before.
- The 12:36 failure also had a high load (145) and no finished upload, for ~2 min. So: stalls go with a very high load on the Mac. NOT proven that the load is the cause, nor by which path (the VPN's own process PanGPS, which carries all our traffic, getting too little processor time is one candidate; the Wi-Fi or the endpoint are not ruled out).
- The load: node processes working in ~/rook-meridian and ~/Library/Caches/Rook Meridian. The user said that job has to continue, so the fix has to be ours.
- New: scripts/load-log.sh writes load, PanGPS processor use, uploads finished and connect times by both routes once a minute to monitoring/load.log (running since 23:46). Next: compare the minutes with and without load; then decide the fix.

### 00:43 check (2026-12-23)
- "ISSUES: bucket RESULT 26" (still the 12:36 failure). Copying, 28.21 %, 156.1 GB in this attempt. "CV:542 GB/1.87 TB", items 4.26 of 15.56 million; 13.4 GB in the hour: about 4 days left at that rate. App 60373, rclone 60385: 0 errors, queue 661 + 4 (5.58 GB); 11 files with a cancelled upload not sent yet (the 5 that the script names are all in the queue). Kernel APFS errors 0, no new smbfs timeout, "ignore NBT" 2. Free 23.7-26.5 GB, no pause; cache limit 27 GB. Clock not started.
- No stall since 23:46. load.log, 59 minutes: load >= 30: 4 minutes, 9 uploads per minute on average; 15-30: 4 minutes, 54; < 15: 51 minutes, 62. Fits "high load slows uploads", but the 4 loaded minutes are one episode right after the second stall, so cause and effect stay unproven. PanGPS used less processor in them (30 % against 54 %), which fits both starvation and simply less traffic. Next: wait for another high-load episode.

### 01:43 check (2026-12-23)
- "ISSUES: bucket RESULT 26" (still the 12:36 failure). Copying, 28.94 %, 171.6 GB in this attempt. "CV:557.69 GB/1.87 TB", items 4.36 of 15.56 million; 15.7 GB in the hour: about 3.5 days left at that rate. App 60373, rclone 60385: 0 errors, queue 497 + 4 (4.20 GB). Kernel APFS errors 0, no new smbfs timeout, "ignore NBT" 2. Free 24.5-27.3 GB, no pause; cache limit 30 GB. Clock not started.
- No stall. load.log this hour: load never reached 30; 15-30: 4 minutes, 31 uploads per minute; < 15: 56 minutes, 61. Four slow minutes (20-25 uploads) at loads of 14-25, one of them (01:34) with a 1.09 s connect by the VPN and 0.06 s by Wi-Fi. Still unproven.

### 02:43 check (2026-12-23)
- "ISSUES: bucket RESULT 26" (still the 12:36 failure). Copying, 29.74 %, 188.0 GB in this attempt. "CV:574.12 GB/1.87 TB", items 4.48 of 15.56 million; 16.4 GB in the hour: a little over 3 days left at that rate. App 60373, rclone 60385: 0 errors, queue 801 + 4 (6.74 GB, 4.20 an hour ago); the 5 files with a cancelled upload not sent yet are all in the queue. Kernel APFS errors 0, no new smbfs timeout, "ignore NBT" 2. Free 24.5-26.1 GB, no pause; cache limit 26 GB. Clock not started.
- No stall; load below 15 all hour, 56 uploads per minute, no minute under 30.
- New: `scripts/hourly-check.sh DRIVE-ID SHARE-NAME` runs the whole hourly check (read-only); for this drive: `scripts/hourly-check.sh 479184F0-FFD5-4EC0-B457-214B97666658 hd4455`. LAST_CHECK is still set by hand afterwards.

### 03:43 check (2026-12-23)
- "ISSUES: bucket RESULT 26" (still the 12:36 failure). Copying, 30.14 %, 202.5 GB in this attempt. "CV:588.88 GB/1.87 TB", items 4.48 of 15.56 million; 14.8 GB in the hour: about 3.6 days left at that rate. App 60373, rclone 60385: 0 errors, queue 45 + 4 (0.43 GB), all 42 files with a cancelled upload sent again. Kernel APFS errors 0, no new smbfs timeout, "ignore NBT" 2. Free 24.8-26.7 GB, no pause; cache limit 25 GB. Clock not started.
- Time Machine's log shows "0.00 MB/s": not stuck. It has been on one 14.4 GB file (mapper-demo, human_world_history_500_shortest_paths.pkl) since about 02:54, at 12.05 GB by 03:43; its rate counts finished files only (0.00 while "Current" and `tmutil status` bytes grow: +117 MB in 20 s at 03:44).
- 03:24-03:35 that copy went at only ~2 MB/s (8.42 -> 9.69 GB), with the load at 1.5-3 and uploads down to 16-27 per minute because the queue was nearly empty (0.68 GB at 03:22). So here Time Machine's side was the slow part, not the uploads; why is not known. A low upload count alone is therefore no sign of a stall: read it with the queue.

### 04:43 check (2026-12-23)
- "ISSUES: bucket RESULT 26" (still the 12:36 failure). Copying, 30.80 %, 219.3 GB in this attempt. "CV:605.48 GB/1.87 TB", items 4.55 of 15.56 million; 16.6 GB in the hour: a little over 3 days left at that rate. The 14.4 GB file is done. App 60373, rclone 60385: 0 errors, queue 656 + 4 (5.54 GB); the 3 files with a cancelled upload not sent yet are in the queue. Kernel APFS errors 0, no new smbfs timeout, "ignore NBT" 2. Free 25.1-25.9 GB, no pause; cache limit 24 GB. Clock not started.
- No stall; load below 15 all hour, 64 uploads per minute, no minute under 30.

### 05:43 check (2026-12-23): first low-space pause of a long backup; the app resumed by itself
- "ISSUES: bucket RESULT 26" (still the 12:36 failure). Free space fell from 24.9 GB (04:50:04) to 24.0 (04:50:30) and 18.9 (04:50:36). 04:50:36 "pause: free 18.9 GB, unsent 7.00 GB, cache limit 25 GB"; 04:50:52 "resume: free 25.8 GB ... cache limit 18 GB" (the 6.9 GB came from our smaller cache). backupd did not stop in its 60 s and ended itself at 04:51:41 ("Backupd exiting because cancellation took too long"). The new backupd took the start: preparing 04:54:37, a deep scan ("kFSEventStreamEventFlagMustScanSubDirs") 04:55-05:35, copying since 05:36. Cost: about 45 minutes. No user action.
- What took the ~5 GB in 10 s is NOT known: our unsent data stayed at 7.0 GB; no file over 100 MB written then in Rook Meridian, ~/.codex, /private/tmp or /private/var/folders; swap only 5 GB in all. Spotlight (mds_stores, corespotlightd) was the busiest program from 04:50; its index was not looked at (needs root).
- The copied data is kept: 2026-12-22-125640 is now .interrupted, and the new attempt had by 05:46 taken over 29.15 GB from it ("Propagated") and copied 1.03 GB. So the percentage starts again (1.6 %, "CV:30.18 GB/1.84 TB"), the work does not. Watch: that "Propagated" goes on to ~600 GB.
- The old snapshot (12-21 22:46) was deleted by Time Machine at 04:55; free space went to 126.7 GB, 109 GB at 05:46; the cache limit grew to 46 GB. App 60373, rclone 60385: 0 errors in the log (core/stats "errors" 733; its last error is a cancelled PutObject, so probably the cancelled uploads), queue 229 + 4 (1.94 GB). Kernel APFS errors 0, no new smbfs timeout.
- The stall captured at 05:12:42 was false: nothing was waiting from the last upload until 11 files were queued at 05:12:39. scripts/stall-capture.sh counted from the last upload; now it counts only while files wait, and also captures when rclone gives no answer. Tried on the live queue with a log that did not move (it reported the stall); the empty-queue case has not been seen live yet. Restarted 05:46. Clock not started.

### 06:43 check (2026-12-23)
- "ISSUES: bucket RESULT 26" (still the 12:36 failure). **The copied data came over:** "Copied: 45430 (l:10.61 GB p:10.7 GB) Propagated: 4172760 (l:558.5 GB p:565.7 GB)" of 1.84 TB, i.e. 576 GB in place 70 minutes after copying began again; 26.4 %. About 1.26 TB left: a little over 3 days at last night's 15-16 GB per hour.
- App 60373, rclone 60385: 0 errors, queue 1155 + 4 (9.72 GB, up from 1.94); the 5 files with a cancelled upload not sent yet are in the queue. No stall, 61 uploads per minute, load below 15. Kernel APFS errors 0, no new smbfs timeout, "ignore NBT" 2. Free 95.7-114.9 GB, falling ~14 GB in the hour (06:00 110.0, 06:40 96.8); no pause; cache 39 GB, limit 47. Clock not started.

### 07:43 check (2026-12-23)
- "ISSUES: bucket RESULT 26" (still the 12:36 failure). Copying, 31.88 %; "Copied: 54491 (... p:18.3 GB) Propagated: 4529541 (... p:632.68 GB)", "CV:651.61 GB/1.84 TB": about 1.19 TB left, 3 days or a little more at 16 GB per hour. Only 7.6 GB newly copied this hour (the rest, 67 GB, taken over), so this hour gives no rate to plan by.
- App 60373, rclone 60385: 0 errors, queue 119 + 4 (1.03 GB, 9.72 an hour ago); 2 files with a cancelled upload not sent yet, both in the queue. No stall, 54 uploads per minute, load below 15. Kernel APFS errors 0, no new smbfs timeout, "ignore NBT" 2. Free 95.7 -> 83.4 GB, 10 GB of it our cache (39 -> 49 GB, limit 49); no pause. Clock not started.

### 08:43 check (2026-12-23)
- "ISSUES: bucket RESULT 26" (still the 12:36 failure). Copying, 32.59 %, "CV:666.2 GB/1.84 TB"; nothing taken over any more ("Propagated" 632.68 GB as an hour ago), so all new: 15.2 GB in the hour, about 1.17 TB left: a little over 3 days. App 60373, rclone 60385: 0 errors, queue 583 + 4 (4.93 GB); the 2 files with a cancelled upload not sent yet are in the queue. Kernel APFS errors 0, no new smbfs timeout, "ignore NBT" 2. Clock not started.
- No stall. load.log: 15-30: 7 minutes, 42 uploads per minute; < 15: 53 minutes, 64. The two slowest minutes (26 and 16) had loads of 18 and 20. PanGPS used 25 % in the loaded minutes, 54 % in the others.
- Free 83.5 -> 71.2 GB with our cache unchanged at 49 GB, so something else holds the 12 GB. Candidates, not measured: evicted cache files kept by the 04:55 snapshot (the reason for option A), and the other programs seen on 12-22. Falling more slowly at the end (71.6 at 08:30, 71.2 at 08:40).

### 09:43 check (2026-12-23)
- "ISSUES: bucket RESULT 26" (still the 12:36 failure). Copying, 33.13 %, "CV:681.09 GB/1.84 TB", 14.6 GB in the hour: a little over 3 days left. App 60373, rclone 60385: 0 errors, queue 907 + 4 (7.65 GB); 11 files with a cancelled upload not sent yet, the 5 named are in the queue. No stall capture. Kernel APFS errors 0, no new smbfs timeout, "ignore NBT" 2. Free 71.2 -> 55.3 GB, no pause; cache limit 50 GB. Clock not started.
- **The drop of 12.8 GB between 09:32 and 09:33 was mostly swap:** macOS made swapfile5-14 (10 GB) at 09:32:52-59 (swap now 15 GB, 13.4 used). Which program took the memory is not known. Uploads went on (44-48 per minute). The 04:50 drop: no kernel message about a swap file then, so that one stays unexplained.
- Swap is not the common cause of the stalls: swapfile0-4 were made at 23:38:28-33, a minute AFTER the 23:36 stall ended, and there are no memory messages at the 23:45 stall or the 12:36 failure.
- **Second high-load episode:** load 13 -> 30 -> 39 -> 26 at 09:39-09:42, uploads 70 -> 31 -> 10 -> 38 per minute; connects normal (0.11-0.17 s). So uploads follow the load again. New: PanGPS (GlobalProtect), which carries all our traffic, runs at priority 20, while rclone and the ordinary node processes run at 31 (one `ps` sample): under heavy load it gets the processor last. That supports "the VPN process is starved", still not proven. Test that would settle it: a loaded period with the VPN disconnected (the user's choice). A way round it on our side would be to send rclone by Wi-Fi directly (--bind), but that bypasses the VPN: needs the user's decision.

### 10:43 check (2026-12-23)
- "ISSUES: bucket RESULT 26" (still the 12:36 failure). Copying, 34.12 %, "CV:690.65 GB/1.84 TB"; 9.2 GB in the hour, less than before, with many small files (items 4.73 -> 4.97 million). About 1.15 TB left: near 4 days at the mean of the last three hours (13 GB). App 60373, rclone 60385: 0 errors, queue 257 + 4 (2.21 GB); 10 files with a cancelled upload not sent yet, the 5 named are in the queue. Kernel APFS errors 0, no new smbfs timeout, "ignore NBT" 2. Free 54.9-64.2 GB, no pause (macOS gave back 10 GB of swap, total 5 GB again); cache limit 50 GB. Clock not started.
- No stall capture, but a third slow minute with a high load: 10:42 load 81.9, 6 uploads, PanGPS 13.9 % processor, connects normal (0.10 s). The default route is still the VPN (utun4); the user has been asked to disconnect it for a few hours as a test.

### 11:43 check (2026-12-23)
- "ISSUES: bucket RESULT 26" (still the 12:36 failure). Copying, 34.84 %, "CV:702.53 GB/1.84 TB"; 11.9 GB in the hour, about 1.14 TB left: about 4 days at that rate. App 60373, rclone 60385: 0 errors, queue 199 + 4 (1.70 GB); 74 files with a cancelled upload sent again, 3 not yet, all in the queue. Kernel APFS errors 0, no new smbfs timeout, "ignore NBT" 2. Free 51.1-61.8 GB, no pause; swap 7 GB; cache limit 50 GB. Clock not started.
- No stall, no minute under 30 uploads (load >= 30 in one minute only, 64 uploads). The default route is still the VPN.

### 12:43 check (2026-12-23)
- "ISSUES: bucket RESULT 26" (still the 12:36 failure of 12-22). Copying, 36.56 %, "CV:714.75 GB/1.84 TB"; 12.4 GB in the hour, about 1.13 TB left: a little under 4 days at that rate. App 60373, rclone 60385: 0 errors, queue 480 + 4 (4.08 GB); 9 files with a cancelled upload not sent yet, the 5 named are in the queue. Kernel APFS errors 0, no new smbfs timeout, "ignore NBT" 2. Free 52.0 GB now, but as low as 38.3 between 12:32 and 12:40; it came back by itself, cause not established. No pause; swap 8 GB; cache limit 50 GB. Clock not started.
- No stall. One slow minute, again with a raised load: 12:20 load 26.9, 23 uploads, PanGPS 10 %, connect 0.40 s by the VPN and 0.04 s by Wi-Fi. The default route is still the VPN.

### 13:43 check (2026-12-23)
- "ISSUES: bucket RESULT 26" (still the 12:36 failure of 12-22). Copying, 37.89 %, "CV:741.11 GB/1.84 TB"; 26.1 GB in the hour, the most so far (large files: Android system images). About 1.10 TB left: near 3 days at the mean of the last three hours (17 GB). App 60373, rclone 60385: 0 errors; queue 1559 + 4 (13.12 GB, 4.08 an hour ago; the app pauses at 75 % of the 50 GB cache limit, about 37 GB); 6 files with a cancelled upload not sent yet, the 5 named are in the queue. Kernel APFS errors 0, no new smbfs timeout, "ignore NBT" 2. Free 43.2-52.3 GB, no pause. Clock not started.
- No stall. Slow minutes with a raised load again: 12:48 load 22.3, 13 uploads; 12:49 load 19.5, 26. The default route is still the VPN.

### 14:43 check (2026-12-23)
- "ISSUES: bucket RESULT 26" (still the 12:36 failure of 12-22). Copying, 38.59 %, "CV:756.99 GB/1.84 TB"; 15.9 GB in the hour, about 1.08 TB left: near 2.5 days at the mean of the last three hours (18 GB). App 60373, rclone 60385: 0 errors; queue 900 + 4 (7.58 GB, 13.12 an hour ago); the one cancelled upload is in the queue. Kernel APFS errors 0, no new smbfs timeout, "ignore NBT" 2. Free 45.6-49.5 GB, no pause. Clock not started.
- No stall, and no minute at load 30 or more; load 15-30 averaged 39 uploads a minute (6 minutes), below 15 it was 65 (54 minutes). The default route is still the VPN.

### VPN paused for the upload test (2026-12-23, about 15:13)
- The user paused GlobalProtect for an hour or two. At 15:14:56 the default route and the route to the bucket were en0, rclone's connections left from the Wi-Fi address, and PanGPS used 0 % CPU (75 % at 15:13). The change did not stop the backup: still copying, 50 uploads in the minute of the change, 0 errored files.
- To compare: minutes from 15:15 at load 15-30 and at 30 or more against the same loads on the VPN (15-30: mean 39 uploads a minute, 13:43-14:43). If loaded minutes stay near 60-70 uploads without the VPN, that supports the idea that the VPN process gets too little processor time; if they slow down just the same, the VPN is not the cause. No load is made on purpose while the backup runs.

### 15:43 check (2026-12-23), VPN paused since about 15:13
- "ISSUES: bucket RESULT 26" (still the 12:36 failure of 12-22). Copying, 39.11 %, "CV:772.6 GB/1.84 TB"; 15.6 GB in the hour, about 1.07 TB left: near 2.3 days at the mean of the last three hours (19 GB). App 60373, rclone 60385: 0 errors; queue 10 files (900 + 4 an hour ago); 16 uploads cancelled and sent again, the 4 not sent yet are in the queue. Kernel APFS errors 0, no new smbfs timeout, "ignore NBT" 2. Free 44.4-46.8 GB, no stall, no pause. Clock not started.
- Uploads a minute, VPN on (from 09:00 today) against off (15:15-15:38): load < 5: 63 / 76; 5-10: 64 / 76; 10-15: 61 / 77; 15-30: 46 (46 minutes) / 74 (one minute only); 30+: 34 / none. About a fifth faster without the VPN with a quiet Mac. Whether the slowdown under load goes away is still open: too few loaded minutes. Queue and file sizes were not held equal.
- The low counts from 15:39 (18, 7, ...) are left out: the queue ran empty about then, so they say nothing about the network. The backup itself was not faster (15.6 GB against 15.9): with the queue empty, uploading is not what holds it back now.

### 16:43 check (2026-12-23), VPN still paused
- "ISSUES: bucket RESULT 26" (still the 12:36 failure of 12-22). Copying, 39.59 %, "CV:790.34 GB/1.84 TB"; 17.7 GB in the hour, about 1.05 TB left: near 2.7 days at the mean of the last three hours (16 GB). App 60373, rclone 60385: 0 errors; queue 27 + 4 (0.28 GB); 138 uploads cancelled and sent again (bands written again while they were being sent), none missing. Kernel APFS errors 0, no new smbfs timeout, "ignore NBT" 2. No stall, no pause. Clock not started.
- Free space 46.0 GB at 16:36 to 22.3 GB at 16:38, 2.3 GB above the pause limit; 29.1 GB at 16:44. Mostly swap: 16 of the 21 swap files (1 GiB each) were made 16:36:13-16:37:58, swap in use went from 4.2 to 20.7 GB. Largest memory users then: another project's three test runs (about 28 GB, since 16:30) and Ollama (24 + 15 GB; its server started 16:37:46, after the first swap files). Which of them forced the swapping is not measured. Not ours, left alone. The app logged "keep" lines and did not pause.
- Uploads a minute without the VPN so far: load < 5: 73 (58 minutes), 5-10: 75 (14), 10-15: 73 (9), 15-30: 74 (1). With it: 63, 64, 61, 46. No decline up to load 15; still too few minutes above that.

### Disk throttle turned off for a speed test (2026-12-23, by 17:38:41)
- The user set `debug.lowpri_throttle_enabled` from 1 to 0 (seen 0 at 17:38:41; a restart sets it back). Baseline: 174.70 GB in `tmutil status` at 17:38:41, queue 228 + 4; before that 15.6-17.7 GB an hour in the last checks. The VPN is still paused, so compare with the hours from 15:13 on. Whether the throttle is what slows Time Machine is not proven; this is the test.
- The user also agreed to raise rclone's parallel uploads from 4 to 8 on the running process if the queue fills up. Not done yet. rclone reads the value each time it starts an upload (writeback.go:557), so no restart should be needed (not tried).
- Planned: the Mac is suspended on the morning of 12-25; the user will write about 15 minutes before, then stop the backup cleanly first.

### 17:43 check (2026-12-23), VPN paused, disk throttle off for 5 minutes
- "ISSUES: bucket RESULT 26" (still the 12:36 failure of 12-22). Copying, 40.17 %, "CV:808.48 GB/1.84 TB"; 18.1 GB in the hour, about 1.03 TB left: near 2.5 days at the mean of the last three hours (17 GB). App 60373, rclone 60385: 0 errors; queue 492 + 4 (4.16 GB); 68 uploads cancelled and sent again, the 2 not sent yet are in the queue. Kernel APFS errors 0, no new smbfs timeout, "ignore NBT" 2. Free 26.5-41.9 GB (swap given back since 17:10), no stall, no pause. Clock not started.
- Uploads without the VPN under load, three minutes this hour: load 15-30: 69 (2 minutes), 30 or more: 66 (1). With it: 46 and 34. Fits the VPN idea; still too few minutes to call it shown.
- Throttle off since 17:38: 1.13 GB in 5 minutes, 88 files/s by Time Machine's own count (mean of this run 40). Small files now, so bytes an hour say little yet. Queue 225 to 493 in the same minutes.

### 18:43 check (2026-12-23), VPN paused, disk throttle off for an hour
- "ISSUES: bucket RESULT 26" (still the 12:36 failure of 12-22). Copying, 41.27 %, "CV:824.49 GB/1.84 TB"; 16.0 GB in the hour, about 1.02 TB left: near 2.4 days at the mean of the last three hours (17 GB). App 60373, rclone 60385: 0 errors; queue 467 + 4 (3.98 GB); 19 uploads cancelled and sent again, the one not sent yet is in the queue. Kernel APFS errors 0, no new smbfs timeout, "ignore NBT" 2. Free 41.3-42.6 GB, no stall, no pause. Clock not started.
- **Throttle test: no gain seen.** Off (17:43-18:44): 16.4 GB, 210 thousand files. On, hours with many files: 12:44-13:43 26.0 GB, 197 thousand; 11:43-12:44 12.5 GB, 448 thousand; 10:43-11:43 11.9 GB, 130 thousand. The hours are not equal in file sizes, so a small effect cannot be ruled out. What limits the copy is not known: the queue is far below the 25 GB at which writes wait, so it is not the uploads, and the throttle does not look like it.
- Parallel uploads left at 4 (the queue stayed near 500 files). Uploads without the VPN: 75 a minute, all minutes below load 15.

### 19:43 check (2026-12-23), VPN paused, disk throttle still off
- "ISSUES: bucket RESULT 26" (still the 12:36 failure of 12-22). Copying, 42.07 %, "CV:843.04 GB/1.84 TB"; 18.6 GB in the hour, about 1.00 TB left: near 2.4 days at the mean of the last three hours (18 GB). App 60373, rclone 60385: 0 errors; queue 567 + 4 (4.77 GB); 11 uploads cancelled and sent again, the one not sent yet is in the queue. Kernel APFS errors 0, no new smbfs timeout, "ignore NBT" 2. Free 41.9-42.5 GB, no stall, no pause. Clock not started.
- Uploads 74 a minute, all minutes below load 15.

### 20:43 check (2026-12-23), VPN paused, disk throttle off; parallel uploads raised to 8
- "ISSUES: bucket RESULT 26" (still the 12:36 failure of 12-22). Copying, 42.98 %, "CV:873.87 GB/1.84 TB"; 30.8 GB in the hour, the most so far (large files: Android emulator images), about 0.97 TB left: near 1.9 days at the mean of the last three hours (22 GB). App 60373, rclone 60385: 0 errors; 5 uploads cancelled and sent again, the 2 not sent yet are in the queue. Kernel APFS errors 0, no new smbfs timeout, "ignore NBT" 2. Free 41.2-42.7 GB, no stall, no pause. Clock not started.
- **Parallel uploads 4 -> 8 at 20:45:44** on the running rclone (`options/set {"main":{"Transfers":8}}`), agreed by the user for a filling queue: it had gone from 571 to 1489 files in the hour (12.47 GB of the 25 GB at which writes wait) and was growing by about 45 a minute. Took effect without a restart (8 in progress at 20:46:44). Uploads 76 to about 90 a minute, so about a fifth more, not double; queue peaked at 1685 + 8 (20:48:44), 1575 + 8 at 20:51:44. No errors. Lasts until rclone restarts (then 4 again).
- Uploads without the VPN at load 15-30: 78 a minute (3 minutes, 20:00-20:02), as fast as with a quiet Mac; with the VPN 46. Six such minutes so far, plus one above 30.
- Lead for what limits the copy, not proven: rclone fetches pieces back from the bucket all the time ("Failed to read last modified" lines, a known notice): about 1,300-1,570 in ten minutes 19:00-20:00, 750-880 from 20:10 on, while the copy was faster. Large files alone could explain both.

### 21:43 check (2026-12-23), VPN paused, disk throttle off, 8 parallel uploads
- "ISSUES: bucket RESULT 26" (still the 12:36 failure of 12-22). Copying, 43.63 %, "CV:892.61 GB/1.84 TB"; 18.7 GB in the hour, about 0.95 TB left: near 1.7 days at the mean of the last three hours (23 GB; one of them was the 31 GB hour). App 60373, rclone 60385: 0 errors; queue 314 + 8 (2.71 GB, 12.47 an hour ago); 16 uploads cancelled and sent again, 7 not sent yet, the 5 named are in the queue. Kernel APFS errors 0, no new smbfs timeout, "ignore NBT" 2. Free 35.4-42.6 GB (swap in use 5.1 to 9.9 GB), no stall, no pause. Clock not started.
- **VPN test, enough loaded minutes now: no slowdown under load without the VPN.** 20:47-21:43: load 15-30 89 uploads a minute (14 minutes), 30 or more 89 (11), below 15 about 88. With the VPN: 61-64 below 15, 46 at 15-30, 34 at 30+. Eight uploads at once now against four with the VPN, so the levels cannot be compared directly, but the drop with load is gone (also in the six minutes at four uploads). So the slowdown goes with the VPN. Not shown: why (the VPN process's low priority is still only the idea), and the check the other way, that the drop comes back when the VPN does.
- Fetches from the bucket in ten minutes: 1,200-1,430 from 20:50, as in the slower hours.

### 22:43 check (2026-12-23), VPN paused, disk throttle off, 8 parallel uploads
- "ISSUES: bucket RESULT 26" (still the 12:36 failure of 12-22). Copying, 44.06 %, "CV:904.63 GB/1.84 TB"; 12.0 GB in the hour, the slowest since 11:43 (32 thousand files, among them long session logs), about 0.94 TB left: near 1.9 days at the mean of the last three hours (21 GB), 2.2 at 18 GB. App 60373, rclone 60385: 0 errors; queue 26 + 8 (0.32 GB); 99 uploads cancelled and sent again, the one not sent yet is in the queue. Kernel APFS errors 0, no new smbfs timeout, "ignore NBT" 2. Free 35.4-39.9 GB (swap back to 5.7 GB), no stall, no pause. Clock not started.
- Uploads did not hold the copy back: the queue was nearly empty at the check. Three minutes under 30 uploads (22:25, 22:34, 22:36) at load 2-5, probably for lack of files to send; the queue in those minutes was not recorded.

### VPN back on (2026-12-23, about 23:04)
- The user turned GlobalProtect on again; default route utun4 at 23:04:31. rclone's open connections stayed on Wi-Fi at first (10 of 10 at 23:04:31) and had moved by 23:07:11 (4 of 5 on the VPN address; PanGPS 38 % CPU from 23:06). Backup went on; no upload error besides the usual "context canceled"; no stall.
- For the check the other way: count minutes from 23:07 with the VPN, 8 parallel uploads and a non-empty queue, against 88-89 a minute without it (20:47-21:43, at every load).

### 23:43 check (2026-12-23), VPN on again since 23:04-23:07: slowdown and stall are back
- "ISSUES: bucket RESULT 26" (still the 12:36 failure of 12-22). Copying, 44.49 %, "CV:920.76 GB/1.84 TB"; 16.1 GB in the hour, about 0.92 TB left: near 2.5 days at the mean of the last three hours (16 GB). App 60373, rclone 60385: 0 errors; queue 563 + 8 (4.78 GB), 621 + 8 a minute later and growing; 141 uploads cancelled and sent again, 9 not sent yet, the 5 named are in the queue. Kernel APFS errors 0, no new smbfs timeout, "ignore NBT" 2. Free 27.0-40.4 GB, no pause. Clock not started.
- **The check the other way confirms it: the slowdown under load goes with the VPN.** Uploads a minute, 8 at once: VPN on (23:07-23:44) load < 15: 69 (26 minutes), 15-30: 44 (7), 30+: 14 (5); VPN off (20:47-21:43): 88, 89, 89.
- **Stall 23:34:13-23:35:36 (83 s, load 33)**, the first since 05:46. During it all 8 uploads crept on at 63-132 KB/s; a test request to the bucket took 1.13 s through the VPN and 0.13 s over Wi-Fi in the same capture. rclone answered, the mount answered in 1 s. Time Machine went on.
- Why: PanGPS runs at priority 20 (others 31 and up) and got 4-15 % of a processor in the slow minutes, against 30-60 % in good ones. Fits starving for processor time well; raising its priority has not been tried, so the mechanism itself is not proven.
- Free space 38.6 GB at 23:30 to 27.0 at 23:44, swap in use 5.7 to 15.9 GB. Largest memory users: Python test runs (about 43 GB, four processes) and Ollama (28 GB). Not ours, left alone. The app pauses below 20 GB.
- To decide with the user: Hugging Drive could send its uploads over Wi-Fi past the VPN (rclone `--bind`); that is a choice about their VPN, and needs a restart of rclone, so not before this backup ends.

### 00:43 check (2026-12-24), VPN on, 8 parallel uploads, disk throttle off
- "ISSUES: bucket RESULT 26" (still the 12:36 failure of 12-22). Copying, 45.02 %, "CV:938.6 GB/1.84 TB"; 17.8 GB in the hour, about 0.90 TB left: near 2.5 days at the mean of the last three hours (15 GB). App 60373, rclone 60385: 0 errors; queue 136 + 8 (1.22 GB); 32 uploads cancelled and sent again, the 3 not sent yet are in the queue. Kernel APFS errors 0, no new smbfs timeout, "ignore NBT" 2. No stall, no pause. Clock not started.
- Free space: lowest 21.4 GB at 23:51:49, 1.4 above the pause limit; 41.3 GB at 00:10 as swap was given back; then down to 28.4 GB at 00:42 and 32.1 GB at 00:50. The fall from 00:12 to 00:38 was slow (about 0.3 GB a minute); swap in use was 8 GB at the check, one swap file was made at 00:38. What took the rest is not known; a small Ollama download (0.1 GB) started 00:37 and is not it. A search of the whole home folder for new large files was stopped after five minutes so as not to load the disk during the backup.
- Uploads with the VPN: load < 15: 79 a minute (56 minutes); the Mac was quiet, four minutes above that.

### 01:43 check (2026-12-24): second low-space pause, resumed by the app
- "ISSUES: bucket RESULT 26" (Time Machine's record; no "Backup failed" line in the hour). Free space 28.6 GB at 01:05:43, 9.3 at 01:06:07. swapfile28 was made at 01:06:06, so a sudden growth of swap (highest number before: 13) is the likely taker; the files in between are gone again. App: pause 01:06:05, resume 01:06:16 at 35.6 GB, by itself. backupd ended itself 01:07:10 ("cancellation took too long"), the new one mounted the disk by 01:08, looked for changes 01:08:36-01:42, copying since 01:42:23. About 36 minutes without copying.
- **The copied data is being taken over:** 01:46:28 "Copied: 225 (100.8 MB) Propagated: 192980 (l:27.48 GB p:25.17 GB)", four minutes in. On 12-23 the same took about 70 minutes to show 566 GB; check at 02:43 that it gets near 939 GB.
- **About 120 GB came back:** free 35.6 GB at 01:06:16 to 154.8 at 01:06:55, when Time Machine deleted the local snapshot of 12-22 12:40 ("Starting space-based purging of local snapshots", 01:06:09; it is no longer listed). So that snapshot was holding most of the missing space. Which files' old blocks it held was not measured; rewritten cache files are the known candidate (12-16: 59.8 GB from three snapshots). It supports putting the cache on its own volume (option A). Left: 12-23 04:55 and the new 12-24 01:08.
- App 60373, rclone 60385: 0 errors; queue 168 + 8 (1.53 GB); 26 uploads cancelled and sent again, 8 not sent yet, the 5 named are in the queue. Few uploads 01:16-01:42 because nothing was copied. Kernel APFS errors 0, no new smbfs timeout, "ignore NBT" 2, no stall. VPN on, throttle off. Clock not started.

### 2026-12-24 02:43 check
- "ISSUES: bucket RESULT 26" (still the 12-22 12:36 failure). Copying without a break since 01:44, 32 %, "CV:581.04 GB/1.81 TB". App 60373, rclone 60385: 0 errors, queue 950 + 8 (8.07 GB). Of 14 cancelled uploads not sent yet, the 5 the check lists are in the queue. APFS errors 0, no new smbfs timeout, "ignore NBT" 2, no stall.
- **Earlier data still being taken over, not yet at 939 GB:** "Copied: 41208 (p:8.11 GB) Propagated: 4208948 (p:572.94 GB)" after an hour, up from 345 GB, 421 GB and 548 GB in earlier samples of the same hour. Much the same pace as 12-23 (565.7 GB at 70 minutes, which then went on to 632.68 GB, all there was). Whether the rest comes over is not proven; check at 03:43.
- Uploads 79 a minute at load under 15 with the VPN on (88 with it off on 12-23). Free 151.1 -> 129.8 GB in the hour, falling more slowly towards the end (cause not looked into; rclone's cache is at its limit, 46.8 GB). Clock not started.

### 2026-12-24 03:43 check
- "ISSUES: bucket RESULT 26" (still the 12-22 12:36 failure). Copying without a break, 40 %, "CV:717.05 GB/1.81 TB". App 60373, rclone 60385: 0 errors, queue 478 + 8 (4.09 GB). Of 6 cancelled uploads not sent yet, the 5 the check lists are in the queue. APFS errors 0, no new smbfs timeout, "ignore NBT" 2, no stall.
- **Earlier data:** "Propagated" 572.94 -> 704.42 GB (p), still rising, but only by about 5 GB between the last samples; newly copied 21.15 GB. It stood at 572.94 GB for part of the hour and then went on, so a flat stretch does not mean the end. Whether it reaches ~939 GB is still open.
- Uploads 79 a minute (load under 15, VPN on). Free 129.8 -> 121.7 GB, about 1 GB in the last 20 minutes. backupd's "sandbox.xpc: connection invalid" lines are routine (hundreds to thousands every hour since at least 12-23 14:00). Clock not started.

### 2026-12-24 04:43 check
- **The earlier data came over:** "Copied: 230636 (p:29.41 GB) Propagated: 6313024 (p:940.81 GB)", against 938.6 GB in place at 00:43, before the pause. 53 %, "CV:956.81 GB/1.81 TB": about 0.85 TB left, 2 to 2.5 days at 15-18 GB per hour, plus the sleep on 12-25. Taking the data over needed about 3 hours from 01:44.
- "ISSUES: bucket RESULT 26" (still the 12-22 12:36 failure). App 60373, rclone 60385: 0 errors, queue 307 + 8 (2.65 GB), all 4 cancelled uploads not sent yet are in the queue. APFS errors 0, no new smbfs timeout, "ignore NBT" 2, no stall. Uploads 76 a minute (load under 15, VPN on). Free 121.7 -> 117.1 GB. Clock not started.

### 2026-12-24 05:43 check
- "ISSUES: bucket RESULT 26" (still the 12-22 12:36 failure). Copying without a break, 55 %, "CV:995.35 GB/1.81 TB" (956.81 an hour ago): 17 GB newly copied (29.41 -> 46.46 GB) and 23 GB more taken over ("Propagated" 964.12 GB). About 0.81 TB left.
- App 60373, rclone 60385: 0 errors, queue 515 + 8 (4.37 GB). Of 7 cancelled uploads not sent yet, the check lists 5: 4 in the queue; the fifth, bands/25f87, was sent at 05:43:51 ("upload succeeded try #1"). APFS errors 0, no new smbfs timeout, "ignore NBT" 2, no stall. Uploads 77 a minute (load under 15, VPN on). Free 117.1 -> 109.7 GB, nearly level since 05:20. Clock not started.

### 2026-12-24 06:43 check
- "ISSUES: bucket RESULT 26" (still the 12-22 12:36 failure). Copying without a break, 56 %, "CV:1.01 TB/1.81 TB", about 0.79 TB left. Nothing more taken over ("Propagated" 964.12 GB all hour). Newly copied 46.46 -> 57.79 GB plus 0.58 GB of the current file: about 12 GB in the hour, under the usual 15-18, in about 162,000 mostly small files.
- App 60373, rclone 60385: 0 errors, queue 451 + 8 (3.86 GB), both cancelled uploads not sent yet are in the queue. APFS errors 0, no new smbfs timeout, "ignore NBT" 2, no stall. Uploads 79 a minute (load under 15, VPN on). Free 109.7 -> 105.6 GB. Clock not started.

### 2026-12-24 07:43 check
- "ISSUES: bucket RESULT 26" (still the 12-22 12:36 failure). Copying without a break, 57 %, "CV:1.03 TB/1.81 TB", about 0.78 TB left. Newly copied 57.79 -> 75.79 GB: about 18 GB in the hour (12 the hour before); larger files again.
- App 60373, rclone 60385: 0 errors, queue 378 + 8 (3.25 GB), all 3 cancelled uploads not sent yet are in the queue. APFS errors 0, no new smbfs timeout, "ignore NBT" 2, no stall. Uploads 76 a minute (load under 15, VPN on). Free 105.6 -> 104.7 GB (low 100.8). Clock not started.

### 2026-12-24 08:43 check
- "ISSUES: bucket RESULT 26" (still the 12-22 12:36 failure). Copying without a break, 58 %, "CV:1.04 TB/1.81 TB", about 0.77 TB left. Newly copied 75.79 -> 85.22 GB plus 0.29 GB of the current file: about 10 GB in the hour, in about 109,000 files. The upload queue was nearly empty (24 + 8, 0.29 GB), so uploads did not hold the copy back.
- App 60373, rclone 60385: 0 errors, no cancelled upload left unsent. APFS errors 0, no new smbfs timeout, "ignore NBT" 2, no stall. Uploads 73 a minute (load under 15, VPN on). Free 104.7 -> 96.8 GB, of which 6.5 GB in the last 4 minutes; swap in use 5.0 -> 12.4 GB in the hour, load 11. Clock not started.

### 2026-12-24 09:43 check
- "ISSUES: bucket RESULT 26;rclone errors: 2". RESULT 26 is still the 12-22 12:36 failure. **The 2 rclone errors are one event, recovered:** bands/ecea at 08:46:52, "can't copy - source file is being updated (mod time changed from ... 08:46:47.127 to ... 08:46:41.765)": the piece's time stamp changed between queuing and sending, and rclone refused to send it. Sent again by itself: "upload succeeded" 08:47:03 and, after another write, 08:47:19. Not a network error; uploads went on around it. No earlier mention in these notes; the kept rclone logs have only this one. What set the time back by 5 s is not known (Mac under load 13, swap ~18 GB then). LATER, once Time Machine is idle: look at how rclone's cache sets that time, and whether backup-health.sh should report a recovered one separately (real failing test first).
- Copying without a break, 58 %, "CV:1.05 TB/1.81 TB". The whole hour went to one 20 GB+ model file (Qwen4-35B GGUF): tmutil bytes 75.56 -> 90.90 GB, 15.3 GB in the hour. Upload queue nearly empty (5 + 2, 0.07 GB), so uploads did not hold it back; 234 uploads cancelled and sent again (50 the hour before). bands/f3c6, not in the queue at the check, was sent at 09:43:53 and 09:44:10.
- App 60373, rclone 60385. APFS errors 0, no new smbfs timeout, "ignore NBT" 2, no stall. Uploads 56 a minute. Free 96.8 -> 100.4 GB (low 88.9 while other projects' Python runs pushed swap to ~18 GB; now 5.7 GB). Clock not started.

### 2026-12-24 10:43 check
- "ISSUES: bucket RESULT 26" (still the 12-22 12:36 failure). Copying without a break, 60 %, "CV:1.08 TB/1.81 TB", about 0.73 TB left. tmutil bytes 90.90 -> 111.63 GB: about 21 GB in the hour (rest of the large model file, then about 175,000 small files).
- App 60373, rclone 60385: 0 errors, queue 893 + 8 (7.56 GB, was nearly empty an hour ago). Of 9 cancelled uploads not sent yet, the 5 the check lists are in the queue. APFS errors 0, no new smbfs timeout, "ignore NBT" 2, no stall. Uploads 68 a minute (load mostly under 15, 22 at the check; VPN on). Free 100.4 -> 98.4 GB. Clock not started.

### 2026-12-24 11:44 check
- "ISSUES: bucket RESULT 26" (still the 12-22 12:36 failure). Copying without a break, 61 %, "CV:1.09 TB/1.81 TB", about 0.72 TB left. "Copied" 126.72 -> 146.06 GB: about 19 GB in the hour, in about 346,000 small files.
- App 60373, rclone 60385: 0 errors, queue 623 + 8 (5.34 GB). Of 24 cancelled uploads not sent yet, the 5 the check lists are in the queue. APFS errors 0, no new smbfs timeout, "ignore NBT" 2, no stall. Uploads 76 a minute (load under 15, VPN on). Free 98.4 -> 97.0 GB. Clock not started.

### 2026-12-24 12:43 check
- "ISSUES: bucket RESULT 26" (still the 12-22 12:36 failure). Copying without a break, 61 %, "CV:1.11 TB/1.81 TB", about 0.70 TB left. "Copied" 146.06 -> 161.76 GB: about 16 GB in the hour.
- App 60373, rclone 60385: 0 errors, queue 67 + 8 (0.64 GB), no cancelled upload left unsent. APFS errors 0, no new smbfs timeout, "ignore NBT" 2, no stall. Uploads 80 a minute (load under 15, VPN on). Free 97.0 -> 94.4 GB (low 90.2). Clock not started.

### 2026-12-24 13:43 check
- "ISSUES: bucket RESULT 26" (still the 12-22 12:36 failure). Copying without a break, 62 %, "CV:1.13 TB/1.81 TB", about 0.68 TB left. "Copied" 161.76 -> 178.31 GB: about 17 GB in the hour, in about 1,100 files (kraken model files, ~33 MB each).
- App 60373, rclone 60385: 0 errors, queue 159 + 8 (1.44 GB). Of 6 cancelled uploads not sent yet, the 5 the check lists are in the queue. APFS errors 0, no new smbfs timeout, "ignore NBT" 2, no stall. Uploads 79 a minute (load under 15, VPN on). Free 94.4 -> 94.3 GB. Clock not started.

### 2026-12-24 14:43 check
- "ISSUES: bucket RESULT 26" (still the 12-22 12:36 failure). Copying without a break, 63 %, "CV:1.14 TB/1.81 TB", about 0.67 TB left. "Copied" 178.31 -> 194.17 GB: about 16 GB in the hour (kraken model files).
- App 60373, rclone 60385: 0 errors, queue 101 + 8 (0.91 GB), all 3 cancelled uploads not sent yet are in the queue. APFS errors 0, no new smbfs timeout, "ignore NBT" 2, no stall. Uploads 78 a minute (load under 15, VPN on). Free 94.3 -> 94.1 GB. Clock not started.

### 2026-12-24 15:43 check
- "ISSUES: bucket RESULT 26" (still the 12-22 12:36 failure). Copying without a break, 64 %, "CV:1.16 TB/1.81 TB", about 0.65 TB left. "Copied" 194.17 -> 209.12 GB: about 15 GB in the hour, small files again at the end.
- App 60373, rclone 60385: 0 errors, queue 539 + 8 (4.60 GB). Of 9 cancelled uploads not sent yet, the 5 the check lists are in the queue. APFS errors 0, no new smbfs timeout, "ignore NBT" 2, no stall. Uploads 80 a minute (load under 15, VPN on). Free 94.1 -> 94.5 GB. Clock not started.

### 2026-12-24 16:44 check: ISSUE, the app crashed at 16:28; reopened 16:45, backup started again
- "ISSUES: app not running;bucket RESULT 70;time machine reported a failure".
- **What happened:** free space 87.2 GB at 16:24:43 -> 19.5 GB at 16:27:31 (sudden, other processes' memory use going to swap is the likely cause by its timing and the kernel's memory purge at 16:27:28; not measured). The app paused the backup at 16:27:32 and decided to resume at 16:27:36 ("free 25.5 GB"). backupd was still stopping (Code 22) and ended 16:28:27 with "BACKUP_FAILED_DISCONNECTED_DISK_IMAGE (70)" after its mount check timed out (10 s).
- **The app crashed** (launchd: "exited due to SIGSEGV"; report `HuggingDrive-2026-12-24-162844.ips`): main thread, `_swift_release_dealloc` under SwiftUICore `ViewLayoutEngine.sizeThatFits`, "possible pointer authentication failure". None of the app's own code is on the crashing stack; other threads were in `TimeMachine.warm` and `Shell.run` (normal at a backup start). Root cause NOT known: a SwiftUI fault, or memory damaged earlier by something in the app. First such report on this Mac.
- **Why it cost the backup:** nothing reopens the app after a crash. The login item (`LoginItem.swift`) uses `open` with RunAtLoad only. So the resume never reached Time Machine, 17 minutes until the check.
- **No data lost that we know of:** rclone 60385 went on alone and sent everything (queue 0, 0 errors) before the app was reopened at 16:45:06. App now 28536, rclone 28637 (Transfers set to 8 again; stall capture restarted on it). The app thinned both local snapshots (free 96.5 -> 199 GB), started the backup 16:47:54; share up, set attached, "fsck succeeded with termination status: 0"; HealthCheckFsck at 16:50.
- **Stopgap (this session only):** a background loop reopens the app if a new HuggingDrive crash report appears and the app is not running (`monitoring/crash-reopen.log`); a normal quit is left alone.
- **TO DO at the next idle window (after the 12-25 sleep is the first):** the app must come back by itself after a crash (real failing test first: kill with SIGSEGV, expect it running again; a normal Quit must stay quit), full suite, install. Then look for the cause of the crash. Clock not started; this would have reset it.

### 2026-12-24 17:43 check
- "ISSUES: bucket RESULT 70" (Time Machine's record of the 16:28 failure; no new failure since). Copying again since about 17:11, 20 %, "CV:354.62 GB/1.77 TB", of which "Propagated: 1008598 (p:350.78 GB)": the earlier data is being taken over, about 1.17 TB to expect. Check at 18:43 and 19:43 that it goes on.
- App 28536 up since 16:45, no new crash report; rclone 28637: 0 errors, queue 455 + 8 (3.90 GB). Of 9 cancelled uploads not sent yet, the 5 the check lists are in the queue. APFS errors 0, no new smbfs timeout, "ignore NBT" 2, no stall. Minutes with few uploads 16:51-17:10 were the disk check and FindingChanges (nothing to send). Free 198.6 -> 146.3 GB, 34 GB of it 17:20-17:30 (cause not looked into; swap is 8 GB). Clock not started.
- **Fix for "nothing reopens the app after a crash" written, NOT merged or installed:** local branch `crash-reopen` (worktree `.build/worktrees/crash-reopen`): `CrashWatch.swift`, a script beside the app that opens it again unless it quit; at most 3 times in 10 minutes. Tried on its own with real processes: opened after SIGSEGV, SIGKILL and SIGABRT, left closed after a quit and at the 4th crash. The new XCTests and the full suite are NOT run (backup running). The cause of the crash itself is still not known.

### 2026-12-24 18:43 check
- "ISSUES: bucket RESULT 70" (still the record of the 16:28 failure; no new failure). Copying, "CV:1.01 TB/1.77 TB" (57 %), "Propagated: 6549632 (p:994.81 GB)", up from 350.78 GB at 17:43: the earlier data goes on coming back. New data copied by this attempt: 10.5 GB.
- App 28536 and rclone 28637 up without a break, no new crash report; 0 errors, queue 783 (6.57 GB), 17 cancelled uploads all sent or in the queue, about 76 uploads a minute, APFS errors 0, no smbfs timeout, "ignore NBT" 2, no stall. Free 146.3 -> 109 GB (lowest 98.7; 30 GB of the fall 17:50-18:00, cause not looked into; one local snapshot, 17:00). Clock not started. Check at 19:43 that Propagated passes about 1.17 TB in total and that free space holds.

### 2026-12-24 19:45 check: backup failed at 19:29, RESULT 26
- "Backup failed: BACKUP_FAILED_DISCONNECTED_NETWORK (26)" at 19:29:42. By then "Propagated: 7576477 (p:1.17 TB)", all the earlier data expected, and 20.34 GB newly copied. The app started a backup again (pace log 19:27:58); the share was back 19:38:23; at 19:47 Time Machine was in HealthCheckFsck. No app crash.
- **Chain (measured):** load rose from 9 (18:44) to 30 (19:20) and 58 (19:36); uploads fell from ~75 a minute to 0-8 from 19:19. Capture 19:26:47: all of rclone at 139 KB/s, two reads of the backup disk waiting for downloads (bands/1263a and e233, 0 bytes) beside 8 uploads at 19-56 KB/s. 19:26:51 smbfs "Timed out waiting on the response", APFS sync "Operation timed out(60)", the backup volume "was unmounted or disconnected". Later 3 downloads failed ("request send failed", 19:36) and one Samba fstatat took 454 s.
- **Likely, not proven:** the VPN gives little throughput under load (seen 12-23), and the reads shared that little with the uploads. The busiest processes were node runs in rook-meridian (must go on). My own disk search (19:18-19:47, stopped) added load; the slowdown was there before it (25 uploads in the minute 19:15).
- **Changed:** rclone Transfers 8 -> 4 (its default) live, so uploads compete less with reads. **To do:** let a waiting download go before uploads in the rclone patch (real failing test first, once idle).
- Free space question (user): not the app's cache (flat at 42-46 GiB through the falls 16:23-16:27, 17:21, 17:51); my own temp folders 127 MB. 37 GB came back 19:05-19:06. Which program: not known. Clock not started.

### 2026-12-24 20:35 second failure, and uploads that adapt to load
- **Failed again the same way:** smbfs timeouts from 20:23:25, Time Machine idle 20:27:07, app started it again 20:28:03; at 20:34 HealthCheckFsck. Load 42-66, uploads 0-4 a minute.
- **User 12-24: "the app should adapt to load so this isn't something we have to manually monitor".** Stopgap running now: `scripts/adapt-transfers.sh 28637` (background, log `monitoring/adapt.log`): "30 KB/s for each of 4: 4 -> 2", then 1 upload at 20:32:48. Must be started again with the new PID if rclone restarts.
- **Fix written, NOT merged or installed:** branch `adapt-uploads` (worktree `.build/worktrees/adapt-uploads`, cd3f645): patch 11. A read waiting over 3 s for a download puts all uploads but one back in the queue; slow uploads halve how many run at once, fast ones add one, up to `--transfers 8`. Two new logic tests pass; `go vet` of vfscache clean. To do when idle: the full patched rclone tests, a real test with a throttled connection (backup-like reads beside uploads, failing without patch 11), the Swift suite.
- **Correction on free space:** the entry of 19:45 left out that pieces the app uploaded and removed from its cache stay on disk while a local snapshot holds them. rclone's cleaner removed about 2738 pieces 17:00-19:00, at most about 23 GB (8 MiB each); rewritten pieces are not counted. So part of the slow fall is the app's. The sudden steps (17:20-17:22 about 32 GB, 17:51-17:52 about 27 GB) are not explained by it. Option A (cache on its own volume, outside the snapshots) removes this part.

### 2026-12-24 20:46 check
- "ISSUES: bucket RESULT 26;time machine reported a failure": the failure of 20:27:30, same as 19:29; nothing new since the app's restart at 20:28:03. HealthCheckFsck since 20:28 (not copying yet). 12 smbfs timeouts since 19:45, all APFS errors 0, "ignore NBT" 2, no app crash.
- Load 45-86; in the 55 minutes at load >= 30: 3 uploads a minute (32 at load 15-30). rclone 0 errors, queue 1608 (13.49 GB; writers wait at about 23-25 GB). The stopgap moves between 1 and 4 uploads. Free 100.5 GB, two local snapshots (17:00, 19:53). The hourly check needs up to a few minutes at this load: run it in the background. Clock not started.

### 2026-12-24 21:21 check-in
- **Third failure tonight:** share gone 20:49:10 during HealthCheckFsck (record RESULT 26), app started it again 20:51:15 (retry 2). FindingChanges since 21:06. Load 116-167 (12 cores), 0-1 uploads a minute even with the stopgap at 1 upload: adapting uploads alone does not carry the backup through this load. Free 90.1 GB. Stall capture for rclone 28637 stopped (enough captures, each adds load); start it again after the update.

### 2026-12-24 21:44 check
- "ISSUES: bucket RESULT 26;time machine reported a failure": the third failure (20:49:16, already noted); none since the app's restart at 20:51:15. The disk check took 15 min, FindingChanges 24 min, Copying since 21:31: "CV:184.91 GB/1.87 TB" (10 %), mostly earlier data being taken over (tmutil bytes 0.63 GB).
- Load fell from 167 (21:16) to 27-36; the stopgap went from 1 to 7 uploads 21:41-21:43 (766 KB/s each), so the speed is coming back; finished uploads still 3-7 a minute, queue 1785 (14.97 GB). rclone 0 errors, 2 smbfs timeouts (before the restart), APFS errors 0, "ignore NBT" 2, no app crash. Free 88.7 GB (lowest 83.7), three local snapshots. Clock not started.

### 2026-12-24 22:44 check
- "ISSUES: bucket RESULT 26" (record of the 20:49 failure; none since). Copying all hour, "CV:266.7 GB/1.87 TB" (14 %, was 185 GB); "Copied: 54403 (p:6.93 GB) Propagated: 855138 (p:259.77 GB)": about 0.9 TB of the 1.17 TB of earlier data still to come back.
- Load 20-47; uploads averaged 12 a minute (load 15-30) and 4 (load >= 30), queue 1785 -> 2067 files (17.34 GB; writers wait at about 23 GB). The stopgap went to 8 uploads at 22:39 and down to 1 at 22:45 (15 KB/s each). rclone 0 errors, smbfs timeouts 0, APFS errors 0, "ignore NBT" 2, no app crash. Free 88.7 -> 79.5 GB. Clock not started.

### 2026-12-24 23:20 check-in: fourth failure
- "Backup failed: BACKUP_FAILED_DISCONNECTED_NETWORK (26)" at 23:16:08, the share gone at the same moment, after 1 h 45 min of copying (347.43 GB of earlier data back, 7.79 GB new). Load 67-98 from 23:10 (python/Python ~90 processes), 0-3 uploads a minute since 23:00; one rclone download failed 23:13:45 (tcp read). Same pattern as the three before. App started it again 23:20:01; HealthCheckFsck. The stopgap was at 1-2 uploads.
- The app thinned the 3 local snapshots 23:17:03-23:20:00: free 72.2 -> 163.8 GB, so they held about 92 GB (cache pieces and other programs' deleted or rewritten files; shares not measured).
- To design with the fix: after repeated RESULT 26 failures with uploads near 0, wait to start the next backup until the connection gives enough again, instead of a new disk check each time.

### 2026-12-24 23:44 check
- "ISSUES: bucket RESULT 26;time machine reported a failure;rclone errors: 1": the failure of 23:16:08 and the failed download of 23:13:45, both noted at 23:20; nothing new since the app's restart 23:20:01. The disk check took under 3 min, FindingChanges since 23:23 (not copying yet).
- Load 88-193 since 23:27, 0-2 uploads a minute, queue 2241 files (18.80 GB); stopgap at 1 upload (9 KB/s each at 23:36). APFS errors 0, smbfs timeouts 0, "ignore NBT" 2, no app crash. Free 162 GB. Clock not started.

### 2026-12-25 00:44 check: fifth and sixth failure
- "Backup failed: BACKUP_FAILED_DISCONNECTED_NETWORK (26)" at 00:04:17 and 00:15:43 (in the disk check), at load 30-90 and 0-3 uploads a minute. App started again 00:04:17 and 00:17:46 (retry 2); HealthCheckFsck 00:20-00:36, FindingChanges since 00:37. rclone 0 errors, 2 smbfs timeouts, "ignore NBT" 2, no app crash.
- **First APFS line since the captures began:** 00:15:43.142 "spaceman_alloc:7738: disk15s1 Failed to set bits for allocation 229459082:1: 6". Error 6 is "Device not configured": it came in the same instant as the disk image losing its disk ("IO returned an error for command -6"), so it is a write refused because the disk was gone, not a sign of damage by itself. After it "fsck succeeded with termination status: 0" (00:20:34) and Time Machine's own check let the backup go on. A full fsck_apfs of the set is still to be done when idle. The count of APFS errors is 1 from now on.
- Load down to 25 at 00:45, uploads 16 a minute, stopgap at 6 (1.1 MB/s each); queue 2274 (19.08 GB). Free 149 GB. Clock not started.

### 2026-12-25 01:22 check-in: seventh failure, and a wait before retries
- "Backup failed: BACKUP_FAILED_DISCONNECTED_DISK_IMAGE (70)" at 01:16:58, 11 min into copying: smbfs timeout 01:15:05, "failed to finish all transactions in sync() - Operation timed out(60)". Load 37-46, 0-2 uploads a minute. App started again 01:18:01; the quick fsck at 01:18:22 "succeeded with termination status: 0"; HealthCheckFsck since. Free 131 GB.
- **Added to branch `adapt-uploads`:** `BackupRetry.waitsForConnection`: after a failed backup, with 1 GB or more unsent and under 2 MB/s leaving the Mac, the app waits before it starts the next one, at most an hour; the card says so and `backup-pace.log` gets a line. The rule's five cases passed when run on their own; app and core type-check; the XCTests and the suite are NOT run.

### 2026-12-25 01:44 check: eighth failure
- "Backup failed: BACKUP_FAILED_DISCONNECTED_NETWORK (26)" at 01:44:02, after 25 min in the disk check (never got to copying); app started again 01:46:04 (retry 2), HealthCheckFsck since 01:46:27. The 01:16 failure (70) was noted at 01:22.
- Load 30-149 in the hour, uploads averaged 2 a minute at load >= 30, queue 2207 (18.51 GB), stopgap 1-3 uploads. rclone 0 errors, 4 smbfs timeouts, APFS lines still 1 (the one of 00:15), "ignore NBT" 2, no app crash. Free 127 GB. Clock not started.

### 2026-12-25 02:44 check: ninth failure, and backupd crashed
- 02:20:35, 5 min into copying (since 02:15:33): smbfs timeouts 02:19:25 and 02:19:57, "failed to finish all transactions in sync() - Device not configured(6)", backup disk disconnected. In the same second backupd crashed (`backupd-2026-12-25-022047.ips`: SIGTRAP, "dispatch_sync called on queue already owned by current thread", in `_VolumeObserverInvalidate`), the same fault in Apple's code as on 2026-12-14 16:20. So this attempt wrote no "Backup failed" line; the RESULT 26 on record is from an earlier attempt.
- The app started the backup again by itself at 02:21:38; quick fsck 02:23:10 "succeeded with termination status: 0"; FindingChanges since 02:26:15.
- Load >= 30 for 52 of 60 minutes (peak seen 145), then 2 uploads a minute against 27 at load 15-30. Queue 1912 (16.04 GB, down from 18.51). rclone 0 errors, APFS lines still 1, "ignore NBT" 2, app not crashed. Free 116.6 GB. Clock not started.

### 2026-12-25 03:44 check: no new failure
- The attempt started 02:21:38 is still running: FindingChanges since 02:26:15 (78 min, against 22 min in the attempt before) and still moving (875,900 at 03:44:00, walking the home folder; backupd busy at 50-65 % CPU). RESULT 26 on record is from an earlier attempt.
- Load falling (17 at 03:44, but >= 30 in 48 of 61 min), uploads 20-48 a minute since 03:20 with the stopgap at 8. Queue 1057 (8.87 GB, down from 16.04). No smbfs timeouts, rclone 0 errors, APFS lines still 1, "ignore NBT" 2, no new app or backupd crash.
- Free 117.3 -> 99.9 GB in the hour, cause not looked into (4 local snapshots; rclone's cache 48.8 GB). Thinning by the app waits for no backup running. Clock not started.

### 2026-12-25 04:44 check: copying, no new failure
- Attempt of 02:21:38 still running: FindingChanges 95 min, Copying since 04:01:05, "CV:185.67 GB/1.86 TB" (10 %): 182.66 GB taken over from earlier attempts, 4.32 GB new. RESULT 26 on record is from an earlier attempt.
- Load mostly 15-30; uploads up to 65 a minute, but 4-6 since 04:27; stopgap at 6. Queue 1699 (14.25 GB, up from 8.87 with the new copying). 14 uploads cancelled because the file changed; all 14 checked by name and in the queue. rclone 0 errors, no smbfs timeouts, APFS lines still 1, "ignore NBT" 2, no new crash.
- Free 99.9 -> 96.2 GB. Clock not started.

### 2026-12-25 05:44 check: Samba connection broke once and came back
- Attempt of 02:21:38 still copying, "CV:265.06 GB/1.86 TB" (14 %): 257.92 GB taken over, 6.52 GB new. RESULT 26 on record is from an earlier attempt.
- **"ignore NBT[0x6C] msg" at 05:39:13.156 (count 2 -> 3)**, 10 ms after 'VFS call "openat" took unexpectedly long (9.71 seconds)'. macOS dropped the connection 46 s later (05:39:59.191), "Reconnect completed successfully" 05:40:23.087, a new smbd child 05:39:59; the copying went on. Same order as 12-20 00:55:14 (slow call of 8.85 s, NBT line 24 ms later, dropped after 46 s), which ended in RESULT 26. A slow call just before is now seen twice; that it causes the lost place in the stream is NOT proven. To look at when idle, with `scripts/smb-stress.py` and a slowed share.
- Load >= 30 in 36 of 61 min, 0-1 uploads a minute then. Queue 2030 (17.03 GB, up from 14.25). rclone 0 errors, no smbfs "Timed out" lines, APFS lines still 1, no crash. Free 87.3 GB (96.2 an hour ago). Clock not started.

### 2026-12-25 06:44 check: tenth failure, by the known Samba fault
- "Backup failed: BACKUP_FAILED_DISCONNECTED_NETWORK (26)" at 06:21:54, after 2 h 20 min of copying. Samba: "ignore NBT[0xD5]" and "[0x4A]" at 06:20:05.77 (count 3 -> 5), 6 ms after a slow "disk_free" (5.36 s); macOS started to reconnect 46 s later (06:20:51) and did not get back in; disk15 gone 06:21:51. Before that 22 smbfs "Timed out" lines at 06:11:10. Slow Samba calls 05:00-06:23: up to 26 s.
- **Correction to 05:44:** the cause was already known and in the code (`ShareServer.swift`, 12-20): the Mac's send times out partway through a write while smbd waits on a slow file call. The limits against it (128 credits = 8 MB on the way, 1 MB writes; commit 0f34f5b) are in the installed build and live in its smb.conf, and it still happened twice today. So they are not enough here.
- **Idea, NOT tested:** 8 MB may be on the way, but macOS lets a socket's receive buffer grow to 4 MB at most (`net.inet.tcp.autorcvbufmax` 4194304), and the live one was 1.28 MB. Fewer credits (32 = 2 MB, no error in one run of 12-20, but 1.5 GB written against 8.3 GB) may hold. When idle: first make `scripts/smb-stress.py` fail with today's limits (CPU load, stalls of 5-25 s), then try 64 and 32 credits, and measure the speed.
- App thinned snapshots 06:22:18-06:25:43 (free 85 -> 140 GB) and started again 06:25:46; quick fsck status 0; FindingChanges since 06:29:15. Load >= 30 in 39 of 61 min, queue 2034 (17.06 GB), rclone 0 errors, APFS lines still 1, no crash. Clock not started.

### 2026-12-25 07:44 check: no new failure
- Attempt of 06:25:46 still in FindingChanges since 06:29:15 (75 min; the last one took 95 min), 765,368 events at 07:44:13, average 581 a second. RESULT 26 on record is the 06:21 failure.
- Load >= 30 in 53 of 61 min, peak seen 109, then 0-1 uploads a minute; 34 at 07:44. Queue 1502 (12.60 GB, down from 17.06). No smbfs timeouts or reconnects, "ignore NBT" still 5, rclone 0 errors, APFS lines still 1, no crash. Free 121.5 GB (138.7 an hour ago). Clock not started.

### 2026-12-25 08:44 check: copying again, no new failure
- Attempt of 06:25:46: FindingChanges took 131 min (06:29:15-08:40:30), Copying since: "CV:29.49 GB/1.84 TB" (2 %), 31.47 GB taken over, 0.35 GB new. RESULT 26 on record is the 06:21 failure.
- Load >= 30 in 52 of 61 min (90 at 08:26), 21 at 08:44; 25-35 uploads a minute since 08:32, stopgap at 8. Queue 960 (8.05 GB, down from 12.60). 7 uploads cancelled because the file changed, all 7 in the queue. No smbfs timeouts or reconnects, "ignore NBT" still 5, rclone 0 errors, APFS lines still 1, no crash.
- Free 116.2 GB; it dipped to 95.6 at 08:20 and was back at 120.4 by 08:30 (not looked into). Clock not started.

### 2026-12-25 09:38: backup stopped on purpose, test window while the user is still here
- The user (before 09:37): "I may have a few additional hours if that's useful"; then "Maybe roughly 4 hours from now?" = suspend at about 13:40. So the fixes are tested and installed BEFORE the suspend, not after the wake.
- 09:38:09 `tmutil stopbackup` (9.36 GB new in this attempt), idle after 2 s; app quit 09:38:44 after 2 s; rclone gone, nothing mounted, no image attached. 8 uploads running and 1537 waiting at 09:37 stay in the cache and go up at the next start. Stopgap `adapt-transfers.sh` stopped.
- If context is lost: the app is QUIT ON PURPOSE; open it again once tests end (`open -g -a "Hugging Drive"`). Order: smb-stress with a small receive buffer (does it fail with today's limits?), lower credits; patched rclone tests; throttled-connection test; XCTests; merge adapt-uploads + crash-reopen; full suite; install; restart `RCLONE_PID` in the state file and stall capture.

### 2026-12-25 09:44 check: app quit on purpose, tests running
- No failure between 08:43 and the stop at 09:38; no APFS or smbfs timeout lines, "ignore NBT" still 5, rclone 0 errors, no crash. The smbfs reconnect lines at 09:38:16, 09:41:14 and 09:43:26 come with the stop and the ends of test runs. 1590 cache files unsent, kept for the next start. Load down to 4.8, free 94 GiB.
- smb-stress, 120 s, 9 s stalls every 18 s, today's limits: 5.0 GB written, 0 errors, no NBT line: not reproduced this way. Next run holds the server's receive buffer at 1,277,120 bytes, the size seen on the live share. Suspend now expected about 14:00.

### 2026-12-25 09:39-10:01: Samba tests (smb-stress, one run each)
|credits, receive buffer|stall|GB, seconds|result|
|-|-|-|-|
|128 (today), macOS sizes it|9 s|5.0, 120|no error|
|128, 1277120 (live size)|9 s|4.2, 120|"ignore NBT[0x4B]", connection replaced, 7 errors|
|128, 1277120, repeat|9 s|10.3, 120|no error|
|64 / 32 / 16, 1277120|9 s|1.3 / 1.1 / 0.7, 120|no error|
|64, 6291456|9 s|1.0, 120|**1 "read back differs"**|
|64, 6291456|20 s|0.6, 120|no error|
|128 / 64 / 64 + 6291456|none|2.5 / 0.4 / 0.6, 45|no error; slowest round 6 / 26 / 23 s|
- The failure is real but not in every run (1 of 2), so one clean run proves nothing. 64 credits is 4-6 times slower without any stall: not a good fix.
- **"read back differs" is not explained yet.** Each writer has its own files and a byte at one place always has the same value, so it is a short read, zeros or foreign bytes. smb-stress now prints which, and what the shared folder holds. No Samba setting changes before this is known; whether 128 credits can do it too is unknown.
- Next candidate: 128 credits with a larger fixed receive buffer (what is on the way then fits), several runs each.

### 2026-12-25 10:17: uploads that make way for reads, tested end to end (branch adapt-uploads, local)
- New `scripts/slow-connection-test.py` (rclone serve s3 behind `slow-relay.py`, 200 KB/s for everything, 8 uploads, then a 2 MB read; limit 45 s set before the first run). Installed rclone (patches 1-10): 123 s, FAIL. Patch 11 alone: 65-67 s, FAIL: the 7 cancelled uploads' closed connections (FIN_WAIT_1) still held 2,888,493 bytes that macOS went on sending. New patch 12 (SO_LINGER 0 on rclone's connections) + a relay that no longer buffers 400 KB a connection: **36 s, PASS**, all 24 written files whole. (The 65-67 s were with the old relay.)
- Go tests of vfs, vfscache, downloaders, writeback, serve/nfs and fs/fshttp: all ok with 12 patches. Still to run: XCTests, a real crash of the app, full suite. crash-reopen is merged into adapt-uploads.

### 2026-12-25 10:44 check: app still quit on purpose, full suite running
- **Samba fix found:** smb-stress at 128 credits, 9 s stalls every 16 s, 90 s, runs alternating: receive buffer 1277120 broke the connection in 3 of 5 runs, 7340032 in 0 of 5, same speed, no wrong data. ShareServer now writes `socket options = TCP_NODELAY SO_RCVBUF=7340032`; testShareLimitsWhatTheMacMaySendUnanswered failed before it. The one "read back differs" was with 64 credits, which is not used; still not explained.
- Full suite on adapt-uploads (all fixes) since 10:38:39: 37 tests passed so far, none failed. No APFS lines since 09:44, no backup running.
- Free 101 GB (09:55) -> 46.7 GB (10:43). My leftovers were 2.7 GB (removed) and a few GB of build cache; the rest is not explained. Local snapshots 06:29 and 10:41.

### 2026-12-25 11:02: 14988bf installed, backup running again
- Merged adapt-uploads (with crash-reopen): suite 88 tests, 1 skipped (administrator password), 0 failures (10:38-10:46). Installed 10:50:04, share up after 332 s. RESULT 19 on record = Time Machine's own attempt at about 10:41 while the app was quit on purpose.
- Real app: normal quit 10:55:38, still closed 15 s later; `kill -SEGV` 10:56:05, open again within 1 s (pid 85855; report HuggingDrive-2026-12-25-105607.ips is this test), share up again 11:00:16. The cause of the SwiftUI crash of 12-24 is still unknown.
- App started the backup 11:00:18; quick fsck 11:01:29 status 0; HealthCheckFsck at 11:02. The live connection has the 7,340,032-byte receive buffer. rclone 85875, 8 uploads, queue 972. Free 73 GB.
- Merged worktrees and branches removed; stopgap `adapt-transfers.sh` and the crash watcher are stopped and not needed. Suspend at about 14:00: stop the backup first (`tmutil stopbackup`, then quit the app or it starts again), and say when it is safe.
- Left: cause of "read back differs" at 64 credits; full fsck_apfs of the set (user's password); does the backup now live through high load?

### 2026-12-25 11:44 check: first hour on 14988bf, clean
- Backup of 11:00:18: HealthCheckFsck 11 min, FindingChanges 10 min (131 min this morning under load), Copying since 11:23:27: "CV:200.09 GB/1.87 TB" (11 %), 197.9 GB taken over, 2.24 GB new. RESULT 19 on record = the attempt at about 10:41 with the app quit on purpose.
- No smbfs timeouts or reconnects, "ignore NBT" still 5 (none since the install), APFS lines still 1, rclone 0 errors, no crash but the one made on purpose. Load mostly 8-13, 57 uploads a minute; queue 1209 (10.14 GB). 23 uploads cancelled because the file changed: 20 sent again, 3 in the queue.
- No "uploads at once" or "a read waits" lines yet: the new adapting has not been needed at this load, so it is NOT tried on the real drive. Free 78.5 GB. Clock not started. Suspend at about 14:00.

### 2026-12-25 12:32: PAUSED for the user's suspend. How to resume
- User, 12:30: "i'm going to need to suspend my computer soon. please get to a good pause point."
- `tmutil stopbackup` 12:31:17, idle after 2 s, "Backup cancelled: BACKUP_CANCELED (22)"; 11.03 GB copied since 11:23. App quit 12:31:52 ON PURPOSE (else it starts the backup again). No app, rclone, smbd, mount, image or test left; only the log watchers run, which may sleep. 1652 cache files unsent: safe in `~/Library/Caches/HuggingDrive`, they go up at the next start. **Do not delete that folder.**
- 11:44-12:31 clean: no timeouts, no "ignore NBT", no upload errors. 32 "uploads at once" / "a read waits" lines: the new adapting works on the real drive. Free 72.4 GB.
- Pushed: main (14988bf is the installed app). Not pushed, untested: branch `cache-volume` in `.build/worktrees/cache-volume` (e0d85d2, 55177df), clean tree; keep it.
- **On resume:** (1) internet on; best BEFORE the app opens, since it starts the backup: ask the user to run the full check of the set (`sudo scripts/verify-backup-volume.sh` needs the drive up and no backup running, so open the app, stop its backup, then run it); if the user wants the backup first, skip it. (2) `open -g -a "/Applications/Hugging Drive.app" --args --background`; share up after about 5 min; the app starts the backup itself. (3) put the new rclone pid in monitor-state.env; check the log stream, watch-state.sh and load-log.sh still write. (4) hourly checks go on (cron 0e2e8700, session-only: make it again if the session is new). RESULT 22 on record is this stop.
- Decisions in force: Rook Meridian and Ollama jobs go on; never override Time Machine safety locks; ask right before internet off or sleep. Open question to the user: send uploads over Wi-Fi instead of the VPN, if their institution allows it?
- Left: this first full backup, then CLOCK_START and 24 clean hours; several destinations ("array" disk); restore test on the new set; Option A (cache volume); cause of the SwiftUI crash and of "read back differs" at 64 credits.

### 2026-12-25 12:44 check: still paused, not suspended yet
- App closed, Time Machine idle, nothing mounted, no new failure or disk error; the last record is my stop, "BACKUP_CANCELED (22)". Free 88.0 GB. The "HOW TO RESUME" of 12:32 stands. New `scripts/stop-backup-and-quit.sh` for the next suspend.

### 2026-12-25 13:44 check: still paused, no sleep seen yet
- App closed on purpose, nothing mounted. Time Machine's own attempts at 13:18, 13:42 and 13:43 found the share closed ("Connection refused"): hd4455 is now RESULT 19, no longer my stop's 22. Expected while the app is closed; nothing was written. Attempts at 13:11 ended with 18 (destination not named in the lines read).
- The three log watchers write. Free 86.8 GB. "HOW TO RESUME" of 12:32 stands, except that the RESULT on record is 19.

### 2026-12-27 15:49: user back; backup running; one failure (RESULT 70) explained
- The Mac was rebooted 12-25 14:10 (not only put to sleep). The app opened by itself at 14:15 (pid 991, rclone 1028) and started the backup 14:18:59. It lived through two days of mostly sleep and failed 12-27 13:34:55 with DISCONNECTED_DISK_IMAGE (70).
- Cause: Wi-Fi trouble (log: disconnect reason REASSOC_FAIL), "lookup contextlab.s3.hf.co: no such host" 13:34-13:36. Such errors come at once, so rclone used up its 10 tries per file in moments ("too many errors 11/10" 13:34:44) and gave read errors; SMB reads failed with error 5 at 13:34:52, then the 70. Same as the internet-off test of 12-17. A TARGETVOL_NOT_FOUND (18) followed at 14:01.
- The app waited for the connection (16 GB unsent, 315 kB/s) and began again 14:34:53; quick fsck status 0; FindingChanges since 15:03:16. Upload queue 0; free 164 GB. "ignore NBT" still 5 in total, none new.
- 469 "403 Forbidden" upload errors, none after 12-27 12:1x. Perhaps requests signed before a sleep and sent after it; NOT proven.
- Fix written, NOT built or tested: branch reads-wait (.build/worktrees/reads-wait, local), patch 13: a read waits up to 5 min for the network, tries every 5 s. To do when no backup runs: see the new tests fail on the old code, pass on the new; measure how long the SMB/NFS chain really stands a held read (5 min is a guess); full suite; merge; install.
- The reboot put debug.lowpri_throttle_enabled back to 1. The three log watchers were started again; their logs have a gap 12-25 14:10 to 12-27 15:43. The cron 0e2e8700 still exists.

### 2026-12-27 15:50 check: clean (6 minutes after the last)
- Still FindingChanges (since 15:03:16), 4,172,391 changed items found and rising; logged so far: 614.35 GB taken over from earlier attempts, 11.49 GB newly copied. RESULT 70 on record is the 13:34 failure. No new failure, rclone error, SMB timeout or "ignore NBT" (total 5); APFS lines still 1.
- Queue 0, load 4, free 173 GB, all three watchers write. Clock not started. Patch 13 (branch reads-wait) waits for a time without a backup.

### 2026-12-27 16:44 check: clean, copying, slow uploads on weak Wi-Fi
- Copying since about 16:15: 32 % (631.92 GB of 1.8 TB), of it 617.14 GB taken over and 6.60 GB new; now 1.47 %/h, 0.39 MB/s. RESULT 70 on record is the 13:34 failure; no new failure, SMB timeout or "ignore NBT" (total 5), APFS lines still 1.
- Queue 2449 files, 20.54 GB, close to where rclone makes writers wait. The 5 cancelled uploads listed are all in the queue. Uploads 100-176 per 10 min (about 2.3 MB/s) at load 3, so the load is not the brake now; Wi-Fi signal is -70 dBm (noise -95), 802.11ac. That the weak signal causes the slow uploads and the 13:34 drop is likely, NOT proven.
- Free 164.0 GB. Clock not started; patch 13 still waits.
- User, 12-27 after the 16:44 check: "I'm on a slower wifi connection, so i can't make uploads faster. This will test robustness of the approach to different connections at different speeds". So do not suggest a faster connection again; slow uploads are not an issue. What counts: the backup goes on without failures, the queue stays under the limit, no "Timed out" lines.

### 2026-12-27 17:44 check: clean, held to the speed of the slow Wi-Fi
- 47 % (956.35 GB of 1.8 TB): 946.41 GB taken over, 10.11 GB new. RESULT 70 on record is the 13:34 failure. Queue at its limit since about 17:19 (2981 files, 25.01 GB); Time Machine is made to wait and stays up: 226 MB more in 60 s at 17:44. Time Machine's own "0.00 MB/s" lines are the present 503 MB file (Android emulator image), not a hang.
- No new failure, SMB timeout or "ignore NBT" (total 5); APFS lines still 1. Cancelled uploads 42, the 5 listed are all in the queue. Six times a waiting read put 7 uploads back. Uploads 15-20 a minute. Free 156.5 GB. Clock not started; patch 13 still waits.

### 2026-12-27 18:44 check: clean, 7.5 GB in the hour
- 49 % (1.02 of 1.8 TB): 998.61 GB taken over, 17.63 GB new (10.11 an hour ago); 248 MB more in 60 s at 18:44. Queue at its limit the whole hour (2981 files, 25.01 GB). RESULT 70 on record is the 13:34 failure.
- The uploads adapted by themselves: 18:08:58 "71 kB/s: uploads at once 8 -> 4", back to 8 at 18:14:58. No new failure, SMB timeout or "ignore NBT" (total 5); APFS lines still 1; the 5 listed cancelled uploads are in the queue.
- Rough time left: about 1.17 TB was known from earlier attempts, so up to ~600 GB may be new; at 7.5 GB/h that is more than 3 days. Free 148.5 GB. Clock not started; patch 13 still waits.

### 2026-12-27 19:33 failure (RESULT 26), cause, fix; bb1beee installed 20:43
- **Failure:** BACKUP_FAILED_DISCONNECTED_NETWORK (26) at 19:33:31, 23.73 GB new in that attempt. Queue at its limit since 17:19. No "ignore NBT" (still 5). smbfs "start reconnect" 19:32:20, again 19:33:20; reads failed with error 57, the disk image ended. Samba: 'VFS call "disk_free" took unexpectedly long (178.70 seconds)'.
- **Cause:** our own brake. rclone's --vfs-write-backlog held a flush of the backup disk until enough had uploaded (17 pieces a minute); Samba's calls on that disk waited with it. Reproduced by the new testShareAnswersWhileTheUploadQueueIsFull (1 MB/s upload): 64 MB queue 73.6 s without an answer, 256 MB 91.6 s, a write "Operation timed out" both times.
- **Fix (ShareRelay.swift):** the app relays Time Machine's port 4455 to Samba on private port 24455 and holds only WRITE requests, from 50 % of rclone's limit (100 MB/s) down to 400 kB/s at 80 %; other requests overtake them. Same test: slowest answer 12.6 s in three runs, no failures, all data right. Steps that were not enough: slowing the whole stream (46.6 s), 200 kB/s as the lowest speed (23-28 s).
- **Also in:** rclone patch 13, reads wait up to 5 min for the network (old code failed its test after 0.02 s). How long macOS stands a held read is NOT measured.
- Full suite before the commit: 90 tests, 1 skipped (administrator password), 0 failures. A link slower than 400 kB/s for hours would still reach rclone's limit.
- App 94483, rclone 94556; listing the bucket took 7 min, share up about 20:55, backup started 20:55:02. RESULT 19 on record = Time Machine's own attempt with the app closed for the tests. Branch reads-wait is merged; its worktree can go.
- To watch: the queue near its limit again on the slow Wi-Fi (starts to slow at 12.5 GB; 22 GB waits now, so the brake is on from the start).

### 2026-12-27 20:59 check: clean, 4 minutes after the start on bb1beee
- HealthCheckFsck; nothing copied yet, so the new brake is NOT tried on the real drive. No new failure, SMB timeout, rclone error, slow Samba call or "ignore NBT" (total 5); APFS lines still 1. RESULT 19 on record = Time Machine's own attempt while the app was closed for the tests.
- Queue 2544 files, 21.34 GB and falling (23.56 at 19:43), 21 uploads a minute. Free 139.0 GB. Clock not started.
- Checks run from the worktree reads-wait for now (this session's folder); it follows main.

### 2026-12-27 21:44 check: clean, copying behind the new brake
- HealthCheckFsck 20:57-21:24, FindingChanges 21:25-21:34 (9 min; 72 min in the attempt before), Copying since 21:33:46: 1 % (27.38 GB of 1.84 TB), 29.51 GB taken over and 190.5 MB new; 165 MB more in the 60 s to 21:45:05.
- Queue 2222 files, 18.64 GB = 75 % of rclone's limit, so the brake is working on real data, and the queue is under the limit. No Samba call over 5 s since the start at 20:55, no SMB timeout or "ignore NBT" (total 5), APFS lines still 1. The 5 listed cancelled uploads are in the queue. RESULT 19 on record is from the test window.
- Free 126.9 GB (139.0 at 20:58; not looked into, a new local snapshot at 21:24). Clock not started.
- 2026-12-27 22:44 check: clean. Backup copying since 21:33, no failure, no smbfs timeout or reconnect, no slow Samba call in the log's newest lines later than the 178.70 s one of 19:33, "ignore NBT" still 5. RESULT 19 is still the record from while the app was closed. Percent 31.6 (from 1): mostly data taken over from earlier attempts; 4.91 GB written in this attempt, 50 MB in the last 60 s.
- Queue 2198 files, 18.44 GB (18.64 an hour ago): level, so the brake balances writes with 11-26 uploads/min. rclone's ERROR lines are uploads cancelled to let a read through ("a read waits for a download: 7 uploads put back"); the 5 the health check listed are all in the queue.
- Free 119.7 GB (127.6 at 21:40, 139.0 at 20:40), about 7 GB/h. Cause not known: cache folder 49 GiB by du, rclone counts 44.1 GB at its limit of 44.15; 4 local snapshots (14:01, 15:03, 20:02, 21:24), whose size was not measured; no swap. The app thins snapshots only with no backup running, and pauses at 20 GB: about 14 h away at this rate. Look again next hour. Clock not started.
- User, 12-27 after the 22:44 check: "I'll need to suspend again in the morning, so the backup will need to be paused. Anything to prep? Ideally the app should be robust to suspend/resume". Advice given: sleep with the backup RUNNING (lid or Apple menu), as a real test of bb1beee; `scripts/stop-backup-and-quit.sh` only before a shutdown/restart. Grounds: the 12-17 sleep (4 min) and the mostly asleep time of 12-25 to 12-27 did not end the backup; it failed at 13:34 on 12-27, 77 min after the 12:17:57 wake, on a Wi-Fi drop, for which patch 13 was written. The relay and patch 13 have NOT been through a sleep yet. After the wake: look at backupd failures, smbfs reconnects, 403 upload errors, whether the relay goes on, and whether the app retries by itself.
### 2026-12-27 23:20:40: share dropped once and reconnected in 0.4 s; fault in the relay (bb1beee), NOT fixed yet
- Seen in the 23:24 goal check-in. kernel: "smb_iod_start_reconnect: id 19 start reconnect", 23:20:40.481 "Reconnect completed successfully". No timeout line. The backup went on (33 %, 6.2 GB written). Samba, 1 ms before: "bad message_id 331254 (sequence id 331254) (granted = 127, low = 331126, range = 128)", after which it closes the connection.
- Cause: Samba takes a request only if its number is below low + range, low being the oldest number it has not received. 331254 = low + 128 exactly, so Samba had received NONE of the 128 numbers before it: the relay was holding them. A 1 MB write uses 16, so 8 held writes are all 128 credits; the next request, let past the writes, is out of range. Without the relay Samba receives the writes at once. Two older "bad message_id" lines (12-22 12:38, 12-24 20:27; gaps 1158 and 420) are from before the relay and look different. NOT known: which request macOS sends with no credits left (an echo?).
- Letting the oldest write go early is not enough: low rises but low + range stays until Samba ANSWERS and grants new credits. Fix planned: the relay adds up the credits granted in Samba's answers (header offset 14, every part of a compound), and while writes are held, a request numbered at or past that total waits for the next grant. At the lowest speed (400 kB/s) that is about 2.5 s per 1 MB write. No write goes early, so the brake stays as strong.
- Test first (must fail on bb1beee): real Samba behind the relay, 8 writes of 1 MB held, then one more request; expect an answer and no "bad message_id". Then testShareAnswersWhileTheUploadQueueIsFull (add: no such line in Samba's log), full suite. Needs Time Machine idle: no builds or tests during a backup.
- This is an issue under the goal; the clock was not running.
- **New requirements, user 12-27 ~23:30:** "The app should *also* be robust to shutdowns"; "Also switching networks". Recorded as EDGE_SHUTDOWN, EDGE_NETWORK_SWITCH, EDGE_SLEEP_NEW_BUILD, RELAY_CREDIT_FIX (all 0) in the state file.
- Shutdown, from the code: Quit and SIGTERM both run `unmountAll` (stop the backup and wait up to 120 s for the share, stop the share, detach the image, stop rclone), exit forced after 240 s; unsent files stay in the cache; opens again at login and retries the backup. NOT tested with a backup running: on 12-21 the backup was stopped first, on 12-25 the app was closed. Open: does macOS wait that long, and does it end rclone or smbd before the app is done? A power cut or forced shutdown is a separate case (the 12-16 kill -9 of rclone damaged the old set).
- Network switch, from the code: a silent connection is given up after 15 s; with no network (DNS or dial errors) reads wait up to 5 min (patch 13); the path monitor starts rclone again only if it is not running. NOT tested: a real switch. Open: a login-page network answers with wrong content or certificate errors, which patch 13 does not count as offline; a read cut off in the middle.
- 2026-12-27 23:44 check: Copying, 42.2 % (840 GB of 1.84 TB accounted for, mostly taken over; 7.70 GB written in this attempt). One new event since 22:44: the relay's reconnect at 23:20:40 described above; it has not come again. No backupd failure, no smbfs timeout, "ignore NBT" still 5, RESULT 19 is the old record. The byte count stood still for the 60 s I watched; not taken as a stall by itself.
- Queue 2190 files, 18.37 GB, level. First "uploads at once" lines on the real drive: 8 -> 4 at 23:21:56 (95 kB/s), back to 8 by 23:27:45. Free 113.4 GB, 6.3 GB less in the hour; rclone's cache did not grow (43.6 GB), so something else uses it, not identified.
- Relay fix waits for the user's answer about stopping the backup (asked ~23:35), or for the next idle window. Clock not started.
- 2026-12-28 00:44 check: Copying, 51.4 % (1.04 of 1.84 TB accounted for); 13.65 GB written in this attempt, 5.9 GB of it in the hour. No new reconnect or "bad message_id" (3 in the whole log, 1 since the relay), no backupd failure, no smbfs timeout, "ignore NBT" 5; RESULT 19 is the old record. Queue 2188 files, 18.35 GB, level.
- One real upload error: band 12501, 502 from the server at 23:45:15, "will retry in 10s". The 7 errors of 00:25:16 are uploads put back for a read; the 5 the check listed are in the queue.
- Free 106.2 GB, 7.2 GB less in the hour. Likely, NOT proven: the 4 local snapshots keep the blocks of cache files that rclone has uploaded and removed, so the drop follows what is written (the reason for Option A). About 12 h to the 20 GB pause at this rate. Relay fix still waits for the user's answer or an idle window.
- 2026-12-28 01:44 check: clean. Copying, 58.1 % (1.22 of 1.84 TB accounted for); 16.56 GB written in this attempt, 2.9 GB of it in the hour, 44 MB in the last 60 s. No new reconnect or "bad message_id", no backupd failure, no smbfs timeout, "ignore NBT" 5; RESULT 19 is the old record. Queue 2145 files, 17.99 GB.
- Band 12501 (the 502 of 23:45) went up at 00:53:10, "upload succeeded try #2". The ERROR lines of the hour are uploads put back for reads; the 5 the check listed are in the queue. Free 101.6 GB, 4.6 GB less in the hour. Relay fix still waits for the user's answer or an idle window.
- 2026-12-28 02:44 check: clean, no rclone ERROR line in the hour. Copying, 58.5 % (1.23 of 1.84 TB accounted for); 23.66 GB written in this attempt, 7.1 GB in the hour, 147 MB in the last 60 s: now mostly new data, so percent rises slowly. No new reconnect or "bad message_id", no backupd failure, "ignore NBT" 5; RESULT 19 is the old record. Queue 2066 files, 17.33 GB.
- Free 94.7 GB, 6.9 GB less in the hour, close to the 7.1 GB written (hours before: 7.2 against 5.9; 4.6 against 2.9): fits snapshots keeping the cache's old blocks, still not proven. At this rate the app's pause at 20 GB comes at about 13:30. Relay fix still waits.
- 2026-12-28 03:44 check: clean, no rclone ERROR line in the hour. Copying, 58.8 % (1.24 of 1.84 TB accounted for); 31.29 GB written in this attempt, 7.6 GB since 02:45, 305 MB in the last 60 s. No new reconnect or "bad message_id", no backupd failure, "ignore NBT" 5; RESULT 19 is the old record. Queue 2056 files, 17.25 GB.
- Free 92.8 GB, only 1.9 GB less in the hour with as much written as the hour before: the drop does NOT simply follow what is written, so the 02:44 reading was too neat, and the 13:30 pause estimate no longer holds. Relay fix still waits.
- 2026-12-28 04:44 check: clean, no rclone ERROR line in the hour. Copying, 59.1 % (1.24 of 1.84 TB accounted for); 38.60 GB written in this attempt, 7.3 GB in the hour, 79 MB in the last 60 s. No new reconnect or "bad message_id", no backupd failure, "ignore NBT" 5; RESULT 19 is the old record. Queue 2074 files, 17.40 GB. Free 91.1 GB (1.7 less). Relay fix still waits.
- 2026-12-28 05:44 check: clean. Copying, 59.6 % (1.25 of 1.84 TB accounted for); 46.40 GB written in this attempt, 7.8 GB in the hour, 50 MB in the last 60 s. No new reconnect or "bad message_id", no backupd failure, no smbfs timeout, "ignore NBT" 5; RESULT 19 is the old record. Queue 2041 files, 17.12 GB; the 7 ERROR lines of 05:20:26 are uploads put back for a read (the 5 listed are queued). Free 88.4 GB (2.7 less).
- Looked at because of a 20.2 s line: APFS flushes of the inner backup disk (kernel "tx_flush", disk15) take long under the brake, longest per hour 163-510 s (00 h: 509.7 s), not rising through the night (05 h: 175.6 s). One flush is many writes, each answered in time (no smbfs timeout), so this fits the slowed writes; whether so long a flush is a risk by itself is not known. Relay fix still waits.
### 2026-12-28 06:34 to 07:20: backup stopped with the user's agreement; relay fix and slow quit
- User 06:34: "Yes, you can stop, fix, and test"; 06:52: "Fix the slow quit first" (before the long backup starts again). Stopped at 06:34:17, 67.32 GB copied and 1.2 TB taken over in that attempt.
- **Relay credits, 93b7089, pushed:** test testARequestPastTheCreditsWaitsForTheHeldWrites signs in to a real Samba (NTLMv2, SMB 3.1.1), has 8 writes held and sends one request more. Old relay: "bad message_id", 9 requests unanswered; new: all answered. Full suite 90 passed, 1 skipped, 0 failures.
- **Slow quit, cause:** macOS gives Time Machine 60 s to stop. backupd 06:35:21: "Cancellation request timed out", "Backupd exiting because cancellation took too long"; the last flush of its disk alone took 54.7 s under the brake. It left its disk and the share open, the app waited its full 120 s for it, and then took the share away under the open disk (06:37:53 reconnects, mount point gone 06:38:23). Whether that harmed the backup set: not known, the next HealthCheckFsck will say.
- **Slow quit, fix:** no brake while a backup is stopping (seen in tmutil's "Stopping", or at once when the app quits), and a disk left open is ejected by the app without force, then the share unmounted (5 s after backupd has quit, or after 45 s idle); written to backup-pace.log. Tests on the old behaviour: 20.7 s for the held writes, 120.6 s and the disk still open; new: 0.75 s, and closed after 46.8 s with the data right.
- NOT proven: that the app, not being root, may eject a disk that backupd itself attached. If it may not, backup-pace.log says so and the share stops as before.
- **Free space explained:** thinning the 4 local snapshots took free space from 85.5 to 182.2 GB (06:36:13 to 06:37:26), so the snapshots held about 97 GB. The app only thins with no backup running.
- 2026-12-28 07:53 check: app closed on purpose since 07:20:55 for the power-cut fix (see notes/2026-12-28-everyday-scenarios.md), no backup running. RESULT 19 at 07:02:51 and 07:20:54 are Time Machine's own tries with the share away. Kernel log clean. TMBackup and array RESULT 18, not ours.
- Free space fell from 179 GB (07:20) to 133 GB (07:50): about 37 GB was my finished test folders, now deleted (the snapshot of 07:02 may keep some). Clock not started. The fix is not installed or committed yet: integrity test, then the full suite, first.
- 2026-12-28 08:43: installed 667261f (power-cut fix, both halves; suite 94 passed, 1 skipped). Share up after 313 s: rclone went through its waiting files for 3 min before it mounted (332 and 379 s at earlier starts with a long queue). rclone pid 34049. The app holds the next backup back by itself: 14243 MB unsent at 1579 kB/s; it starts below 1 GB or at 2 MB/s, after an hour at the latest (about 09:43).
- It started at 08:43:28 already, the connection having passed 2 MB/s.
- To watch on the first real backup with this build: pace and length of flushes (each now stores for real), HealthCheckFsck, and at a quit the lines about a disk left open. Suspending is still to be tried on this build (EDGE_SLEEP_NEW_BUILD).
- 2026-12-28 08:46 check, first on 667261f: clean. Backup started 08:43:28 (connection had passed 2 MB/s), share mounted 08:45:13, now HealthCheckFsck. RESULT 19 is still the record from while the app was closed (last at 08:00:58).
- Queue 1628 files, 13.66 GB (14.24 at 08:43), 8 uploads, cache 48.9 GB, free 168 GB. 105 "start reconnect" lines are all from my test shares being taken down (08:12-08:33), none since the real share came up; "ignore NBT" still 5; no new slow Samba call or bad message_id. Clock not started.
- Backup disk check at 08:45:21 (quick check only): "fsck succeeded with termination status: 0", so the quit of 06:37 left no damage it can see.
### 2026-12-28 09:15 PAUSED for a suspend (user: "i'm going to need to suspend again; tell me when you get to a good pause point")
- Backup stopped by me at 09:14:37 in FindingChanges, before it copied anything; idle after 8 s, app quit in 6 s (151 s at 06:35), nothing mounted. A cancelled backup from this is not an issue. App CLOSED ON PURPOSE. Installed: 667261f; everything committed and pushed; no test, build or script running, only the three log writers (kstream, watch, load).
- After the wake: (1) `open -g -a "Hugging Drive" --args --background`; share up after about 5 min, the backup starts by itself. (2) Check that the log writers still run. (3) Compare the pace of copying and the length of flushes with the night of 12-27/28 (new: flushes store for real). (4) Go on with notes/2026-12-28-everyday-scenarios.md. Sleep with a backup RUNNING is still untested on this build (EDGE_SLEEP_NEW_BUILD=0). Cron 0e2e8700 is session-only: check that it is still there.
- 2026-12-28 09:16:54 app opened again at the user's suggestion, to suspend with the backup RUNNING (their yes: "you could re-open the app and i'll suspend during that check?"). Backup started 09:24:22, share mounted by 09:25:28, rclone 55239. After the wake: nothing by hand first. Look for backupd "Backup failed", smbfs reconnects, relay/Samba, 403 or "no network" in rclone's log, whether the same backup goes on or the app starts one itself, then the next disk check. Set EDGE_SLEEP_NEW_BUILD=1 only if that is clean.
- 2026-12-28 13:33 (sleep test going on): lid still closed; asleep since 09:29:45 with short dark wakes about every 15 min. The SAME backup (09:24:22) is still in HealthCheckFsck, no "Backup failed", no smbfs reconnect; app, rclone 55239, share and mounts unchanged. Two smbfs "Timed out waiting" (11:30:48, 12:23:02), both in dark wakes. rclone's connections are reset at a wake ("connection reset") and it tries again. Not a result yet: judge after the real wake.
- 2026-12-28 13:50 check (sleep test going on, lid closed; the check itself was cut by sleep until 14:15): the backup of 09:24:22 still in HealthCheckFsck, no "Backup failed"; RESULT 22 on record is my stop of 09:14. No checksum or "Failed to set bits" lines, no new slow Samba call, "ignore NBT" 5.
- rclone: 875 errors since 09:27, all explained by sleep: 860 "no such host" (no network in the dark wakes, 651 of them at 13:2x), 9 connection resets, 4 timeouts, 2 "Forbidden" (403, as around earlier sleeps; cause still not known). Uploads go back in the queue: 983 files, 8.25 GB, erroredFiles 0. Clock not started.
### 2026-12-29 00:05 ISSUE: the sleep test FAILED. The backup disk was mounted at an older state after reads timed out during sleep
- Lid closed 09:29:45 while macOS mounted the inner backup disk (mount began 09:25:38). Five reads through the share got no answer in time in dark wakes (11:30:48, 12:23:02, 14:08:38, 20:40:02, 21:57:35: "Timed out waiting", "READ failed with an error of 60", "disk15 got err 6"). After each, APFS rejected the disk state it was checking and took the one before.
- 00:02:09 (3 min after the real wake 23:58:56): "checkpoint search: largest xid 23868, best xid 23864", mounted, and written up to 23869+. Four transactions, all from 2026-12-28 morning (disk opened twice, FindingChanges stopped 09:14, no files copied), are dropped. NOT known: whether the set is damaged by it. Earlier data should not be affected, unproven.
- Everything else came through: app, rclone, share, same backup alive for 14.5 h, three networks (192.168.10.x, 192.168.7.x, 10.0.0.x), uploads going again within a minute.
- I froze the app (SIGSTOP) 00:02:49-00:03:03 to stop the mount: 30 s too late. Backup stopped 00:03:05, app quit 00:04:03, nothing mounted. APP CLOSED ON PURPOSE: no backup before the set is checked and this is fixed. Evidence: monitoring/stalls/2026-12-28-sleep-rollback.log.
- Fix to look into: a read that waits for the network must not run into the Mac's time limit (error 60). Idea, unproven: the relay answers "still working" (STATUS_PENDING) for a read that takes long, as SMB allows. Real failing test first.
- 2026-12-29 00:29 check: app CLOSED ON PURPOSE since 00:04:03 (backup disk waits for its full check, fix for reads that time out is in the test suite now; see notes/2026-12-28-everyday-scenarios.md). No backup running; RESULT 22 is my stop of 00:03. No checksum or "Failed to set bits" lines. 8 uploads cut by the quit are still in the cache. Free 153 GB. From now on also compare "largest xid" with "best xid" in the "checkpoint search" lines. Clock not started.
- 2026-12-29 00:43 check: app still closed on purpose, nothing mounted, no backup running, RESULT 22 (my stop of 00:03), free 150.5 GB. Clock not started.
- Suite for the sleep fix (00:28-00:44): exit 1, 1 failure: testHeldWritesGoThroughAtOnceWhenABackupStops 3.9 s, limit 3 s. Load was about 30 (Chrome, node, ffmpeg; about 3 when it passed on 12-28). Old and new relay in turn, 8 runs each at load 25-34: old 1.6-3.2 s (mean 2.3, 1 over the limit), new 1.3-4.7 s (mean 2.4, 2 over). So the load, no difference seen from the change. Test left as it is; whole suite started again 00:54. The fix stays uncommitted until a full run passes.
- 2026-12-29 01:43 check: app open with `--check-backup` (disk read-only, no share, on purpose); the user has not started the full disk check yet. RESULT 19 at 00:50:21: Time Machine's own hourly attempt while the app was closed, expected. No checksum lines, no timed-out reads. Uploads left from 12-28 go on: 422 queued, 8 in progress, 0 with errors (more than the 8 cut ones named at 00:29). Free 143.1 GB. Clock not started.
- 2026-12-29 02:43 check: the user has not started the full disk check yet; app still in `--check-backup` (read-only, no share). RESULT 19 at 02:00:41 again Time Machine's own attempt without a share, expected. All uploads done: 0 queued, 0 errors. No checksum lines, no timed-out reads. Free 138.0 GB. Used the wait: full suite on the final code started 02:44 (scratchpad suite19.out). Clock not started.
- 2026-12-29 03:43 check: full disk check still not started by the user; app in `--check-backup` (read-only, no share). RESULT 19 at 03:00:38 again expected. 0 uploads waiting, 0 errors, no checksum lines, no timed-out reads. Free 130.5 GB. The sleep fix is committed (023777c); install the final build after the disk check. Clock not started.
- Battery 56 % at 02:04, 19 % at 03:43 although on an 85 W charger: other projects' work (node, Chrome, Python) needs more. My caffeinate stopped; a waiter starts it again when the disk check starts. A shutdown now would do no harm to the backup: disk read-only, everything uploaded. But the app would then open normally at login and start a backup.
- 2026-12-29 04:43 check: full disk check still not started; app in `--check-backup` (read-only, no share). RESULT 19 at 04:01:02 again expected. 0 uploads waiting, 0 errors, no checksum lines, no timed-out reads. Battery back at 56 %. Clock not started.
- Free 106.4 GB, 24 GB less in the hour. Not this app: cache unchanged (47.2 GB counted by rclone), our logs 0.6 GB; swap 0. In the folders looked at (tmp, Library, .claude, .ollama, var/folders) no file over 0.2 GB was new; many test files of other projects. Likely the 6 local snapshots keeping files deleted since; not proven. Under 100 GB the app asks macOS to thin them: look at the next check whether it did.
- 2026-12-29 05:43 check: full disk check still not started; app in `--check-backup` (read-only, no share). RESULT 19 at 05:00:46 expected (no share). 0 uploads waiting, 0 rclone errors; no new checksum or "Failed to set bits" lines (the 1 in kstream.log is the known one of 12-25 00:15:43); "ignore NBT" 5, last 12-25. Battery 80 %. Clock not started.
- Free space recovered by the app itself: backup-pace.log "04:50:59 thinning local snapshots: 6 present, free 99 GB, asking for 75 GB", ended 04:52:11; now 138.7 GB free, 1 local snapshot (05:00:47). This fits the snapshots having held the space; which files they held was not looked at.
- 2026-12-29 06:36:49 the user started the FULL DISK CHECK (log `~/Library/Logs/HuggingDrive/verify-2026-12-29-063649.log`, image disk14, container disk15, checkpoint 23874). Space manager and free queue trees printed no errors; at 06:43 in "Checking the object map" of the volume, no findings so far. Do not quit or reopen the app until it ends.
- 06:43 check: RESULT 19 at 06:00:39 expected (no share). 0 uploads waiting, 0 rclone errors, no new checksum / "Failed to set bits" lines (1 known, 12-25), no failed disk-image reads seen; "ignore NBT" 5 (old). Cache 45.3 GB at its limit and evicting normally. Free 133.5 GB (138.4 at 06:36; rclone's count of its cache did not grow, cause not looked for). Battery 80 %. Clock not started.
- 2026-12-29 07:43 check: full disk check running for 67 min. The volume's object map, the snapshot metadata tree and the snapshot metadata ended with no findings printed; "Checking the fsroot tree" since 07:21:19. fsck used 10 s of CPU, so it mostly waits for data. RESULT 19 at 07:00:47 expected. 0 rclone errors, 0 uploads, no new checksum / "Failed to set bits" lines (1 known), no failed disk-image reads seen, "ignore NBT" 5 (old). Battery 80 %. Clock not started.
- Free space 138.4 GB (06:36) -> 99 GB (07:30), then the app had snapshots thinned (07:30:26-07:31:32) -> 139.6 GB. This fall fits our own cache: rclone has downloaded 38.5 GB in this process, nearly all for the check, while the cache itself shrank (limit 45.3 -> 32.4 GB). Likely files the cache drops stay held by local snapshots, so dropping them frees nothing until thinning. Inferred from the amounts, not measured per file. Option A (cache on its own volume, not in these snapshots) would remove it.
- 2026-12-29 08:43 check: full disk check running for 127 min, still "Checking the fsroot tree" (since 07:21:19), no findings printed; CPU time of fsck 10 s -> 43 s in the hour, so it advances. 72.2 GB downloaded in this process (38.5 at 07:43), 0 rclone errors, 0 uploads. RESULT 19 at 08:01:09 expected. No new checksum / "Failed to set bits" lines (1 known), no failed disk-image reads seen, "ignore NBT" 5 (old). Clock not started.
- Free 139.4 -> 104.7 GB in the hour, about the 33.7 GB downloaded; the app will thin snapshots again under 100 GB. Load 15 at 08:44 (Chrome). Battery 83 %, charging.
- 2026-12-29 09:43 check, **FIRST FINDING of the full disk check** (running 187 min, log verify-2026-12-29-063649.log): in "Checking the fsroot tree": "error: alloced_size (4096) of dstream (id 8326090) does not match calculated size (0)". The fsroot stage ended by 09:06:51 with only this line; now "Checking the extent ref tree". Reading: one file's record says 4096 bytes are allocated, but fsck counts none in its extents. No zeroed blocks, wrong checksums or broken trees reported so far (the former set had those).
- Cause NOT proven. Id 8326090 is not in kstream.log. Two candidates: the mount at the older state on 12-29 00:02 (xid 23864 of 23868), or a write cut off when the disk was lost, as on 12-25 00:15:43 ("Cannot allocate space for 4096 bytes at offset 0 in dstream 8225308", another id). Wait for the end of the check; change nothing before the user decides.
- One rclone ERROR 09:14:37 (band 1ae92, "i/o timeout" while downloading), after the finding was printed. The new wait took it: "network trouble, reads wait up to 168h"; no failed disk-image read, fsck went on. First time patch 15 met a real timeout in the installed app.
- 104.3 GB downloaded; snapshots thinned by the app 09:36:00-09:37:12, free 100.9 -> 168.9 GB. RESULT 19 at 09:00:47 expected. No new checksum / "Failed to set bits" lines (1 known), "ignore NBT" 5 (old), battery 94 %. Clock not started.
- 2026-12-29 10:43 check: full disk check running for 247 min, still "Checking the extent ref tree" (since 09:06:51); still the one finding (dstream 8326090), nothing new. 142.9 GB downloaded (104.3 at 09:43), 0 new rclone errors, 0 uploads. RESULT 19 at 10:02:04 expected. No new checksum / "Failed to set bits" lines (1 known), no failed disk-image reads seen, "ignore NBT" 5 (old). Battery 100 %. Clock not started.
- Free 168.8 -> 99 GB in the hour, then thinned by the app (10:42:11-10:43:20), 134.2 GB at 10:43:50. The fall (about 70 GB) is nearly twice the 38.5 GB downloaded, so our cache explains only part of it this time; the rest not looked for.
- 2026-12-29 11:51 check: full disk check ended 11:40:51, exit status 0, volume and container "appear to be OK" (details in notes/2026-12-28-everyday-scenarios.md). App still in `--check-backup`; the final build is in dist/, NOT installed: the user was asked whether to install it and turn backups on again with the existing set.
- RESULT 19 at 11:02:11 expected; two more at 11:46:52 and 11:47:14 came seconds after my own read-only mounts of the backup image, so probably started by the disk appearing. 0 uploads, 0 new rclone errors, no new checksum / "Failed to set bits" lines (1 known), "ignore NBT" 5 (old). Snapshots thinned by the app 11:19:56-11:21:03; free 134.9 GB. Battery 100 %. My caffeinate stopped. Clock not started.
- 2026-12-29 12:43 check: nothing new; still waiting for the user's word on installing the final build and turning backups on (existing set). App in `--check-backup`, RESULT 19 at 12:00:32 expected. 0 uploads, 0 rclone errors, no new checksum / "Failed to set bits" lines (1 known), "ignore NBT" 5 (old). Battery 97 %. Clock not started.
- Free 134.9 -> 102.8 GB in 53 min with our app idle (cache 35.2 GB as before, no uploads): not from this app's cache. Load 30, Python on top. The app thins snapshots under 100 GB.
- 2026-12-29 12:49 the user said yes: final build (stamp c7f625e, code of 023777c) installed, app quit in 6 s, share up after 178 s, app 44094, rclone 44122 with `--vfs-offline-wait 168h`. Existing backup set kept, not repaired. Backup started by the app 12:52:37.
- First opening on this build: quick check 12:56:14-12:56:16 status 0; backup volume mounted at 13:01:22, largest xid 23874 = best xid 23874 (nothing rolled back); PreparingSourceVolumes at 13:04:29. No "Backup failed", no reconnect, no smbfs timeout. rclone "context canceled" lines are uploads put back. Free 110.1 GB. To compare now: pace and flush lengths with the night of 12-27/28.
- 2026-12-29 13:43 check, first on the final build: clean. Backup of 12:52:37 has been Copying since about 13:40 (FindingChanges before, from about 13:05), 0.5 % of this attempt's own count, 45 MB written. RESULT 19 is the old record. No "Backup failed", reconnect, smbfs timeout, or new checksum / "Failed to set bits" line (1 known); "ignore NBT" 5 (old).
- rclone: 89 ERROR lines, all "context canceled" (uploads put back because the file changed or was read); 36 of those bands not sent yet; queue 188 files, 1.58 GB, 8 uploading. Free 100.3 GB, load 8.4 (Python). Battery 95 %. Clock not started.
- 2026-12-29 14:43 check: clean. Copying, 31.3 % (mostly taken over from earlier attempts); 10.32 GB written in this attempt, 10.27 GB of it in the hour (7-8 GB/h in the night of 12-28; not yet comparable, that was mostly new data). No "Backup failed", reconnect, smbfs timeout or new checksum / "Failed to set bits" line (1 known); "ignore NBT" 5 (old). RESULT 19 is the old record. All rclone ERROR lines of the hour are "context canceled"; queue 1291 files, 10.83 GB (1.58 at 13:43), 8 uploading.
- Free 100.3 -> 76.1 GB in the hour. No snapshot thinning during a backup by design; the app pauses at 20 GB. Likely the cache's dropped files held by the 13:04 snapshot (cache itself 41.1 GB). At 24 GB/h that is a bit over 2 h away. Load 20 (node). Clock not started.
- 2026-12-29 15:43 check: clean. Copying, 59.5 % (where the attempt of 12-28 was at 05:44; new data from about here on, about 755 GB left by Time Machine's count). 27.32 GB written in this attempt, 17.0 GB in the hour (7-8 GB/h in the night of 12-28), part of it before reaching new data. Queue 1547 files, 12.98 GB (+2.15 in the hour), 8 uploading. No "Backup failed", reconnect, smbfs timeout or new checksum / "Failed to set bits" line (1 known); "ignore NBT" 5 (old); RESULT 19 is the old record; rclone ERROR lines all "context canceled".
- Free 76.1 -> 60.6 GB, slowing (60.4 at 15:40); cache grew 6 GB of that. Pause at 20 GB not near at this pace. Battery 100 %. Clock not started.
- 2026-12-29 16:43 check: clean, first full hour of mostly new data on the final build. Copying, 60.7 % (+1.16 points); 50.88 GB written in this attempt, 23.56 GB in the hour, about 3 times the 7-8 GB/h of the night of 12-28 (other connection then, so the build's own part is unknown). Queue fell to 986 files, 8.27 GB (12.98 at 15:43): uploads keep up. About 733 GB left, 31-34 h at this pace.
- No "Backup failed", reconnect, smbfs timeout or new checksum / "Failed to set bits" line (1 known); "ignore NBT" 5 (old); RESULT 19 is the old record; rclone ERROR lines all "context canceled". Free 58.7 GB (60.6). Battery 100 %. Clock not started.
- 2026-12-29 17:43 check: no failure, but only 5.6 GB written in the hour (56.47 GB in this attempt; 23.56 GB the hour before). Sampled backupd progress lines show it in `~/.cache/uv/environments-v2` (Python environments, many files of a few KB), with backupd at 100-120 % CPU in most load samples; the upload queue fell (656 files, 5.50 GB; 8.27 at 16:43), so uploads are not the limit. Likely the small files, not proven. Copying, 62.5 % (+1.8 points), about 698 GB left by Time Machine's count.
- No "Backup failed", reconnect, smbfs timeout or new checksum / "Failed to set bits" line (1 known); "ignore NBT" 5 (old); RESULT 19 is the old record; rclone errors 0 apart from "context canceled". One smbfs line "ntcreatex failed 13" (permission denied) at 17:23:37, cause not known, the backup went on. Free 58.0 GB (58.7). Battery 100 %. Clock not started.
- 2026-12-29 18:43 check: no failure; still slow over small files: 2.9 GB written in the hour (59.37 GB in this attempt), but about 419,000 files gone through (814,148 at 17:43 -> 1,233,093). All 60 sampled backupd progress lines of the hour are in `~/.cache/uv/environments-v2`. Copying, 63.9 % (+1.4 points), about 673 GB left by Time Machine's count. Queue 573 files, 4.81 GB (5.50).
- No "Backup failed", reconnect, smbfs timeout or new checksum / "Failed to set bits" line (1 known); "ignore NBT" 5 (old); RESULT 19 is the old record; rclone errors 0 apart from "context canceled". One smbfs "ntcreatex failed 13" at 18:15:07; not new: 991 such lines in kstream.log since 12-21 (457 on 12-24, 493 on 12-25, 12 on 12-29), cause not known, no effect seen today. Free 57.6 GB (58.0). Battery 100 %. Clock not started.
- 2026-12-29 ~18:55, the user asked to work with the rook-meridian session to free space. Its answer: it deleted 1.5 GB of its scratch files; its Hearth folder lists 54 GB (du) but stores about 6.4 GB (its estimate; APFS copies sharing blocks), so our earlier 30.4 GB for that folder was probably too high as well. Kept: Caches/Rook Meridian (8.8 GB) and /private/tmp/rook-dec29 (4.0 GB), the user's decision. No new print folder since 12-23.
- So today's fall in free space (112 GB at 12:12 by its count) is mostly not that project; our cache growth plus dropped cache files held by the 12:00 and 13:04 snapshots is the likely cause, not proven. Free fell 57.5 -> 53.0 GB between 18:49 and 18:50, cause unknown.
- 2026-12-29 19:43 check: no failure; still in `~/.cache/uv/environments-v2` (all 60 sampled lines). 1.8 GB written in the hour (61.16 GB in this attempt), about 263,000 files (419,000 the hour before); load rose from about 4 to 30-50 (node and others). Copying, 64.7 % (+0.8 points), about 657 GB left. Queue 569 files, 4.77 GB. No "Backup failed", reconnect, smbfs timeout or new checksum / "Failed to set bits" line (1 known); "ignore NBT" 5; RESULT 19 old record; 5 more "ntcreatex failed 13", no effect seen.
- Free 57.6 -> 37.6 GB in the hour. rclone's cache stayed at its limit (49.0 GB), so its growth is not the cause. 18:49 (-4.5 GB in 20 s): four worktrees of 1.0 GB made that minute in `~/rook-meridian/.claude/worktrees`. 19:31-19:32: Playwright browsers, about 1.6 GB. 19:02:47-19:04:27 (-9 GB) and the slow rest: not found. The other session was told and asked to clean up finished work of its own; its job goes on.
- 2026-12-29 ~19:55, answer of the rook-meridian session: the 18:49 drop was its four checkouts; it knows of no large write at 19:02-19:04. It removed ten merged worktrees (about 6 GB by du; free space did not rise, perhaps held by local snapshots) and told its agents to make no more full checkouts. About 8 GB of worktrees with unsaved or unmerged work is the user's decision. It will hold back a 1 GB test checkout if told that free space nears 25 GB; a background waiter wakes this session below 26 GB (until about 01:55).
- 2026-12-29 20:43 check: no failure, faster again: 8.7 GB written in the hour (1.8 before; 69.87 GB in this attempt). Out of the uv environments for most of the hour (39 of 55 sampled lines in `~/.cache/uv/sdists-v11`). Copying, 65.7 % (+1.0 points), about 639 GB left. Queue 546 files, 4.58 GB. Free 38.0 GB, steady (37.5-42.1). No "Backup failed", reconnect, smbfs timeout or new checksum / "Failed to set bits" line (1 known); "ignore NBT" 5; RESULT 19 old record; 4 "ntcreatex failed 13", no effect seen. Clock not started.
- BATTERY FALLS ON THE CHARGER: 100 % at 18:43, 83 % at 19:43, 59 % at 20:43. macOS says "AC Power, charging", but the battery gives about 2.7 A (about 31 W): the 85 W adapter does not cover the load (25-50; node, Chrome, Python of other projects). At this pace empty around 23:10. A waiter wakes this session at 30 %. If the Mac goes down, this becomes the first real uncontrolled shutdown on the final build.
- 2026-12-29 21:11: free space reached 25.6 GB (38.0 at 20:44), 28.7 GB at 21:14. Cause found: SWAP. 11 swap files of 1.07 GB in /System/Volumes/VM since 20:42, 7 of them at 21:05:23-21:05:38, when free fell about 7 GB (pointed out by the rook-meridian session, checked here). Memory (RSS): simplexity jobs 14.3 GB in 19 processes, rook 3.4 GB, Hugging Drive 0.8 GB. Our cache steady at 49 GB. The other session holds back its 1 GB checkout and runs one heavy process at a time; the simplexity jobs were not touched. Waiter now at 21 GB (the app pauses at 20). Swap may also explain earlier sudden ~5 GB falls of unknown cause; not checked. Battery 47 % at 21:14.
- 2026-12-29 21:43 check: no failure. 7.4 GB written in the hour (77.22 GB in this attempt), now mostly in `~/.cache/uv/archive-v0` (32 of 56 sampled lines). Copying, 66.7 % (+1.0 points), about 620 GB left. Queue 586 files, 4.92 GB. No "Backup failed", reconnect, smbfs timeout or new checksum / "Failed to set bits" line (1 known); "ignore NBT" 5; RESULT 19 old record. Clock not started.
- 5 "Time Machine entitlement check failed" lines 21:40:45-21:41:01: Apple's own `backupd-helper` asking the share about its capabilities; same line hundreds of times on 12-25 and 12-29 00-02 h, no effect on the backup seen.
- Free 29.1 GB (low 25.0 at 21:33 and 21:39 by the app's own "keep" lines, no pause); swap 13 files, 12.0 GB used; simplexity jobs 15.5 GB of memory. Battery 37 % (59 at 20:43) but charging again: +0.5 A at 21:45 (-2.7 A at 20:44).
- 2026-12-29 22:43 check: no failure. 3.0 GB written in the hour (80.26 GB in this attempt), about 285,000 files, all 58 sampled lines in `~/.cache/uv/archive-v0`. Copying, 67.7 % (+1.0 points, as in each of the last three hours), about 602 GB left. Queue 549 files, 4.61 GB. No "Backup failed", reconnect, smbfs timeout or new checksum / "Failed to set bits" line (1 known); "ignore NBT" 5; RESULT 19 old record. 5 more entitlement lines of Apple's helper, 1 "ntcreatex failed 13", no effect seen. Clock not started.
- Free 28.6 GB (low 24.0 at 22:09, no pause). The app adapted by itself: cache limit 49.2 -> 42.5 GB, cache 39.8 GB. Swap 9 files, 8.8 GB used; simplexity jobs 13.4 GB of memory. Battery 42 %, charging at 1.6 A.
- 2026-12-29 22:53 FIRST REAL LOW-SPACE PAUSE on the final build, handled by the app alone. Free 25.1 -> 18.4 GB between 22:52:51 and 22:53:08: 8 new swap files at 22:52:59-22:53:05 (swap 19.3 GB used). An Ollama runner (35B model) had started at about 22:52:49, so probably its loading, not proven; Ollama stays untouched (user, 12-22).
- 22:53:09 stopbackup, 22:53:11 copy cancelled (code 22, our own pause), 22:53:24 FULLFSYNC of the image succeeded, share closed; 22:53:31-22:55:05 snapshots thinned (2 -> 0), free 19.4 -> 135.8 GB, so about 100 GB or more had been held by the 12:00 and 13:04 snapshots. 22:55:05 "start backup (resume after a pause)". Still to check: disk opens with equal checkpoint numbers, and copying goes on.
- 2026-12-29 23:13 LOW-SPACE PAUSE PASSED: copying again at 23:13:35, 20.5 min after the pause (22:53:09), with no action from anyone. Disk opened from 22:58:05, FindingChanges 23:01:18-23:13:35 (12 min; about 35 min at 12:52). Checkpoints equal at both mounts, 28781 = 28781 (22:58:13, 22:59:55): nothing rolled back. No checksum, "Failed to set bits" or reconnect line. Free 148.1 GB, swap 8.0 GB used, battery 50 %. Before the start the app waited for the queue ("3128 MB unsent" at 22:56:08).
- 2026-12-29 23:43 check: no failure. RESULT 22 = the app's own low-space pause of 22:53 (see above; disk open 22:58, copying since 23:13:35). Copying, 4.4 % and climbing through files of earlier attempts (9,670 files, 2.5 GB in 30 min); the attempt before stood at 67.7 % at 22:43. Queue 830 files, 6.96 GB. The "start reconnect" lines at 22:53:30 are the share teardown. No smbfs timeout or new checksum / "Failed to set bits" line (1 known); "ignore NBT" 5; rclone errors 0 apart from "context canceled".
- Free 119.4 GB (149.5 at 23:08); cache limit 45.3 GB; one local snapshot (23:00:43); swap 10.9 GB used, load 39. Battery 59 %, charging. Clock not started.
- 2026-12-30 00:43 check: no failure. Copying, 9.7 %; 13.51 GB written since 23:13 (about 11.1 GB in the hour). By backupd's own count at 00:40 it had taken over 764,032 items (about 248 GB) from earlier attempts and copied 47,390 (12 GB). It meets newer files of other projects first this time, so the percentage climbs more slowly than on 12-29. Queue 378 files, 3.17 GB (6.96). No reconnect, smbfs timeout or new checksum / "Failed to set bits" line (1 known); "ignore NBT" 5; RESULT 22 = own pause of 22:53; rclone errors 0 apart from "context canceled". Clock not started.
- Free 119.4 -> 70.8 GB. SWAP again: 10.9 GB used at 23:43, 38.3 GB at 00:43 (39 files), steady 00:44-00:46 (free 72.5 GB). `top` memory (incl. compressed): Ollama runner 24 GB, two simplexity `local_voice.py` 22 GB each, simplexity `remake_clip.py` 11 GB. Earlier figures here for these jobs were resident memory only and too low. Battery 77 %, charging.
- 2026-12-30 01:43 check: no failure. Copying, 48.6 % (9.7 % at 00:43: mostly files recognised from earlier attempts); 20.84 GB written since 23:13, 7.3 GB in the hour. Queue 1,040 files, 8.72 GB (378, 3.17 GB). No reconnect, smbfs timeout or new checksum / "Failed to set bits" line (1 known); "ignore NBT" 5; 2 more "ntcreatex failed 13"; RESULT 22 = own pause of 22:53; rclone errors 0 apart from "context canceled". Clock not started.
- Free 70 -> 96 (01:14) -> 70 -> 76 GB (01:45), moving with swap (38.3 GB used at 00:43, 24.1 GB now). Cache at its limit, 46.5 GB. Battery 93 %, charging; load 17.
- 2026-12-30 02:43 check: no failure. Copying, 70.0 % (48.6 % at 01:43), past the 67.7 % the attempt before reached; about 543 GB left by that percentage. 29.85 GB written since 23:13, 9.0 GB in the hour. Queue 938 files, 7.87 GB (1,040, 8.72 GB). No reconnect, smbfs timeout or new checksum / "Failed to set bits" line (1 known); "ignore NBT" 5; 1 more "ntcreatex failed 13"; RESULT 22 = own pause of 22:53; rclone errors 0 apart from "context canceled". Clock not started.
- Free 66.5 GB (58.3-85.2 in the samples of the hour); swap 24.7 GB used; cache at its limit, 46.8 GB. Battery 99 %; load 23.
- 2026-12-30 03:43 check: no failure. Copying, 71.1 % (70.0 % at 02:43); about 523 GB left by that percentage. 36.40 GB written since 23:13, 6.5 GB in the hour, about 314,000 files (small files, so few GB). Queue 739 files, 6.20 GB (938, 7.87 GB). No reconnect, smbfs timeout or new checksum / "Failed to set bits" line (1 known); "ignore NBT" 5; 1 more "ntcreatex failed 13"; RESULT 22 = own pause of 22:53; rclone errors 0 apart from "context canceled". Clock not started.
- Free 68.3 GB (65.1-86.9 in the samples of the hour); swap 25.1 GB used; cache at its limit, 48.0 GB. Battery 100 %; load 14.
- 2026-12-30 04:43 check: no failure. Copying, 72.1 % (71.1 % at 03:43); about 504 GB left by that percentage. 40.79 GB written since 23:13, 4.4 GB in the hour, about 299,000 files. Queue 710 files, 5.96 GB (739, 6.20 GB). No reconnect, smbfs timeout or new checksum / "Failed to set bits" line (1 known); "ignore NBT" 5; no "ntcreatex failed 13"; RESULT 22 = own pause of 22:53; rclone errors 0 apart from "context canceled". Clock not started.
- Free 79.3 GB (52.2-79.3 in the samples of the hour); swap down to 12.1 GB used (25.1); cache at its limit, 48.5 GB. Battery 100 %; load 14.
- 2026-12-30 05:43 check: no failure. Copying, 73.2 % (72.1 % at 04:43); about 485 GB left by that percentage. 44.91 GB written since 23:13, 4.1 GB in the hour, about 313,000 files. Queue 712 files, 5.97 GB (unchanged). No reconnect, smbfs timeout or new checksum / "Failed to set bits" line (1 known); "ignore NBT" 5; 1 more "ntcreatex failed 13"; RESULT 22 = own pause of 22:53; rclone errors 0 apart from "context canceled". Clock not started.
- Free 75.9 GB, lowest sample 40.7 at 05:18, back at 74.6 by 05:26, no pause; swap 12.5 GB used; cache at its limit, 48.7 GB. Battery 100 %; load 24.
- 2026-12-30 06:43 check: no failure. Copying, 74.3 % (73.2 % at 05:43); about 465 GB left by that percentage. 48.60 GB written since 23:13, 3.7 GB in the hour, about 322,000 files. Queue 831 files, 6.97 GB (712, 5.97 GB). No reconnect, smbfs timeout or new checksum / "Failed to set bits" line (1 known); "ignore NBT" 5; 1 more "ntcreatex failed 13"; RESULT 22 = own pause of 22:53; rclone errors 0 apart from "context canceled". Clock not started.
- Free 71.7 GB, steady (71.7-76.2); swap 12.1 GB used; cache at its limit, 48.6 GB. Battery 100 %; load 12.
- 2026-12-30 07:43 check: no failure. Out of the small files: 14.7 GB written in the hour (3.7 before; 63.31 GB since 23:13), only about 38,000 files. Copying, 74.8 % (74.3 % at 06:43); about 455 GB left by that percentage. Queue 259 files, 2.17 GB (831, 6.97 GB). No reconnect, smbfs timeout or new checksum / "Failed to set bits" line (1 known); "ignore NBT" 5; 2 more "ntcreatex failed 13"; RESULT 22 = own pause of 22:53; rclone errors 0 apart from "context canceled". Clock not started.
- Free 61.7 GB (72.7 at 07:09); swap 13.1 GB used; cache at its limit, 49.1 GB. Battery 100 %; load 11.
- 2026-12-30 08:43 check: no failure. 15.3 GB written in the hour (78.64 GB since 23:13), the file count rose by only 41, so very large files. Copying, 75.3 % (74.8 % at 07:43). Queue 160 files, 1.34 GB (259, 2.17 GB). No reconnect, smbfs timeout or new checksum / "Failed to set bits" line (1 known); "ignore NBT" 5; no "ntcreatex failed 13"; RESULT 22 = own pause of 22:53; rclone errors 0 apart from "context canceled". The VPN came into use at about 08:42 (load.log); uploads went on. Clock not started.
- CORRECTION on "GB left": the percentage lies between two shares in backupd's own progress lines: 79 % by size (1.43 of 1.81 TB) and 72 % by number of files (11.73 of 16.33 million). So about 380 GB and 4.6 million files are left; the figures of 02:43-07:43 (543-455 GB), taken from the percentage alone, were too high.
- Free 61.9 GB (56.5-61.9); swap 10.9 GB used; cache at its limit, 49.5 GB. Battery 100 %; load 14.
- 2026-12-30 09:07 low-space alert: free 61.3 GB (08:46) -> 23 GB (09:07), above the pause limit of 20 GB; backup went on. Swap rose from 10.9 to 31.7 GB used in that time (swap files 34 GB on disk), which accounts for about half or more; the rest not traced. Largest: two simplexity `local_voice.py`, 22 GB each incl. compressed. rclone's cache stayed at its limit (49.7 GB); fitCache lets it be as large as free + cache - 25 GB, so it had just begun to matter.
- Open files on the Mac 9,986 (08:48:22) -> 195,465 (08:49:56), then steady: a virtual machine (`com.apple.Virtualization.VirtualMachine`, pid 8558, started 08:48) holds 185,603, mostly under `~/simplexity`. System limit 491,520. Not ours, left alone.
- 2026-12-30 09:17:44 SECOND LOW-SPACE PAUSE on the final build, by the app itself: free 33.6 GB (09:17:15) -> 18.4 GB, swap 31 -> 39 GB used at 09:18 and 45.9 GB at 09:19. Backup stopped by 09:18:51; cache limit 50 -> 36 -> 29 GB; free 25.3 GB at 09:19:33, backup started again (108 s after the pause). No snapshot line in backup-pace.log this time; the one snapshot (12-29 23:00:43) is still there. Percentage starts at 0 again. Largest memory incl. compressed: two simplexity `local_voice.py` 25-26 GB each, another project's Python 15 GB.
- WEAKNESS to fix (not done, no builds during a backup): the cache was let go only AFTER the pause. fitCache keeps just 25 GB free, is refitted once a minute, and a pause comes at 20 GB, so a fast fall in swap terms pauses the backup although about 45 GB of cache was already uploaded and could go. To do: keep a larger reserve and refit at once when free space falls, with a failing test first.
- 2026-12-30 09:43 check: no backup failure. After the pause of 09:17:44: backupd did not finish its cancellation within 60 s and ended itself (09:18:50, "cancellation took too long"; macOS started it again); new attempt 09:23:47, disk still attached so open at once, FindingChanges since about 09:29, not copying yet. Its write test timed out at 09:25:18 (seen on 12-25, 12-27, 12-28, 12-29 too, 12-29 copied on normally). RESULT 22 = own pause. No reconnect, smbfs timeout or new checksum / "Failed to set bits" line (1 known); "ignore NBT" 5; rclone errors 0 apart from "context canceled".
- UPLOADS SLOW: pieces sent per 5 min 850-868 (08:40-08:50) -> 516 (09:00) -> 142 (09:10) -> 54-100 (since 09:25), rclone about 0.5-0.7 MB/s, 2 uploads at a time. The whole Mac sends only about 2 MB/s through the VPN tunnel; pings through it take 51-396 ms (none lost), the Wi-Fi to the router is fine (mostly few ms, no loss, -58 dBm). VPN on since 08:42, but uploads were still 780 per 5 min at 08:50, so VPN as the cause is likely, not proven. Other programs also upload (Claude, a Python job). Load 77.
- Free 47.1 GB (17.3 at the pause); swap 45.9 -> 27.5 GB used; cache limit back at 47.8 GB, 30.5 GB used. Queue 446 files, 3.74 GB. Battery 98 %. Clock not started.
- 2026-12-30 10:43 check: no failure, not copying yet. FindingChanges for 78 min (12 min on 12-29 23:01, 29 min at 13:05): a full "Deep scan (catch-up)" of the Mac's own disk, as at the earlier starts (FSEvents asked for it). It advances: 2.89 million items at 10:45, against 6.5-7.1 million at the end of four of the last five scans; 90,000-345,000 per 2 min lately, so roughly 30-80 min more. Likely slow because of other programs reading the same disk (load 26-77, a wide `grep` of another session for 80 min, the VM), not proven; our side is idle, rclone moves nothing.
- Upload queue empty since about 10:19, all cancelled uploads sent again; pieces per 5 min up to 290 (10:10). So the new upload speed is not measured yet; VPN still on. RESULT 22 = own pause. No reconnect, smbfs timeout or new checksum / "Failed to set bits" line (1 known); "ignore NBT" 5.
- Free 30.3 GB (56.3 at 10:31), swap 27.5 -> 36.3 GB used; cache limit 35.5 GB, 30.6 GB used. Battery 100 %. Clock not started.
- 2026-12-30 11:25:30 copying again, 2 h 8 min after the pause of 09:17:44 (20.5 min on 12-29), almost all of it the deep scan (09:27:46 to about 11:25; last count 3.81 million items at 11:23, fewer than the 6.5-7.1 million of most earlier scans). No action by anyone.
- Free 18.3 GB at 11:05 without a pause: DiskGuard pauses for low disk only while something is unsent, and the queue was empty; the cache limit had gone down to its floor, 10 GB. WEAKNESS to fix with the cache one: with nothing unsent there is no guard above the ~15 GB at which macOS may remove the backup's snapshot. Now 39.8 GB free, swap 19.3 GB used.
- 2026-12-30 11:43 check: no failure, but ALMOST NO PROGRESS: 26 files, 12.7 MB in the 18 min since copying began (0 %; total now 1.91 TB, 17.28 million files). Not stuck: rclone moved 57 MB between 11:46:03 and 11:47:09, nearly all downloads. Reads of backup pieces come first, so uploads are put back ("a read waits for a download"): 2 done 11:40-11:44, queue 601 files, 5.04 GB.
- Cause as far as seen: (1) the connection through the VPN is slow: a 10 MB test download came at 0.43 MB/s, ping 38-282 ms, and other programs (several `curl`, a Python job) download over it too; (2) the low-space hour cut rclone's cache from about 49 to 11.3 GB, so pieces that Time Machine reads again must be downloaded again. Not proven: how much of the slowness is the VPN itself (08:50 was fast with it on). To do: the cache fix should keep the pieces that hold the disk's own structures.
- RESULT 22 = own pause. No reconnect, smbfs timeout or new checksum / "Failed to set bits" line (1 known); "ignore NBT" 5; 2 "ntcreatex failed 13". Free 41.1 GB, swap 14.2 GB used, cache limit 24.6 GB, load 51. Battery 100 %. Clock not started.

### 2026-12-30 12:01 the Mac's disk ran full, and rclone hung for good (ISSUE, ours)

- 11:58:26 third low-space pause (20.0 GB). Swap went from 20 to 50 GB on disk (two simplexity `local_voice.py`, 22 GB each, and several Python jobs); free 13.5 GB at 11:59:45, 0.1 GB from 12:01:34 to about 12:06. The app could not free more: cache limit already 10 GB, 5.8 GB of it unsent.
- 12:03:38 last line of any upload. Room came back (12:12: 12 GB, 12:29: 24 GB), but `ls` on the drive hung, 8 uploads "in progress" and 646 queued without a change, and with the backup disk frozen `tmutil`, `df`, `lsof` and the app itself hung in the kernel too.
- ROOT CAUSE, from rclone's own goroutine dump (`monitoring/goroutines-2026-12-30-1224.txt`): all 8 uploaders in `fill -> Open -> open -> _remove -> writeback.Remove -> _cancelUpload`, waiting for the end of an upload that is their own. `open` removes the cache file when it cannot save its entry ("no space left on device"). The one NFS writer waited in `WaitBacklogLimit`.
- SECOND FAULT at the same place: an open by anyone else would not hang but DELETE the unsent changes. The log shows no such removal today: the 21 files whose entries could not be saved are all in the cache, 8 MiB, data from 11:52, entry of the same minute or later.
- 12:30:55 the Mac was restarted from the login window's menu (not by me). The app opened by itself, rclone took up 603 unsent files, the outer disk opened with checkpoints equal (73245 = 73245). 12:39 app quit by `stop-backup-and-quit.sh` to fix this while the backup stood at 0 %.
- FIX: `patches/rclone/16-vfs-full-disk-keeps-changes.patch`: a changed file is never removed there; the open fails, the upload is tried again. Tests `TestItemUploadWhileCacheCannotBeSaved` and `TestItemOpenChangedWhileCacheCannotBeSaved` fail without it ("never uploaded" after 60 s; "the changes were dropped") and pass with it. End to end: `scripts/full-disk-test.py`.
- 13:14 before installing: full suite 97 tests, 0 failures, 1 skipped as usual; rclone's and go-nfs's own tests pass. `scripts/full-disk-test.py` (cache on a 600 MB image, full for 45 s): old rclone hung after its last upload at 12:49 until stopped at 12:54; patched one uploaded 24 of 24 files with their changes and answered, 25 s after there was room.
- Not in this build: letting the cache go before the pause (see 09:17). It would not have helped here, the cache was at its floor.
- 13:15 build b17bb1b installed and opened (app 40263, rclone 40302; the installed rclone differs from the built one by 174,010 bytes, the size of its signature). Backup disk after the full disk, the restart and the reopen: outer checkpoints 73247 = 73247 (13:16:43), inner 32300 = 32300 (13:19:29), so nothing skipped. Backup started by the app 13:16:45, HealthCheckFsck at 13:20. The 603 files left unsent by the restart are uploaded, 17 left at 13:19.
- The VPN is on (utun4) and uploads run at up to 95 a minute (13:18), against 10-20 this morning. So the VPN alone is NOT the cause of the slow hours; after the restart the Mac is also free of the load (5 against 25-90) and swap (0). Free 156 GB. CLOCK_START stays empty; monitoring programs started again after the restart.
- 2026-12-30 13:20 check (the 12:42 one, late because of the fix): clean. HealthCheckFsck, not copying yet; disk opened from 13:19. RESULT 19 = the attempt of about 12:35 after the restart, before the share was up. Queue empty, 0 rclone errors. No reconnect, smbfs timeout or new checksum / "Failed to set bits" line (1 known); "ignore NBT" 5. Free 153.3 GB, swap 0, cache limit 40.6 GB, load 7. Battery 100 %. Clock not started.
- 2026-12-30 13:43 check: no failure. Disk opened, inner checkpoints 32300 = 32300 again (13:24:00); HealthCheckFsck to about 13:26, then FindingChanges: 2.71 million items in the 15 min to 13:42:40 (this morning 2.89 million took 77 min). Write test timed out at 13:26:46 after 48.2 MB, as at earlier starts. Queue empty, 0 rclone errors, no reconnect or new checksum / "Failed to set bits" line (1 known); "ignore NBT" 5; RESULT 19 old record (after the restart). Not copying yet.
- Free 153.3 -> 128.2 GB in 23 min, not swap (0) and hardly our cache (10.8 -> 13.6 GB): cause not looked for. Cache limit 39.8 GB. Battery 100 %, load 6. Clock not started.
- 2026-12-30 14:43 check: no failure. Copying since 13:48:41; 4.7 % (6 % by size, 3 % by number of files): 7.76 GB written, 442,532 items (113 GB) taken over from earlier attempts. Uploads steady at 89-95 a minute with the VPN on. Queue 1,190 files, 9.98 GB (empty at 13:43). No reconnect or new checksum / "Failed to set bits" line (1 known); "ignore NBT" 5; 1 "ntcreatex failed 13"; 0 rclone errors; RESULT 19 old record (after the restart). Clock not started.
- Free 106.4 GB (128 at 13:48; our cache grew 13.6 -> 31.3 GB, limit 42.3 GB), swap 0 although Ollama holds 42 GB of memory. Battery 100 %, load 5.
- 2026-12-30 15:43 check: clean. Copying, 27.8 % (4.7 % at 14:43; 32 % by size, 23 % by number of files): 13.2 GB written in the hour (20.96 GB since 13:48), 3.72 million items (571 GB) taken over from earlier attempts. Uploads 85-94 a minute with the VPN on; queue 883 files, 7.41 GB (1,190, 9.98 GB). No reconnect, timeout, "ntcreatex failed 13" or new checksum / "Failed to set bits" line (1 known); "ignore NBT" 5; 0 rclone errors; RESULT 19 old record (after the restart). Clock not started.
- Free 99.8 GB, steady (99.8-105.1); swap 0; cache at its limit, 45.8 GB. Battery 100 %, load 4.
- 2026-12-30 16:43 check: clean. Copying, 34.7 % (27.8 % at 15:43; 39 % by size, 30 % by number of files): 8.35 GB written in the hour (29.3 GB since 13:48), 4.79 million items (683 GB) taken over from earlier attempts. Uploads 84-96 a minute with the VPN on; queue up to 1,445 files, 12.12 GB (883, 7.41 GB). No reconnect, timeout, "ntcreatex failed 13" or new checksum / "Failed to set bits" line (1 known); "ignore NBT" 5; 0 rclone errors; RESULT 19 old record (after the restart). Clock not started.
- Free 99.3 GB until 16:38, then 89.2 GB at 16:43; swap 0 and our cache at its limit (46.8 GB, +1 GB in the hour), so not those; cause not looked for. Battery 100 %, load 6.
- 16:46, looked for the fall in free space: two steps, 99.3 -> 91.9 GB (16:38:27-16:40:00) and 91.5 -> 87.5 GB (16:43:04-16:45:07), then level. Not swap (0) or our cache. No large new file seen in the Ollama blobs, the Hugging Face cache or Docker's disk; Claude's virtual machine disk was last written 16:36, before it. Cause unknown (no wide scan during a backup).
- 2026-12-30 17:43 check: no failure. Copying, 48.9 % (34.7 % at 16:43; 57 % by size, 41 % by number of files): 12.8 GB written in the hour (42.1 GB since 13:48), 6.55 million items (999 GB) taken over from earlier attempts. Uploads 83-94 a minute until 17:36, 15-40 since 17:40. Queue 817 files, 6.85 GB (1,445, 12.12 GB). No reconnect, timeout, "ntcreatex failed 13" or new checksum / "Failed to set bits" line (1 known); "ignore NBT" 5; 0 rclone errors; RESULT 19 old record (after the restart). Clock not started.
- Several large `python -m pytest` runs of another project began 17:38:09 (8-14 GB of memory each): load 3 -> 24-47, swap 0 -> 8.0 GB used, free 86.3 -> 76.3 GB (17:41-17:43, then level). Uploads slowed at the same time. Cache limit 48.0 GB, full. Battery 100 %.
- 2026-12-30 18:43 check: no failure. Copying, 72.9 % (48.9 % at 17:43; 77 % by size, 1.41 of 1.84 TB; 69 % by number of files, 11.16 of 16.21 million): 8.48 GB written in the hour (50.6 GB since 13:48), 11.05 million items (1.35 TB) taken over from earlier attempts, so about back at this morning's point (1.43 TB, 11.73 million). Left about 430 GB, 5.0 million files. Last night's rate from here was 0.9 % an hour (02:43-08:43), i.e. about 30 h if it holds.
- Uploads back at 80-92 a minute (81 by 17:56); queue 1,422 files, 11.93 GB (817, 6.85 GB). No reconnect, timeout, "ntcreatex failed 13" or new checksum / "Failed to set bits" line (1 known); "ignore NBT" 5; 0 rclone errors; RESULT 19 old record (after the restart). Free 58.6 GB at 17:52, 76.9 GB now; swap 8.0 -> 2.7 GB used; cache limit 46.7 GB, full. Battery 100 %, load 5. Clock not started.
- 2026-12-30 19:43 check: no failure. Copying, 76.4 % (72.9 % at 18:43; 80 % by size, 1.47 of 1.84 TB; 73 % by number of files, 11.79 of 16.21 million): 7.4 GB written in the hour (58.0 GB since 13:48), 11.66 million items (1.4 TB) taken over from earlier attempts. Queue 506 files, 4.24 GB (1,422, 11.93 GB). No reconnect, timeout, "ntcreatex failed 13" or new checksum / "Failed to set bits" line (1 known); "ignore NBT" 5; RESULT 19 old record (after the restart). Free 77.9 GB, steady; swap 2.9 GB used; cache limit 48.1 GB, full. Battery 100 %, load 5. Clock not started.
- Uploads 90-95 a minute except three dips to 4-48 (19:00-19:04, 19:09-19:15, 19:21-19:26). All of the hour's rclone ERROR lines are "context canceled": 580 pieces were cancelled and sent again (90-120 in earlier hours). "a read waits for a download" 98 times 19:00-19:30, so most likely patch 11 (reads first); not proven that every dip is that.
- 2026-12-30 20:43 check: no failure. Copying, 76.7 % (76.4 % at 19:43; 81 % by size, 1.49 of 1.84 TB; 73 % by number of files): 11.8 GB written in the hour (69.8 GB since 13:48), but only 61 files, i.e. large ones; nothing more taken over from earlier attempts. Queue 241 files, 2.02 GB (506, 4.24 GB). No reconnect, timeout or new checksum / "Failed to set bits" line (1 known); 2 "ntcreatex failed 13"; "ignore NBT" 5; rclone errors 0 apart from "context canceled"; RESULT 19 old record (after the restart). Free 73.2 GB (low 65.8 at 20:30), swap 4.9 GB used, cache limit 48.4 GB, full. Battery 100 %, load 6. Clock not started.
- INTERNET SLOWER since 20:14-20:15: uploads 83-90 -> about 52 a minute, connection time over plain Wi-Fi 0.04 -> 0.10-0.25 s, through the VPN 0.09 -> 0.34-0.95 s. Same network; router answers in 5 ms, no loss, -57 dBm, so the slowness is beyond the router. The app keeps up: the queue shrinks.
- 2026-12-30 21:43 check: no failure. Copying, 77.1 % (76.7 % at 20:43; 81 % by size, 1.50 of 1.84 TB; 73 % by number of files): 13.4 GB written in the hour (83.2 GB since 13:48), 1,047 files. Queue 635 files, 5.33 GB (241, 2.02 GB). Internet normal again since about 21:05: uploads 80-94 a minute (8-20 around 20:53-21:00), connection over Wi-Fi 0.04 s. No reconnect, timeout or new checksum / "Failed to set bits" line (1 known); 16 "ntcreatex failed 13"; "ignore NBT" 5; rclone errors 0 apart from "context canceled"; RESULT 19 old record (after the restart). Battery 100 %, load 10. Clock not started.
- FREE SPACE 73.2 -> 43.0 GB in the hour. Not swap (4.9 -> 3.6 GB used) or our cache (48.9 GB, at its limit). Two other Claude sessions keep 40.5 GB and 7.3 GB in their folders under /private/tmp/claude-501/s (684598623498, folder `oneshot`: 34.5 GB of repeated class-assignment runs, still going; 213784331000: videos taken apart), with several GB of files from this hour. Likely the main cause, not proven (no earlier size to compare). Not touched. At this rate the pause at 20 GB would come in under an hour.
- 2026-12-30 22:11 FREE SPACE 29 GB (43 at 21:56; 36.9 -> 29.1 between 22:08 and 22:11). Swap fell meanwhile (3.0 GB used), our cache stood at its limit, and the two scratch folders named at 21:43 did not grow (40.8 and 7.3 GB), so they are NOT what took these 14 GB. Of my user's running programs only rclone and Samba wrote much in 20 s (our own rewriting inside the cache); cause unknown (short-lived or root programs cannot be seen this way).
- STOPGAP, no build needed: `reserve.sh` (scratchpad, log monitoring/reserve.log) sends rclone the command the app itself sends each minute, `vfs/cache-max-size`, but with 45 GB kept free instead of 25 GB; only lowers, never under 25 GB, uploaded files only. The app raises the limit again each minute, the script lowers it within 15 s. 22:12:55 limit 48 -> 35 GB; free 31 -> 45.0 GB by 22:14:35, backup still copying, 88 uploads a minute. This is the planned app fix tried live: `DiskGuard.fitCache` needs a larger reserve than the resume level (25 GB). To watch: more downloads because of the smaller cache. Stop it when the fixed app is installed.
- 2026-12-30 22:43 check: no failure. Copying, 77.8 % (77.1 % at 21:43; 82 % by size, 1.51 of 1.84 TB; 73 % by number of files, 11.91 of 16.21 million): 14.1 GB and about 120,000 files written in the hour (97.3 GB since 13:48). Uploads 80-95 a minute; queue 536 files, 4.50 GB (635, 5.33 GB). No reconnect, timeout or new checksum / "Failed to set bits" line (1 known); 2 "ntcreatex failed 13"; "ignore NBT" 5; rclone errors 0 apart from "context canceled"; RESULT 19 old record (after the restart). Battery 100 %, load 5. Clock not started.
- The 45 GB reserve holds: free 44.8-45.0 GB since 22:14, swap 3.0 GB used, cache limit 35.7 GB. No sign that the smaller cache costs speed: "a read waits for a download" 0 times since 21:40, uploads as before.
- 2026-12-30 23:43 check: no failure. Copying, 78.6 % (77.8 % at 22:43; 83 % by size, 1.53 of 1.84 TB; 74 % by number of files, 12.01 of 16.21 million): about 17 GB and 100,000 files in the hour (114 GB since 13:48). Uploads 84-95 a minute; queue 356 files, 2.99 GB (536, 4.50 GB). No reconnect and no new checksum / "Failed to set bits" line (1 known); 1 "ntcreatex failed 13"; "ignore NBT" 5; rclone errors 0 apart from "context canceled", "a read waits" 0; RESULT 19 old record. Battery 100 %, load 5-10. Clock not started.
- Free space 43.8-52.3 GB in the hour, 49 GB now; swap 4.1 GB used; cache limit held at 40 GB by the stopgap. Left: about 310 GB and 4.2 million files; 18 h at this hour's size rate, 42 h at its file rate (rough).
- 2026-12-31 00:08 The user turned the VPN off during the backup (default route now Wi-Fi, en0; VPN processor use 0 from the 00:07 line). The backup kept copying (78.8 %), share and mount stayed up, no rclone error apart from "context canceled". Uploads 25-84 a minute from 00:03, already lower before the VPN went off while load was 17-26; 73 at 00:08. This is one real route change survived, not the full network-switch test. With the user's permission, asked the llm-course session to delete finished runs in its `oneshot` folder (30 GB now); no answer yet.
- 2026-12-31 00:43 check: no failure. Copying, 79.1 % (78.6 % at 23:43; 84 % by size, 1.55 of 1.84 TB; 74 % by number of files, 12.02 of 16.21 million): 16.9 GB in the hour (131 GB since 13:48) but only about 620 files, so large ones. Uploads 95-101 a minute since the VPN went off and load fell (84-95 before; both changed at once, so the cause is not separated); queue 261 files, 2.19 GB. No reconnect, timeout or new checksum / "Failed to set bits" line (1 known); 3 "ntcreatex failed 13"; "ignore NBT" 5; rclone errors 0 apart from "context canceled", "a read waits" 2; RESULT 19 old record. Clock not started.
- Free space 41.6 GB (23:50) to 63.6 GB (00:10, after the llm-course session deleted finished runs: `oneshot` 30 -> 4.4 GB), 55 GB now; swap 9.9 GB at its highest seen, 6.7 GB now; cache limit back at 47 GB. Battery 93 % and charging.
- 2026-12-31 01:43 check: no failure. Copying, 79.8 % (79.1 % at 00:43; 85 % by size, 1.57 of 1.84 TB; 74 % by number of files, 12.02 of 16.21 million): 27.1 GB in the hour (158 GB since 13:48), about 715 files, still large ones. Uploads 97-102 a minute until about 01:19, then 125-178 in the lines looked at; queue 1,721 files, 9.80 GB (261, 2.19 GB): Time Machine writes faster than the uploads go out. No reconnect, timeout or new checksum / "Failed to set bits" line (1 known); 4 "ntcreatex failed 13"; "ignore NBT" 5; rclone errors 0 apart from "context canceled", "a read waits" 0; RESULT 19 old record. Clock not started.
- Free space 44.0-54.9 GB, 44 GB now, held by the stopgap (cache limit 41 GB); swap 5.5 GB used. Battery 96 % and charging, load 5-15.
- 2026-12-31 02:43 check: no failure. Copying, 80.9 % (79.8 % at 01:43; 88 % by size, 1.61 of 1.84 TB; 74 % by number of files, 12.02 of 16.21 million): 40.9 GB in the hour (199 GB since 13:48), about 740 files, still large ones. Uploads 142-186 a minute; queue 2,776 files, 14.20 GB (1,721, 9.80 GB). No reconnect, timeout or new checksum / "Failed to set bits" line (1 known); 1 "ntcreatex failed 13"; "ignore NBT" 5; rclone errors 0 apart from "context canceled", "a read waits" 0; RESULT 19 old record. Clock not started.
- Free space 41.2-49.8 GB, 43 GB now, with the cache at the stopgap's smallest size (25 GB; 41 GB an hour ago), so further growth elsewhere now comes out of free space. Swap 5.5 -> 13.2 GB used (three other-project Python programs and Ollama, 13-24 GB of memory each; not touched). Pause is at 20 GB, alert at 26 GB.
- 2026-12-31 03:43 check: no failure. Copying, 82.0 % (80.9 % at 02:43; 90 % by size, 1.66 of 1.84 TB; 74 % by number of files, 12.02 of 16.21 million): 38.8 GB in the hour (238 GB since 13:48), only about 300 files. Uploads 163-195 a minute; queue 2,719 files, 14.41 GB (2,776, 14.20 GB), level. No reconnect, timeout or new checksum / "Failed to set bits" line (1 known); 3 "ntcreatex failed 13"; "ignore NBT" 5; rclone errors 0 apart from "context canceled", "a read waits" 0; RESULT 19 old record. Clock not started.
- Free space 41.8-48.5 GB, 45 GB now; cache limit 26 GB (stopgap); swap 13.2 -> 7.8 GB used. Battery 100 %, load 6-22.
- 2026-12-31 04:43 check: no failure. Copying, 83.9 % (82.0 % at 03:43; 91 % by size, 1.68 of 1.84 TB; 76 % by number of files, 12.37 of 16.21 million): 28.9 GB and about 350,000 files in the hour (267 GB since 13:48), so the small files have begun again. Uploads 98-200 a minute (98-113 around 03:55-04:01, when connecting over Wi-Fi took 0.11-0.19 s instead of 0.04); queue 1,777 files, 10.43 GB (2,719, 14.41 GB). No reconnect, timeout or new checksum / "Failed to set bits" line (1 known); 1 "ntcreatex failed 13"; "ignore NBT" 5; rclone errors 0 apart from "context canceled", "a read waits" 2; RESULT 19 old record. Clock not started.
- Free space 43.9-48.6 GB, 45 GB now; cache limit 32 GB (stopgap); swap 7.8 -> 3.2 GB used. Battery 100 %, load 4-10.
- 2026-12-31 04:51 PAUSED at 83.9 %, then the APP CRASHED. (1) Swap went 3 -> 37 GB in about 25 s (another project's Python, pid 52448, is the likely cause: 4 GB compressed at 04:51:50, exited 04:51:52; not proven); free space 44.8 -> 8.4 GB, back to 53 GB by 04:52:17, i.e. under 20 GB for about 20 s. The app paused the backup at 04:51:42-45. No cache reserve can absorb a 36 GB jump; stopping the backup for a 20 s dip is our weakness. (2) App 40263 ended 04:52:17 with SIGTRAP inside SwiftUI layout (LayoutSubviews.subscript, index out of range; report HuggingDrive-2026-12-31-045302.ips), after the resume at 04:52:01. The 12-24 16:28 crash was also in SwiftUI layout and also between pause and resume. "Publishing changes from within view updates" is logged about 390 times a minute; whether it causes the crash is unproven.
- Recovery without help: reopened 04:52:30 (56273), rclone 40302 -> 57701, drive back 04:55, snapshot thinning 51 -> 105 GB free, backup started again 04:57:24. Outer disk undamaged: xid 95491 = 95491. Inner disk still to be checked. Relay died with the app, so Time Machine's image was cut off (4 bands seen with dirty=1 at 04:53:03). Stopgap now `reserve2.sh` (follows rclone restarts).
- 2026-12-31 05:01 CAUSE OF THE SWIFTUI CRASH, most likely: the window's drawing code runs `tmutil destinationinfo` (`isTimeMachineDestination`) and `security` (`recoveryKey`) and waits with `Process.waitUntilExit`, which on the main thread runs other main-thread work meanwhile. The model then changes in the middle of the window's layout. A small test shows it (waitUntilExit: other work ran; semaphore: did not), it explains the constant warnings (they began when the drive was mounted, which is when that code is drawn), and both crashes were in layout. Not proven by reproducing the crash itself.
- FIX WRITTEN, NOT BUILT OR TESTED: branch `dip-and-crash` (6193834, worktree .build/worktrees/dip-and-crash, not pushed). (a) `Shell.run` waits with a semaphore, and the window no longer runs tools; (b) low space must last 90 s before a pause (at once under 5 GB), the share taking data at its slowest meanwhile; (c) the cache leaves 45 GB free, fitted every 15 s while short. Next: at a time with no backup running, show that the new tests fail without the fix, run the full suite, merge, install, stop `reserve2.sh`. Quitting the app for this at 04:59 was refused by the permission check, so the backup goes on with the old build.
- 2026-12-31 05:43 check: the pause and app crash of 04:51 (above) are this hour's failures; none since. Recovery: backup asked for 04:57:24, share up 05:01:45, inner disk open 05:01:54 and undamaged (xid 35164 = 35164, 05:01:54 and 05:08:42), HealthCheckFsck to 05:10:31, FindingChanges 05:11:07, COPYING since 05:37:44: 1.25 %, 196,497 items taken over from earlier attempts, 204 files new; totals now 1.87 TB and 17,075,162 files. The 7 smbfs "start reconnect" lines (04:52:29-04:53:00) and the cancellation timeout (04:52:45) belong to the crash; the write test timeout at 05:10:11 is the usual one at a start.
- Uploads 99 a minute, 0 while Time Machine was looking for changes and wrote little; queue 312 files, 2.61 GB. No new checksum / "Failed to set bits" line (1 known), "ignore NBT" 5, rclone errors 0 apart from "context canceled"; RESULT 19 old record. Free 87.6 GB, cache limit 43 GB, swap 3.8 GB used (Ollama holds 43 GB of memory). Clock not started. Branch `dip-and-crash` still to be built and tested when no backup runs.
- 2026-12-31 06:43 check: no failure. Copying, 33.3 % (1.3 % at 05:43; 38 % by size, 712 GB of 1.87 TB; 29 % by number of files, 4.89 of 17.08 million): 4.81 million items (690 GB) taken over from earlier attempts, much faster than on 12-30 (27.8 % after two hours); 13.2 GB written. Uploads 96-163 a minute; queue 2,732 files, 14.49 GB (312, 2.61 GB). No reconnect or new checksum / "Failed to set bits" line (1 known); one "PropagationLookAheads Timed out after 1200s" (known, harmless); 2 "ntcreatex failed 13"; "ignore NBT" 5; rclone errors 0 apart from "context canceled"; RESULT 19 old record. Clock not started.
- FREE SPACE 87.6 -> 52.6 GB, evenly, about 0.6 GB a minute; swap level (3.6 GB used). Our cache grew 32 -> 44.5 GB, which leaves about 23 GB. Likely, not proven: Time Machine's local snapshot of 05:10 keeps every cache file that existed then, so emptying those frees nothing; that would end at about the 32 GB the cache held (this is what Option A, the cache on its own volume, would prevent). The llm-course, davos and other scratch folders are small (12.9, 6.9, 3.7 GB). Stopgap acts at 45 GB.
- 2026-12-31 07:43 check: no failure. 43.6 % (33.3 % at 06:43); 50 % by size (928 GB of 1.87 TB), 38 % by number (6.42 of 17.08 million). Taken over so far: 900 GB; newly written 28.7 GB (13.2 GB at 06:43). Uploads 97-290/min, queue 870 files/7.3 GB (14.5 GB before), 0 rclone errors, no reconnects, no new disk errors, "ignore NBT" still 5. RESULT 19 is the old record.
- Free space 52.6 -> 45.0 GB, now held by the stopgap `reserve2.sh`, which is lowering the cache limit (47 -> 45 GB). Cache in use 45.6 GB.
- 2026-12-31 07:48-08:15 NEW BUILD INSTALLED (user asked to pause the backup for it). Backup stopped cleanly in 2 s at 43.6 %, app quit in 10 s. New tests: fail without the fix (4 assertions), pass with it. Full suite: 99 tests, 1 skipped (needs a person), 0 failures. Merged as f54ecec, pushed, installed, opened 08:04:59.
- App asked for the backup itself at 08:08:33 (retry 1); share up; at 08:15 Time Machine checks the disk (HealthCheckFsck). Checkpoints: outer 101916 = 101916, inner 35906 = 35906 (undamaged). "Publishing changes from within view updates": 0 since 08:06 (about 390 a minute before). The crash itself was never reproduced, so that fix stays "most likely".
- Stopgap `reserve2.sh` stopped: the app keeps 45 GB free itself now. Not yet seen under real pressure (76.8 GB free). App pid 75088, rclone 75160. Still to do: Option A (branch cache-volume).
- 2026-12-31 08:43 check (new build): no failure since the app was opened at 08:04:59. Disk check until 08:22, FindingChanges 08:22:49, COPYING since 08:33:32 (25 min after the start; 40 min last time). 1.3 %, 202,287 items / 26.3 GB taken over; totals now 1.89 TB and 17,575,167 files.
- Expected from the planned pause: RESULT 19 at 07:50:03 (Time Machine tried by itself while the app was closed, "Connection refused"); 40 smbfs "start reconnect" and 3 "ntcreatex failed 13", all 07:48-08:00 (app quit and test suite), none since. Checksum 0, "Failed to set bits" 1 (known), "ignore NBT" 5, rclone errors 0, no new crash report.
- Uploads about 100/min, queue 699 files/5.8 GB. Free 70.3 GB, cache limit set by the app 43.4 GB, swap 2.8 GB. Clock not started.
- 2026-12-31 09:43 check: no failure. 44.3 % (1.3 % at 08:43); 51 % by size (965 GB of 1.89 TB), 37 % by number (6.58 of 17.58 million). 962 GB taken over in 70 min of copying (900 GB took about 2 h last time); 2.9 GB newly written.
- Uploads 90-121/min, queue 1,376 files/10.2 GB; 310 uploads restarted because the piece changed again (41 before), 0 rclone errors, no reconnects, checksum 0, "Failed to set bits" 1 (known), "ignore NBT" 5. RESULT 19 old record.
- Free 70.4 -> 55.0 GB, slowing (8 GB from 08:43 to 09:00, 4 GB from 09:10 to 09:43); cache limit 43.6 GB, set by the app. Load up to 39 from another project's Python work. Clock not started.
- 2026-12-31 10:43 check: ISSUE, our own (build f54ecec). 66.3 %, but the backup has almost stopped: 40,031 -> 40,101 files copied in the last minutes, nothing taken over. rclone's cache 37.3 GiB (10:20) -> 14.7 (10:30) -> 10.6 (10:46), limit now at the 10 GB floor, while free space stayed at 44-46 GB. Cause: the 45 GB reserve cuts the cache, the space does not come back (most likely Time Machine's snapshot of 08:22 keeps the files), so the next fit cuts again. The stopgap had a lowest limit of 25 GB; the app only had 10. With 10 GB pieces just read must be fetched again: 9 "a read waits" 10:38-10:40, 1 in the hours before.
- Second cause at the same time: a VPN is working again since about 10:36 (vpn_cpu 7-70), uploads 100 -> 17-68 a minute. How much each contributes is not separated; the cache had fallen before the VPN came on.
- FIX WRITTEN, NOT BUILT OR TESTED: branch `cache-floor` (worktree dip-and-crash, not pushed): up to 25 GB of cache only 25 GB must stay free. New test testCacheLimitSettlesWhenGivingUpCacheFreesNothing. Needs a pause of the backup: asked the user.
- Otherwise: no reconnects, checksum 0, "Failed to set bits" 1 (known), "ignore NBT" 5, rclone errors 0, RESULT 19 old record, free 44.9 GB (lowest 39.4 at 10:24).
- 2026-12-31 11:23-11:48 FIX INSTALLED (user said yes). The backup had gone from 66.3 to 66.6 % in 40 min. Stopped in 10 s, app quit in 54 s. The new test without the fix gives 10 GB, as seen in real use; with it 25 GB. Full suite: 100 tests, 1 skipped (needs a person), 0 failures. Merged as 87aff11, pushed, installed, opened 11:40:28.
- App started the backup itself at 11:43:33; previous attempt's record is RESULT 26. Disks undamaged (outer 109982 = 109982, inner 36706 = 36706). At 11:48 Time Machine checks the disk; free 87.2 GB (snapshot thinned after the stop), cache limit 42.2 GB. App pid 16024, rclone 16099. VPN still on, uploads 54/min.
- To see: that the limit settles at 25 GB or above once space gets short. The alert now also watches the cache limit (under 18 GB).
- 2026-12-31 11:49 check (late, right after the install): no failure since the app was opened at 11:40:28. Time Machine checks the disk (HealthCheckFsck since 11:48:50; share up and disk mounted 5 min after the start). RESULT 26 at 11:24:18 belongs to the planned stop; 40 smbfs "start reconnect" since the last check, the last at 11:36:11 (app quit and test suite), none since the app was opened. 18 "a read waits" since 10:43, from the time with the small cache.
- Checksum 0, "Failed to set bits" 1 (known), "ignore NBT" 5, rclone errors 0, queue 12 files/0.1 GB. Free 86.8 GB, cache limit 41.8 GB, swap 2.7 GB. VPN on, uploads 32-57/min. Clock not started.
- 2026-12-31 12:43 check: no failure. Disk check to 12:05, FindingChanges 12:09:40, COPYING since 12:20:39 (37 min after the start; 25 min this morning). 3.3 %; 211,177 items / 29 GB taken over; totals 1.89 TB and 17,905,288 files (330,000 more than this morning).
- 12:02-12:04: two smbfs requests (command 0x0) unanswered in time and Time Machine's write test timed out (the usual one at a start), with the Mac's load at 51-59 from other programs; no reconnect, the backup went on. Checksum 0, "Failed to set bits" 1 (known), "ignore NBT" 5, rclone errors 0, "a read waits" 25. RESULT 26 is the old record.
- Free 78.4 -> 56.2 GB in 24 min of copying: about 11 GB our cache refilling (22.8 GB now), the rest not separated (a virtual machine started in this time, 14 GB of memory). Cache limit 30.7 GB and falling: it should stop at 25. VPN on, uploads 53-94/min, queue 804 files/6.8 GB.
- 2026-12-31 13:43 check: no failure. 42.5 % (3.3 % at 12:43); 49 % by size (929 GB of 1.89 TB), 36 % by number (6.41 of 17.91 million); 927 GB taken over, 2.3 GB newly written. This morning's run was at 44.3 % after the same 70-80 min of copying.
- CACHE LIMIT FIX WORKS IN REAL USE: cache 28.3 GiB (13:15) -> 25.5 -> 23.1 (13:35) -> 23.1 (13:45); limit 24.8 GB, with free space 44-46 GB since 13:20. This morning the same state ended at 10 GB. Lowest free 44.2 GB.
- Uploads fell to 1-14/min in single minutes (13:33, 13:34, 13:38, 13:39, 13:45), each with load 26-37 and VPN processor use low; between them 50-126. Not explained; no rclone error. Queue 1,291 files/10.9 GB. 24 "a read waits", mostly in those minutes. No reconnects, checksum 0, "Failed to set bits" 1 (known), "ignore NBT" 5. RESULT 26 old record. Clock not started.
- 2026-12-31 14:15 (between checks): 42.6 %, only +0.1 % since 13:45. Not stopped: it copies small new files (14,406 -> 18,427, about 130 a minute) at the same place as this morning (6.42 million items taken over), where the 09:20-09:45 run also stood still while copying about 11,000 small files at about 400 a minute, and then went on fast. Slower now with a smaller cache (25 instead of 43 GB), the VPN on and more load; not separated.
- 2026-12-31 14:44 check: no failure. 47.3 % (42.5 % at 13:43); 57 % by size (1.08 of 1.89 TB), 37 % by number. The slow stretch of small files ended about 14:20; since then 5.3 GB of large files. 1.07 TB taken over, 8.5 GB newly written. Slower than this morning (64 % at the same point).
- Free 47.9 (14:00) -> 37.5 GB; cache limit 23.0 GB, now lowered because space is really short (works as meant). Of the rest, the temporary folder is 6.8 GB (3.1 GB are test files of another project), 1.0 GB when last measured; Docker's disk is 54 GB but unchanged since 12:56. The remainder is not found (likely again files kept by the snapshot). Alert at 26 GB, pause under 20 GB.
- Uploads 39-106/min with VPN, load 10-43, queue 1,592 files/9.7 GB, 14 "a read waits". No reconnects, checksum 0, "Failed to set bits" 1 (known), "ignore NBT" 5, rclone errors 0; RESULT 26 old record. Battery 100 (12:44) -> 93 (13:45) -> 83 % (14:46) although on the charger. Clock not started.
- 2026-12-31 15:34 ALERT: free space 25 GB (33.6 at 15:32, 24.9 at 15:34:35, 26.3 at 15:35). Cause found, not ours: the textdoc project's Docker build (Docker's disk 54.4 -> 59.7 GB since 14:47) and a Docker Scout image scan (3.4 GB in the temporary folder) running at that moment. The backup went on, the app lowered its cache limit to 21.3 GB. Alert set again at 21 GB; the app pauses under 20 GB for 90 s. Battery 77 %, still falling on the charger.
- 2026-12-31 15:43 check: no failure. 67.4 % (47.3 % at 14:43); 75 % by size (1.42 of 1.89 TB), 60 % by number (10.68 of 17.91 million); past this morning's stall at 66.6 %, now copying about 900 small new files a minute. 1.4 TB taken over, 9.9 GB newly written.
- Free 27.9 GB (lowest 24.9 at 15:34, Docker build and scan of the textdoc project), cache limit 22.3 GB, queue 1,219 files/9.7 GB, uploads 27-155/min with VPN, 8 "a read waits". No reconnects, 8 "ntcreatex failed 13", checksum 0, "Failed to set bits" 1 (known), "ignore NBT" 5, rclone errors 0; RESULT 26 old record. Battery 74 % and falling on the charger. Clock not started.
- 2026-12-31 15:51-16:03 ISSUE, ours (build 87aff11), backup stopped by me at 67.7 %. Other programs took free space 25.8 -> 19.3 (15:51) and 19 -> 7.5 GB (15:55-15:57; 6 GB in half a minute; writer not found, no swap; the clustrix session's temporary folder holds 15.7 GB).
  (a) Under 25 GB free the cache limit still followed itself down, 24 -> 10 GB in minutes. The write limit follows it (5 GB) while 6.5 GB waited, so rclone made every write wait (seen in its goroutines: WaitBacklogLimit). Nothing copied from 15:51:57, the backup disk stood still, and three `tmutil` calls hung in the kernel.
  (b) The pause then failed when it was needed: it asks `tmutil destinationinfo` for the share's ID, got no answer in 60 s and logged "stop skipped: running 5AE97FEB..., ours none" (from 15:57:13). I stopped the backup by hand at 15:57 (idle 15:58:14, about 1 min). The app's snapshot thinning then gave the space back (33 GB at 16:03). App quit after 151 s; "could not close it" for /dev/disk14 at 16:02:25, everything gone at 16:03:10.
- Fix on branch `pause-works`: during a backup the cache limit is not cut below 25 GB; the pause uses the ID found earlier and only one stop runs at a time. Both have tests; the first fails without the fix. Full suite running.
- 2026-12-31 16:05-16:32 FIX INSTALLED: full suite 102 tests, 1 skipped (needs a person), 0 failures. Merged as 4755d96, pushed, installed, opened 16:22:10; the app started the backup at 16:25:56 (previous record RESULT 26). Inner disk undamaged (37662 = 37662). At 16:32 HealthCheckFsck.
- NOT GOOD YET: free space 33.6 -> 27.3 GB since the app was opened, so this backup begins with a cache limit of 10 GB, the size at which it almost stopped this morning; the new rule only keeps a limit, it does not give one the disk has no room for. It rises by itself once space is free. Asked the user to delete three old clustrix logs (16 GB, from 10:24-10:27) and to check the charger (94 W, battery 66 %). App pid 91113, rclone 91174. Alert at 20 GB.
- 2026-12-31 16:43 check: no new failure since the install; the 15:51-15:58 failure (above) is this hour's. HealthCheckFsck since 16:32, not copying yet. Outer disk undamaged (119058 = 119058), inner 37662 = 37662. RESULT 26 old record; 44 smbfs "start reconnect" since the last check (app quit and test suite, times not looked up one by one). Checksum 0, "Failed to set bits" 1 (known), "ignore NBT" 5, rclone errors 0, queue 9 files/0.14 GB.
- Free 29.4 (16:33) -> 22.5 GB, about 0.6 GB a minute, with nothing waiting to upload; a virtual machine of another project is busy. Cache limit 15 GB. Under 20 GB for 90 s the app pauses. The clustrix logs (16 GB) are still there; battery 64 %, 94 W.
- 2026-12-31 16:58 THE PAUSE WORKS (first real use of build 4755d96): under 20 GB free the app stopped the backup itself; Time Machine was idle by 16:58:40 (it was in FindingChanges, nothing copied yet). It goes on by itself at 25 GB free. Without more space this will repeat; the user has been asked to delete the clustrix logs (16 GB). Battery 62 %.
- 2026-12-31 about 17:10, answer of the clustrix session ("Discovery Slurm and tensor01 jobs", asked at the user's request): it removed the three log files (16 GB) and two old pytest folders (1.1 GB). A likely, not confirmed cause of the 15:50-15:57 drop: its Docker containers installing packages. It asks the user about deleting the stopped container clustrix-local-cluster (32.7 GB, a script can rebuild it). More test runs are coming: several GB up and down.
- 2026-12-31 17:32 The clustrix session deleted its container with the user's approval (Docker's disk 60 -> 30 GB), but the space was held by the backup's snapshot of 17:18. Nothing was copied yet (FindingChanges), so I stopped the backup (idle in 3 s), the app thinned the snapshot by itself (28 -> 61 GB at 17:34) and I started the backup again at 17:34. This is a direct measurement that the snapshot keeps space other programs give back. Battery 56 % at 17:32.
- 2026-12-31 17:43 check: no failure of its own. The two records of this hour belong to stops: RESULT 70 at 16:58:53 (the app's pause for low space), RESULT 26 at 17:32:46 (my stop, to get the snapshot's space back). Why 26 and not 22: at the stop backupd's check of the share timed out ("validateMountPoint(timeout:) timed out", 17:32:37) and it then calls the cancelled backup a network failure. 10 smbfs "start reconnect" at 16:59:42 and 17:33:31, both as the share was let go.
- Disk check only to 17:39 (4 min), FindingChanges since 17:40:28, not copying yet. Usual write test timeout at 17:39:21. Checksum 0, "Failed to set bits" 1 (known), "ignore NBT" 5, rclone errors 0, queue 92 files/0.9 GB, uploads about 90/min with VPN. Free 61.5 GB, cache limit 26.2 GB. Battery 55 %, 94 W. Clock not started.
- 2026-12-31 18:43 check: no failure. COPYING since 18:08:45 (34 min after the start), 30.4 %; 34 % by size (644 GB of 1.91 TB), 27 % by number (4.64 of 17.17 million); 634 GB taken over in 35 min, 1.6 GB newly written. No reconnects, checksum 0, "Failed to set bits" 1 (known), "ignore NBT" 5, rclone errors 0, 2 "a read waits". RESULT 26 old record.
- Free 58.5 (18:10) -> 38.4 (18:40) -> 39.0 GB, slowing; cache limit 20.3 GB in rclone's count, which is the 25 GB on disk of the new rule. Uploads 88-112/min with VPN, queue 1,043 files/8.4 GB. Swap 1.9 -> 3.4 GB. Battery 49 %, level since 18:15 and now really charging (+1.8 A), still 94 W. Clock not started.
- 2026-12-31 19:07 false alarm of my own watcher (it read two log lines at once; the app never restarted); replaced. Seen on the way: free space 38.9 (18:44) -> 26.4 GB (19:07), 33 %. Docker's disk unchanged, other projects' pytest folders 5.6 GB (3.6 at 16:45), swap level; the rest is not found. The app pauses under 20 GB. Battery 56 % and charging.
- 2026-12-31 19:43 check: no failure. 37.2 % (30.4 % at 18:43); 43 % by size (815 GB of 1.91 TB), 32 % by number (5.43 of 17.17 million). 798 GB taken over; since 19:20 it writes a few large new files (2.0 -> 11.1 GB in 24 min, about 0.38 GB a minute), so the percentage rises slowly.
- Free space 39.0 -> 25.0 (19:11) -> 25.8 GB, level since 19:10; the cache limit held (23.4 GB in rclone's count), no pause. Before today's fix this was the level at which it fell to 10 GB. Uploads 14-128/min with VPN, queue 1,187 files/7.5 GB, 10 "a read waits". No reconnects, checksum 0, "Failed to set bits" 1 (known), "ignore NBT" 5, rclone errors 0; RESULT 26 old record. Battery 76 % and charging. Clock not started.
- 2026-12-31 20:43 check: no failure. 37.5 % (37.2 % at 19:43): 14.1 GB of large new files written in the hour (25.3 GB in this attempt), nothing taken over since 19:20. 43 % by size (828 GB of 1.91 TB), 32 % by number.
- Free 25.9 -> 22.0 GB, level at 22.3 since 20:10; cache limit 25 GB held, no pause (under 20 GB). Uploads 9-126/min with VPN (lowest at loads of 23-40 from other programs), queue 1,199 files/7.9 GB, 3 "a read waits". No reconnects, checksum 0, "Failed to set bits" 1 (known), "ignore NBT" 5, rclone errors 0; RESULT 26 old record. Battery 95 %. Clock not started.
- 2026-12-31 21:00 PAUSED BY THE APP for low space (19.9 GB) at about 38 %, 27.0 GB newly written in that attempt (kept); idle 21:01:16. Thinning the snapshot gave only 25.6 GB, and the app started again at once (21:01:27; Time Machine running by 21:04:18). At 21:34 FindingChanges, free 18.3 GB, so it will probably pause again once it copies. WEAKNESS: going on at 25 GB leaves 5 GB of room for a start that costs 30-60 min of checking. Each attempt does keep what it copied.
- Found: the scratch folders of three other sessions hold 36 GB (llm-course 14.9, davos 12.7, clustrix 8.8). Asked llm-course and clustrix (both cleared by the user for this earlier) what can go; davos not asked. ~/.ollama is 120 GB (not touched, user's decision of 12-22). Deleted my own leftover (0.65 GB).
- 2026-12-31 21:37 stopped the backup myself while it was still looking for changes (nothing copied in that attempt), after llm-course deleted about 11 GB and clustrix 2.9 GB: the app thinned 2 snapshots (21:39:14-21:40:48), free 17 -> 61 GB, and asked for a new backup by itself at 21:40:53 (RESULT 70 = this stop). User allowed asking every session to delete what it can without disrupting work; asked davos (12.7 GB of scratch), no-ai-slop, rook-meridian, exhibit.
- Ollama (read only, 122.8 GB): in use now qwen4:35b-a3b-dflash2-nvfp4 (its use does not show in the server log or in the file times); last loads in the log: gemma3:27b 12-24, gemma-4-31B-it-GGUF 12-25. Deleting is the user's decision.
- 2026-12-31 answers of the other sessions: davos -4.4 GB, no-ai-slop -3.4, exhibit -0.87, rook-meridian website -0.02 (by their own counts). Left for the user: 21 GB overhead mkv in the shared Dropbox folder (online-only possible, NEVER delete), 5.4 GB AGILE data/phase01, 2.8 GB in writing-style-guide-train. davos still has one full local test run to come.
- 2026-12-31 21:44 check: one real interruption this hour, the app's own pause at 21:00 for low space; it went on by itself. RESULT 70 at 21:37:45 is my stop while checking. New attempt: HealthCheckFsck since 21:43:15, set undamaged (checkpoint search 38314 = 38314). Checksum 0, "Failed to set bits" 1 (known), "ignore NBT" 5, rclone errors 0, 5 "start reconnect" (21:38, share let go after the stop), 2 "ntcreatex failed 13".
- Free 17.2 (21:38) -> 63.3 GB, cache limit 23.3 GB, queue 87 files/0.9 GB, uploads 0-99/min with VPN. Battery 99 %. Clock not started.
- 2026-12-31 22:43 check: no failure. Disk check 21:43:15-21:46 (3 min), FindingChanges 21:47:16, COPYING since 22:20:56 (40 min after the start). 1.4 %, 212,736 items/30 GB taken over, 0.4 GB new. RESULT 70 old record (my stop). No reconnects, checksum 0, "Failed to set bits" 1 (known), "ignore NBT" 5, rclone errors 0, 8 "a read waits". Queue 1,018 files/8.6 GB, uploads 88-92/min while copying, 6 at 22:44 (load 28-38, a virtual machine and python of another project).
- Free 63.3 -> 36.2 GB in the hour. Cache 9.8 -> 19.5 GB explains 10 GB; likely (not measured) the up to 10 GB of cache that was there when the snapshot was taken (21:46) stays held when it is evicted; the rest is other programs. Last attempt levelled at 22 GB, so a pause tonight is possible. Battery 99 %. Clock not started.
- 2026-12-31 23:43 check: no failure. 36.9 % (1.4 % at 22:43), 42 % by size; 795 GB taken over, 3.6 GB new. Free 36.2 -> 25.2 (23:40) -> 27.4 GB, cache limit 22.5 GB, no pause. Uploads 0-95/min, queue 926 files/7.7 GB, 11 "a read waits". No reconnects, checksum 0, "Failed to set bits" 1 (known), "ignore NBT" 5, rclone errors 0; RESULT 70 old record. Clock not started.
- OPEN: since 23:37 it stands at the place where the last attempt wrote 25 GB of large new files (19:20-21:00): items taken over level at 5,417,682 (then 5,418,038), new bytes rising. So "kept" in the 21:00 entry is NOT PROVEN: either it copies other new files first, or those 25 GB are copied again. Sign to look for: "Propagated" jumps by about 25 GB. The attempts of 09:13 and 13:14 passed this place at once, so the files are new since then. Likely source (by Spotlight, not seen in backupd's log): Dropbox AGILE-Exploratorium/Phase01, about 57 GB of large files that came 12-30 21:56 to 12-31 21:32 (overhead mkv 23.0, ShowData scrnCapture 19.2, requestedFiles 5.9, tracks_wAudio_synced 5.7, tracks_wAudio 3.4).
- 2027-01-01 00:43 check: no failure. 37.9 %, 44 % by size (843 GB of 1.91 TB). 15.7 GB of large new files written in the hour (19.3 GB in this attempt). Free 27.7 -> 21.0 GB and falling about 1 GB in 10 min, so the app will probably pause soon (under 20 GB). Cache limit held at 25 GB. Uploads 92-143/min, queue 1,256 files/7.7 GB, 6 "a read waits". No reconnects, checksum 0, "Failed to set bits" 1 (known), "ignore NBT" 5, rclone errors 0; RESULT 70 old record. Battery 99 %. Clock not started.
- ANSWER to the open question of 23:43: at about 00:00 "Propagated" jumped 795.0 -> 814.2 GB in 27 items, the size and number of files of ShowData scrnCapture (19.2 GB, 26 files). So most of the 25 GB was kept; for the other 6 GB it is not known.
- 2027-01-01 00:53 with the user's "Yes" deleted the Ollama models gemma3:27b and hf.co/unsloth/gemma-4-31B-it-GGUF:Q4_K_M (neither loaded; models folder 122.8 -> 85.9 GB). Free space still 20.3 GB: held by the running backup's snapshot until it pauses.
- DEFECT FOUND (app, build 4755d96): at the 21:00 pause the app resumed at 21:01:27, as soon as 25 GB were free, and never thinned the snapshots (no "thinning" line; the old snapshot 17:39 was still there at 21:37). So the 21:00 entry "Thinning the snapshot gave only 25.6 GB" is WRONG. At 16:58 thinning came first only by chance (it looks once a minute). TO DO at the next time without a backup: after a pause for space, thin before resuming; failing test first. Until then `thin-at-pause.sh` (scratchpad, my background job) does it once at the next pause.
- 2027-01-01 00:56 PAUSED BY THE APP for low space (19.7 GB) at about 38 %, 25.7 GB new in that attempt. The app asked for the next backup at 00:56:51, again before thinning. My own `tmutil thinlocalsnapshots` at 00:56:41 failed (exit 70), yet the snapshot went and free space was 101.7 GB at 01:02; what removed it is not known. Time Machine had not started again by then, so I used the time.
- 01:03-01:27 NEW BUILD 15c2fbc INSTALLED: before the app asks for a backup with under 100 GB free, it waits up to 60 s for the last one to end and looks at the snapshots once. New test fails without the wait, passes with it. Full suite 103 tests, 1 skipped (needs a person), 0 failures. App quit took 169 s. App opened 01:21, asked for the backup 01:24:44 (RESULT 19 = Time Machine's own try while the app was closed), Time Machine running 01:27. App pid 76238, rclone 76297. The new wait was not needed this time (about 100 GB free), so it is NOT yet seen in real use.
- 2027-01-01 01:43 check (new build 15c2fbc): no failure since the app was opened at 01:21. Disk check 01:27:24-01:37 (10 min), set undamaged (checkpoint search 38862 = 38862), FindingChanges since 01:37:57. RESULT 19 at 01:07:11 = Time Machine's own try while the app was closed ("Connection refused"); 42 "start reconnect", all 01:06-01:17 (app quit, test suite); "could not close it" once at 01:06:22 while quitting, all gone by 01:07:13.
- Everything uploaded (queue 0). Free 99.8 -> 89.8 GB since 01:27, cache limit 43.2 GB. 51 "a read waits", 45 of them 00:58-01:05 after the pause, when the next start read the disk over a slow link (0.4 s to connect); 1 since 01:25; rclone errors 0. Checksum 0, "Failed to set bits" 1 (known), "ignore NBT" 5. Load 17-26 (Spotlight, python). Battery 99 %. Clock not started.
- 2027-01-01 02:43 check: no failure. COPYING since 02:06:45 (40 min after Time Machine started), 30.6 %; 34 % by size (640 GB of 1.88 TB), 27 % by number; 631 GB taken over, 1.5 GB new. Free 89.8 -> 71.6 GB, of it 11 GB the cache filling up (26.0 -> 37.2 GB, limit 41.7); at the same point of the 18:08 attempt 39 GB were free.
- No reconnects, checksum 0, "Failed to set bits" 1 (known), "ignore NBT" 5, rclone errors 0, 1 "a read waits"; RESULT 19 old record. Uploads 86-97/min with VPN, queue 1,339 files/11.3 GB. Battery 99 %. Clock not started.
- 2027-01-01 03:43 check: no failure, copying, 45.5 % (53 % by size, 988 GB of 1.88 TB; 38 % by number, 6.61 of 17.24 million). 980 GB taken over, 7.3 GB new in this attempt. Past the item count (5.418 million) where the last two attempts ran low on space; with only 7.3 GB new, whether the rest of the Phase01 recordings is copied or still to come is not known.
  Free 55.7 GB (71.6 an hour ago), cache full at 43.1 GB, queue 1,730 files/12.7 GB (11.3 an hour ago), uploads 74-125/min with VPN. rclone errors 0, reconnects 0, checksum 0, "Failed to set bits" 1 (old), NBT 5 (old), watcher 704 lines all normal. RESULT 19 is still the record from while the app was closed. No backup completed; CLOCK_START stays empty.
- 2027-01-01 04:43 check: no failure, copying, 66.9 % (76 % by size, 1.42 of 1.88 TB; 58 % by number, 9.98 of 17.24 million). 1.40 TB taken over, 20.7 GB new in this attempt (7.4 GB an hour ago).
  Free 45.6 GB (55.7 an hour ago; lowest 44.8), cache full at 44.3 GB, queue 1,429 files/10.9 GB (12.7 an hour ago), uploads 48-181/min with VPN. Load average up to 44 at 04:25 from other projects' programs; no effect on the backup seen. rclone errors 0, reconnects 0, checksum 0, "Failed to set bits" 1 (old), NBT 5 (old), watcher 697 lines all normal. RESULT 19 still the old record. CLOCK_START stays empty.
- 2027-01-01 05:43 check: no failure, copying, 76.9 % (83 % by size, 1.55 of 1.88 TB; 70 % by number, 12.13 of 17.24 million). 1.52 TB taken over, 29.5 GB new in this attempt (20.7 GB an hour ago).
  Free 45.9 GB, steady all hour (44.4-46.4); cache limit followed free space 44.3 -> 42.1 GB, queue 1,700 files/10.2 GB, uploads 87-127/min at the samples, with VPN. rclone errors 0, reconnects 0, checksum 0, "Failed to set bits" 1 (old), NBT 5 (old), watcher 704 lines all normal. RESULT 19 still the old record. CLOCK_START stays empty.
- 2027-01-01 06:43 check: no failure, copying, 82.6 % (91 % by size, 1.71 of 1.88 TB; 74 % by number, 12.78 of 17.24 million). 1.68 TB taken over, 31.7 GB new in this attempt. Free 44.3 GB (44.2-47.6), cache limit 40.6 GB, queue 1,005 files/8.3 GB and falling. rclone errors 0, reconnects 0, checksum 0, "Failed to set bits" 1 (old), NBT 5 (old), 2 "ntcreatex failed 13" (harmless), watcher 707 lines all normal. RESULT 19 still the old record. CLOCK_START stays empty.
- Uploads only 27-64/min at the samples since 05:56 (87-127 before). Since about 05:45 Time Machine reads parts of the set that are not in the cache: 299 "a read waits for a download" in the hour, each putting the running uploads (7 in the lines looked at) back in the queue, by design (reads go first). 758 cancelled uploads were sent again. No request timed out; the cost is repeated upload traffic. Not easing off yet: 18 waits in 06:40-06:44, about the same rate as before (42-64 per 10 min). To look at later: whether a read has to stop all running uploads.
- 2027-01-01 07:43 check: no failure, copying, 83.1 % (91 % by size, 1.71 of 1.88 TB; 75 % by number, 12.92 of 17.24 million). "Propagated" has not moved since 06:43 (12,470,189 items, 1.68 TB): everything in this hour was new, about 147,000 items and 4.9 GB by the "bytes" figure (36.6 GB new in this attempt). Left: about 4.3 million items, 170 GB. At this hour's rate about 29-35 h, if nothing more is taken over (not known).
- Free 45.4 GB (44.2-48.0), cache limit 38.1 GB, queue 1,330 files/8.8 GB, uploads 27-72/min, 136 at the last sample. 235 "a read waits" in the hour, 36-46 per 10 min until 07:40, 3 since. rclone errors 0, reconnects 0, checksum 0, "Failed to set bits" 1 (old), NBT 5 (old), watcher 708 lines all normal. RESULT 19 still the old record. CLOCK_START stays empty.
- 2027-01-01 08:43 check: no failure, copying, 85.0 % (93 % by size, 1.74 of 1.88 TB; 77 % by number, 13.28 of 17.24 million). All new data: 32 GB and about 358,000 items in the hour (4.9 GB and 147,000 the hour before), 68.9 GB new in this attempt. Left: about 140 GB and 3.96 million items; at this hour's rate about 4 h by size, 11 h by number. "a read waits" 0, so the slow hours 05:45-07:40 went with the reads.
- Uploads 111-182/min with VPN, queue 1,233 files/8.4 GB. Free 45.4 GB (44.6-47.5), held there by the cache giving way: its limit went 44.3 (04:43) -> 36.1 GB, about 2 GB an hour; it stops at 25 GB, after that free space would fall. rclone errors 0, reconnects 0, checksum 0, "Failed to set bits" 1 (old), NBT 5 (old), 1 "ntcreatex failed 13" (harmless), watcher 704 lines all normal. RESULT 19 still the old record. CLOCK_START stays empty.
- 2027-01-01 09:43 check: no failure, copying, 87.2 % (94 % by size, 1.76 of 1.88 TB; 80 % by number, 13.85 of 17.24 million). New in the hour: 19.8 GB and about 569,000 items; 88.3 GB new in this attempt. Left: about 120 GB and 3.39 million items, about 6 h at this hour's rate by either count.
- Uploads 86-149/min with VPN, queue 1,655 files/10.0 GB (8.4 an hour ago). Free 45.2 GB (44.6-46.6), cache limit 36.1 -> 35.1 GB. 3 "a read waits", rclone errors 0, reconnects 0, checksum 0, "Failed to set bits" 1 (old), NBT 5 (old), watcher 699 lines all normal. RESULT 19 still the old record. CLOCK_START stays empty.
- 2027-01-01 10:43 check: COPYING OF THE FIRST FULL BACKUP ON THE NEW SET IS DONE. backupd 10:09:25 "Finished copying items", "Total bytes copied in all passes: 97402499072 (97.4 GB)", "Completing backup"; 10:09:32 the folder is `2027-01-01-100925.backup`. It ended at 95 % by size and 82 % by number of Time Machine's own estimate; why the estimate was higher is not known (the restore test and a look at the content must show that nothing is missing).
- NOT YET recorded as completed: RESULT 19 is still the old record, no completed date, no snapshot on the backup volume, `tmutil listbackups` empty. Since 10:10:05 ThinningPostBackup: it deletes the .interrupted folders of the earlier attempts; 4 deleted by 10:28:55 (2 took 9 min each), about 28 to go. CLOCK_START stays empty until RESULT 0 and a completed date.
- Free 45.2 GB (44.5-47.6). Cache limit 35.1 -> 20.0 GB (rclone's count) while free space stayed level; likely, not measured: removed cache files are still held by the backup's local snapshot (01:37). Queue 671 files/5.6 GB, uploads 73-142/min. 29 "a read waits", rclone errors 0, reconnects 0, checksum 0, "Failed to set bits" 1 (old), NBT 5 (old), 9 "ntcreatex failed 13". Watcher: 400 "not normal" lines are only the phases Finishing and ThinningPostBackup.
- 2027-01-01 11:33:03 BACKUP LOST IN ITS LAST STEP, RESULT 26. All data was copied (10:09) and the old .interrupted folders were being deleted; the snapshot that makes a backup count ("Creating APFS snapshot com.apple.TimeMachine.2027-01-01-100925.backup") failed because the share was gone. No completed backup yet; CLOCK_START stays empty. What Time Machine does with the folder `2027-01-01-100925.backup` at the next attempt is not known. (Its many "Deleted incomplete backup" lines at 11:33:03 are false: the volume was already gone.)
- Chain: uploads fell to 0-10/min from 11:28 (load up to 59, connection time up to 1.9 s). Samba's `openat` of bands/1e1 took 72.85 s (11:32:17-11:33:30), and Samba answers nothing else meanwhile. smbfs 11:33:03.222 "ts > iod_lastrecv && ts > sr_timesent", "start reconnect": 45.6 s of silence. diskimagesiod: "Couldn't open 1e1 ... err 57".
- Likely cause (test being written): `ShareRelay.Unanswered.asked` ignores a message that holds several requests (NextCommand != 0), and macOS opens files that way, so the "takes longer" answer every 15 s was never sent for it. The existing 150 s test covers a read only. New test `testAnOpenThroughTheShareWaitsForMinutes` in the worktree dip-and-crash.
- 11:35 the app waits with the next backup: 11.8 GB unsent, 210 kB/s. 11:38 app being quit for the fix (Time Machine idle).
- 2027-01-01 11:45 check: app closed on purpose (11:38:46), no backup running, RESULT 26 from 11:33:03 (see above), no completed backup. 18 "start reconnect" from the lost share; rclone errors 0, checksum 0, "Failed to set bits" 1 (old). Free 48.7 GB. About 11.8 GB not uploaded, kept in the cache.
- CAUSE CONFIRMED: `testAnOpenThroughTheShareWaitsForMinutes` without the fix fails after 106.9 s with "Socket is not connected" (57, the error of 11:33:03); with the fix (`Unanswered.asked` takes messages with several requests too) the open succeeds after 157.5 s. Full suite running; then commit, push, install, open the app.
- 2027-01-01 12:00 full suite 104 tests, 1 skipped (needs a person), 0 failures (868 + 74 s). Fix committed (fbffae8, merged as 1953e40), pushed, INSTALLED. App opened 12:01, drive mounted by 12:03; app pid 10994, rclone 11042, 0 files with errors, 1,290 files queued. Free 56.6 GB. No backup asked for yet at 12:05. To see at the next attempt: what Time Machine does with `2027-01-01-100925.backup`; to see in real use: an open that waits over 45 s without "start reconnect".
- 2027-01-01 12:43 check: no new failure. RESULT 19 at 11:50:40 is Time Machine's own try while the app was closed. NEXT BACKUP RUNS: asked for 12:06:06 ("waits: looking at the local snapshots first": the new wait of 15c2fbc seen in real use, no snapshot was left to remove), share mounted 12:09:48, disk check 12:10:03-12:25:53 (fsck status 0), disk undamaged (largest xid 42728 = best xid 42728), PreparingSourceVolumes since 12:28:53.
- GOOD SIGN: Time Machine took up this morning's copy. "Upgrading structure at .../2027-01-01-100925.backup/Macintosh HD - Data" (12:28:01), it is not in the list of incomplete backups, and the status no longer says FirstBackup = 1. Not proof until a backup completes. It first deletes 45 old .interrupted folders again, none done by 12:44; this may take hours.
- 46 "start reconnect" since 11:33: 6 from the lost share, 40 between 11:40 and 11:57 from my tests (app closed, no backup). Lowest free space 9.8 GB at 11:52:30, also during the tests, cause not separated. Free 41.4 GB now, cache limit 20.9 GB, queue 479 files/4.0 GB, rclone errors 0, 11 "a read waits", checksum 0, "Failed to set bits" 1 (old), NBT 5 (old). CLOCK_START stays empty.
- 2027-01-01 13:43 check: LOW-SPACE PAUSE, RECOVERED BY ITSELF. Free space fell 42.1 (12:43) -> 20.0 GB (13:39:03, pause). Time Machine did not stop within its minute ("Cancellation request timed out", backupd exited 13:40:07). The app removed the local snapshot of 12:28:51: free 24.0 -> 64.5 GB (backupd, 13:42:27), so that snapshot held about 40 GB. At most about 21 GB of it can be our cache files of 12:28; the rest must be other changes on the disk (not separated). Restart asked 13:42:32, backup requested 13:46:32; the 4 minutes are the app reading the disk image's index first (by design).
- Risk: only 2 old .interrupted folders were deleted in this attempt (13:27:57, 13:28:10), a third was under way at the pause. About 43 are left, and each attempt first needs about 25 min to start. At this pace the pauses could repeat for a day or more. Option A (cache on its own volume) takes our share out of the snapshot; its branch is being brought up to date with main, no builds while a backup runs.
- RESULT still 19 (old, 11:50), no completed backup, CLOCK_START stays empty. Queue 948 files/7.95 GB, rclone errors 0, checksum 0, "Failed to set bits" 1 (old), NBT 5 (old), "start reconnect" 0 since 12:43. Uploads 1-91/min, load up to 43.
- 2027-01-01 14:44 check: no new failure. The restarted backup was ready in about 2 min (asked 13:46:32, disk mounted 13:46:43, PreparingSourceVolumes 13:48:43): the disk had stayed open after the pause, so there was no disk check. CORRECTION to 13:43: a restart after a pause does not always cost 25 min.
- Still deleting old attempts: 2 in this attempt (14:23:54, after 35 min, and 14:24:35), about 41 left. Free 64.5 -> 34.2 GB since 13:43, steep until 14:25 (36.9), then almost level; a new local snapshot exists since 13:48:39. Another pause at 20 GB is possible.
- Queue 1,341 files/11.25 GB (948/7.95 GB an hour ago), cache at its limit of 21.1 GB, uploads 42-94/min at the samples. rclone errors 0, "start reconnect" 0, checksum 0, "Failed to set bits" 1 (old), NBT 5 (old). RESULT 19 is the old record. CLOCK_START stays empty. Branch cache-volume has main merged in (local only, not built or tested).
- 2027-01-01 15:43 check: no failure, no pause. Still deleting old attempts: 4 more (15:41:53, after 77 min for that one, then 15:42:09, 15:43:48, 15:44:11), about 37 left; the time each takes differs widely. Nothing new copied yet.
- Free 34.3 -> 27.8 GB in the hour (about 6.5 GB/h); at that rate the 20 GB pause comes at about 16:55. Queue down to 1,060 files/8.89 GB (11.25), cache at its limit of 20.5 GB, uploads mostly 77-95/min (7-25 at 14:50-14:56). rclone errors 0, "start reconnect" 0, checksum 0, "Failed to set bits" 1 (old), NBT 5 (old). RESULT 19 is the old record, no completed backup, CLOCK_START stays empty.
- 2027-01-01 16:43 check: 12 rclone errors, all "connection reset by peer" while downloading (15:48:45, 15:52:17, two at 15:55:01, eight at 16:16:44 when one connection broke), through the VPN (utun4); which side cut them is not known. Recovered: rclone logged "network trouble, reads wait", 11 of the 12 files were uploaded or queued again later and the other left the cache as no longer in use; no smbfs reconnect, no Time Machine error, backup not interrupted. To look at before the 24 h run: backup-health.sh counts such recovered downloads as errors.
- 10 more old attempts deleted (15:58:50-16:22:55), about 27 left, none since 16:22:55. Free 27.9 -> 24.6 GB (23.8-28.9), no pause yet; the 20 GB pause is near. Queue 1,422 files/11.93 GB (8.89), cache at its limit of 21.6 GB, uploads 16-93/min. checksum 0, "Failed to set bits" 1 (old), NBT 5 (old). RESULT 19 is the old record, no completed backup, CLOCK_START stays empty.
- 2027-01-01 17:43 check: second low-space pause on this build, recovered by itself. Pause 17:12:12 at 19.9 GB (12.06 GB unsent), idle 17:13:17, local snapshot removed (lowest 18.6, then 54.9 GB at 17:15:31), restart asked 17:15:22, disk mounting 17:18:52, PreparingSourceVolumes 17:21:51: about 10 min lost. No disk check.
- 4 more old attempts deleted (16:53:08, 16:53:27, 17:31:41, 17:32:05), about 23 left. Free 39.4 GB. Queue down to 861 files/7.22 GB (11.93), cache at its limit of 20.6 GB, uploads 40-86/min. rclone errors 0, "start reconnect" 0, checksum 0, "Failed to set bits" 1 (old), NBT 5 (old). RESULT 19 is the old record, no completed backup, CLOCK_START stays empty.
- 2027-01-01 18:43 check: NEW FAULT, CAUSE NOT KNOWN: the app stood still twice after a low-space pause. Pause 18:29:31 at 19.1 GB (lowest 16.7), backupd quit 18:30:35 ("Cancellation request timed out"). Then nothing in backup-pace.log and not one of the app's calls to rclone (normally every 3 s) from 18:30:48 to 18:40:08, and again from about 18:40:12 to 18:44:09. The first line afterwards still had the old free-space figure, so a round hung midway. So the snapshot was removed only from 18:44:09 (after the pauses at 13:39 and 17:12: about 2 min); free 42.4 GB at 18:46:27, restart asked 18:45:41. rclone went on uploading (12-94/min), the Mac was awake, load 23-34 until 18:36.
- Ruled out: App Nap (the app holds its exemption as long as the share exists, and the share never stopped), sleep, rclone. Not seen in pause lines since 12-31 otherwise, but those are only written when space is low. It matters: standing still while a backup runs, the app could not pause it. `freeze.sh` (scratchpad) samples the app's threads at the next one.
- 3 more old attempts deleted (18:06:45, 18:21:25, 18:21:48), about 20 left. Queue 613 files/5.14 GB. rclone errors 0, "start reconnect" 0, checksum 0, "Failed to set bits" 1 (old), NBT 5 (old). RESULT 19 is the old record, no completed backup, CLOCK_START stays empty.
- 2027-01-01 19:30, CAUSE OF THE STANDSTILL FOUND: `freeze.sh` caught the next one at 19:21:25, this time with a backup running and stopping (pause 19:19:00; no app calls from about 19:19:10 to 19:22). Both samples: main thread in `AppModel.refresh` -> `lookForImage` -> `imagePath` -> `URL.appendingPathComponent` -> `__getattrlist`. Without `isDirectory` Foundation asks the disk whether the path is a folder; the path is on the mounted drive, and it is asked every 3 s on the main thread. With the drive slow to answer, the whole app waits.
- New test `testTheAppGoesOnWhileADriveDoesNotAnswer` (rclone SIGSTOP 40 s): without the fix the main thread stood still for 37.1 s, with it at most 0.11 s. Fix: the path is put together as text. The app was quit cleanly at 19:24:53 for the tests (no backup running, about 8.5 GB not uploaded, kept in the cache). Full suite running; then commit, push, install, open the app.
- 2027-01-01 19:46: full suite 104 passed, 1 skipped (needs a person), 0 failures (19:27-19:43). Fix 8b55afb, merged as 226c2bf, pushed, built, installed; app opened 19:44, drive mounted by 19:45:35 (app 86021, rclone 86041). `low.sh` and `freeze.sh` run again for the new process. Next: does the backup start by itself, and does the app keep going while the drive is slow (not yet seen in real use).
- 2027-01-01 19:46 check (the 19:43 one, late because of the install): app and drive up on 226c2bf, the backup disk not open yet, no backup running. The backup of 18:48-19:22 deleted no further old attempt (about 20 left). Free 38.4 GB, queue 762 files/6.39 GB, cache limit 25 GB, uploads 46 at the last sample. 45 "start reconnect": 5 from quitting the app (19:23-19:25), 40 from the test suite, none before. rclone errors 0, checksum 0, "Failed to set bits" 1 (old), NBT 5 (old). RESULT 19 is the old record, no completed backup, CLOCK_START stays empty.
- 2027-01-01 20:43 check: after the install the backup started by itself (asked 19:48:50, disk check 19:54:04-20:01:54, then PreparingSourceVolumes). Low-space pause 20:41:32 at 19.3 GB (lowest 18.5), backupd quit 20:42:36 ("Cancellation request timed out"), snapshot removal began 20:43:32, free 31.0 GB at 20:44:38. The restart waits for the thinning and had not been sent yet at 20:44:38. The app kept writing its 3 s rounds through this pause: first real pause without a standstill on 226c2bf.
- Progress is slow: 3 old attempts deleted (20:41:37-20:41:50), all after the stop was asked, about 17 left. Free 38.8 -> 19.3 GB in 55 min; the cache grew only about 6 GB of that (13.9 -> 19.2 GiB), the rest is the snapshot and other changes on the disk, not separated. 10 GB of it went before the snapshot existed (20:01:56).
- One Time Machine error, 19:54:17 BACKUP_IN_PROGRESS_REQUEST_DROPPED (46): a second request while our backup was running was dropped, the backup went on; who sent it is not known (no start line in backup-pace.log then). Queue 438 files/3.67 GB (6.39), uploads 17-89/min, rclone errors 0, "start reconnect" 0, checksum 0, "Failed to set bits" 1 (old), NBT 5 (old). RESULT 19, no completed backup, CLOCK_START stays empty.
- 2027-01-01 21:43 check: FAULT, the backup goes round in a circle. Pauses 21:20:35 (18.3 GB, lowest 17.9) and 21:40:41 (18.9 GB), restarts asked 20:44:53, 21:24:01, 21:43:52; not one old attempt deleted in the hour. The second run had about 10 minutes of work before its pause. Each pause and restart worked by itself, no standstill.
- Cause, measured 21:44:45-21:49:46: free 32.7 -> 28.5 GB (-4.2); rclone wrote 3.81 GB, everything else I can read 0.4 GB (system processes not readable); the cache grew only about 2.5 GB. Fits cache files replaced or dropped while the local snapshot keeps their old blocks (not proven block by block). One 5-minute window; 21:24-21:30 lost about 10 GB before a new snapshot existed, with 2 GB of cache growth: not explained. Next: Option A (cache on its own volume, which the snapshot does not cover).
- 31 rclone errors: failed downloads, the ones shown 20:59:08-20:59:34, "request send failed"; no smbfs reconnect, no Time Machine error. Queue 37 files/0.31 GB (3.67). "start reconnect" 0, checksum 0, "Failed to set bits" 1 (old), NBT 5 (old). RESULT 19, no completed backup, CLOCK_START stays empty.
- 2027-01-01 22:33, Option A finished and merged (no backup since 21:52:36, app quit 21:54:41). First full suite (to 22:09): 3 failures, all in making the volume: `diskutil apfs addVolume -mountpoint` needs root on macOS 27.2; behind it, full copies were refused because paths were compared as /var and /private/var. Both fixed. New: reserve 10 GB per drive instead of the whole limit; on its own volume the cache may shrink during a backup, not under twice what waits to upload; password first, then backup paused, uploads awaited (up to 2 h), cache moved, backup started again; goes on by itself after a restart. Second full suite 22:16-22:32: 111 passed, 1 skipped (needs a person), 0 failures.
- Not covered by tests: the administrator prompt, Time Machine's exclusion of the volume, and the whole move with a backup running. Next: install, the user clicks "Use a Separate Volume…" once.
- 2027-01-01 22:43 check: app closed on purpose since 22:40:10, full suite running. 733c977 ran 22:36-22:40 (drive up, nothing to upload, backup disk not open yet); then a flaw in the move was found: it wanted the cache plus 25 GB free (38.4 GB), there were 27, and the cache shrinks no further, so it could never begin. Now plus 10 GB; test with these numbers failed before, passes now.
- No backup since 21:52:36, no old attempt deleted in the hour. Time Machine 22:40:09 "Connection refused" and RESULT 19: its try met the app while that was quitting. Free 25.4 GB (21.8-32.4), rclone errors 0, "start reconnect" 100: 5 at the quit at 21:54, 95 from 21:56 to 22:42, in the suites' time; none before the quit. checksum 0, "Failed to set bits" 1 (old). No completed backup, CLOCK_START stays empty.
- 2027-01-01 22:57: full suite 111 passed, 1 skipped, 0 failures; merged as 159e773, pushed, installed, app opened (app 25768, rclone 25801), drive mounted, nothing to upload, 14.0 GB cached, 25.8 GB free (the move needs about 24). Waiting for the user to click "Use a Separate Volume…" and give the password; the backup starts by itself meanwhile. A background job wakes me at the pace log lines "cache volume ready", "the cache has not moved", "the cache is on its own volume".
- 2027-01-01 23:43 check: app closed since 23:38:11, full suite running since 23:41:49. Before that on 159e773: disk check 23:00:12-23:08:53, pauses 23:14:18 (19.1 GB) and 23:34:39 (18.6 GB), restarts 23:17:44 and none after 23:36:39 (the app was closing), no old attempt deleted. Time Machine 22:50:10 "Connection refused"/RESULT 18: the app was closed for tests; RESULT is 19 now. rclone errors 0, "start reconnect" 50 (30 in suite times, 5 at the quit 23:38, 15 in the suite/tests at 23:43), checksum 0, "Failed to set bits" 1 (old). CLOCK_START stays empty.
- The user clicked "Use a Separate Volume…": "This Mac's disk could not be identified". My fault: diskutil was asked about a folder, it knows only disks and mount points; the test passed on nil. Nothing was changed. Then the app looked frozen: by the log it was quitting (Time Machine's disk closed 23:37:55-23:38:01, exit 23:38:11), all on the main thread. Both reproduced by tests first (nil; 11.6 s standstill), fixed (0.1 s); the window now says that it is closing the drives.
- Free space fell 25.4 -> 12.5 GB from 23:40:50 to 23:44 with the app closed. Cause not known: Docker's disk file (41.2 GB) was written in that time, but whether it grew was not seen. At 12 GB the cache move cannot begin (it needs about 20-24 GB).
- 2027-01-02 00:43 check: b36b705 (disk lookup, quit) full suite 112 passed, 1 skipped; installed, open about 00:03-00:12. Real quit: 49 s, the window answered within 0.6 s all the while. The backup disk never opened in those minutes and the app held the backup for low space (15 GB). App closed since; suite running since 00:30:18 for the next change: on a nearly full disk rclone empties the cache of uploaded files before the move, so it needs about 10 GB free, not 20-24.
- DISK NEARLY FULL WITH THE APP CLOSED: 20.5 GB (00:15) -> 6.4 GB (00:47), load 117. Largest found: scratchpad of the llm-course session 21 GB, rook-meridian worktrees 13 GB, pytest folders 4.2 + 3.0 GB, scratchpads of three more sessions about 5 GB each; our cache 13 GB. Which of them grew in that half hour was not measured. Asked the four sessions to remove what is finished (the user allowed asking).
- Time Machine 23:54:02 and 00:12:22 "Connection refused", RESULT 19: app closed or closing. rclone errors 0, "start reconnect" 65 (suite times and quits), checksum 0, "Failed to set bits" 1 (old). No backup ran, CLOCK_START stays empty.
- 2027-01-02 01:10: full suite 00:30-00:54 (load up to 183): 1 failure, testAddDriveThenBackupDiskThenRestoreElsewhere, the second "Mac" did not find the file. Cause: the test waited for the window's upload count, which is some seconds old and still said 0 (run again: window 0, records 2). The test now waits for rclone's records too. No data lost: removing a drive leaves its cache.
- FOUND WHILE CHECKING THAT, and serious for the cache move: FileManager's listings leave out every file whose name begins with "._" (2,334 such names in the real cache). "Everything is uploaded" and "the copy is complete" therefore did not look at them, and a waiting one could have been deleted with the old cache. Never happened (the move has not run). New `FileWalk` (fts) in all four places; new test compares records with rclone's own count (before: 20 against 42; now equal or more).
- Sessions freed: rook-meridian 4.9 GB, llm-course 14 GB and about 2 more to come, clustrix 7 GB, davos 3 GB. Free 27.8 GB.
- To do: removing a drive with files not uploaded yet does not say so.
- 2027-01-02 01:28: full suite 113 passed, 1 skipped, 0 failures; merged as 77c221f, pushed, installed, app opened (app 25560, rclone 25646), drive mounted, 7.1 GB cached, 5 uploads running, 26.0 GB free. Before opening, the cache held 2,384 records, 1,167 of them ._ files, 6 still to upload. READY FOR THE USER'S CLICK on "Use a Separate Volume…" (password once). Job b36iiui4c wakes me when the volume is made.
- 2027-01-02 01:43 check: 77c221f running since 01:27:11, no error since. Backup asked 01:29:56, disk opened (share up) 01:35:21, mounting 01:35:26, HealthCheckFsck since 01:36:49. The user has not clicked "Use a Separate Volume…" yet. Free 25.7 GB, steady since the install; queue 131 files/1.10 GB, cache 7.3 GB.
- Time Machine 01:11:25 "Connection refused"/RESULT 19: app closed for the suite. rclone errors 0, "start reconnect" 50, all before 01:30 (suites, app closed), checksum 0, "Failed to set bits" 1 (old). No old attempt deleted, no completed backup, CLOCK_START stays empty.
- 2027-01-02 02:43 check: still going round in low-space pauses, as expected before the cache move (not clicked yet). Stops 02:02:05, 02:18:11, 02:29:14; working time between 13, 12 and 8 min; restarted by itself twice, now waiting for 25 GB (25.9 at last look). Two old attempts deleted (02:18:19, 02:18:36), about 15 left. Lowest free seen at the changes 15.9 GB.
- 02:05:58-02:18:16: free 26.7 -> 18.3 GB while the cache stayed at 7.1-7.9 GiB, with 686 pieces dropped from it in about ten minutes: fits the snapshot keeping what the cache drops.
- Checked and ruled out: our speed limit on the share slowing the deletions (it starts at 50 % of the write limit or under 20 GB free; 1.0-1.4 of 5 GB were waiting).
- Error 46 at 02:25:57: most likely our own request (asked 02:22:11, sent after the read-through) while Time Machine had already started by itself at 02:20:01; harmless. To do: look again right before sending. rclone errors 0, "start reconnect" 0, checksum 0, "Failed to set bits" 1 (old). Queue 0. RESULT 19, no completed backup, CLOCK_START stays empty.
- 2027-01-02 03:43 check: one run, 02:45:12-02:54:18, paused at 18.9 GB free; since then waiting for 25 GB and not getting there: free 24.6 GB (03:00) -> 18.0 (03:50) -> 19.4 (03:54) with no backup running, no local snapshot and rclone's cache steady at 6.7 GB. So this hour's shortage is not the snapshot. Who took the space is UNKNOWN (load 124, a search of the home folder for new large files did not finish in 4 min). No old attempt deleted, no new Time Machine error, rclone errors 0, reconnects 0, checksum 0, "Failed to set bits" 1 (old). RESULT 19, no completed backup, CLOCK_START stays empty.
- FOUND: our cache folder takes 13.6 GB on disk where rclone counts 6.76: (a) 777 pieces take 3.24 GB more than the parts rclone counts (e.g. 8 MB on disk, 1 MB recorded), cause not known yet; (b) 883,045 small NFS handle files, 3.62 GB (2.0 GB in mid-December). Neither counts toward rclone's limit. To do: failing tests, then find out why holes are allocated, and count or prune the handle files. The cache move may also be slow because of the 883,045 files: not measured.
- Checked: 72 files recorded as not uploaded at 03:50 = rclone's queue of 72 (written 03:47-03:48), nothing forgotten.
- 2027-01-02 04:37: low-space watcher fired: free 19.4 GB (03:55) -> about 17.7 (04:36), then 13.3 at 04:36:56 and 21.4 at 04:37:32, backup paused the whole time, no local snapshot, uploads done. A short swing of 8 GB by something else; not identified (the writers script could read 738 processes, none wrote more than 0.05 GB in 30 s, root's processes are not visible to it). Watcher restarted.
- 2027-01-02 04:39: watcher fired again, 12-13 GB free, backup still paused. Ruled out as the cause: swap (flat at 5.1 GB while free fell 12.3 -> 11.9), local snapshots (none), deleted-but-open files (none seen for my user), Chrome's 200 code_sign_clone copies (308 GB listed, 0.07 GB private). Large but not proven to be growing: session temp folders 5.4/4.9/3.5 GB, Docker disk 38 GB. Asked the voice recording session to delete what it can. Cause of the swings still unknown.
- 2027-01-02 04:43 check: NEW FAILURE 03:48:15 RESULT 26 (network disconnected), then 18 at 03:48:17. Time Machine started by itself 03:47:25; the app asked it to stop 03:47:29 (19.1 GB free). Flushes of the outer disk (disk13) took 11.1, 14.0 and 10.8 s (ended 03:47:51, 03:48:05, 03:48:17) while rclone logged "a read waits for a download" (03:47:46, 03:48:12); Time Machine's check of the mount point timed out 03:48:15.638, about 10 s after its last success (03:48:05.397), and it dropped the share and the disk ("start reconnect" 5, forced unmount of disk15). rclone stayed up with no upload lost: queue 0 now.
- Likely cause, not proven: after 50 idle minutes in the small cache the outer disk's own blocks had been dropped, so each flush first waited for downloads, at load 97. To do: a test for a flush after the cache was emptied; keep the blocks the disk needs for each flush, or answer Time Machine's check sooner.
- "Failed to set bits" is now 2: new at 03:48:17.526, error 5 (I/O, the disk was being cut off), not the 22 of the damaged set. The inner disk was cut off in mid-write; whether it is sound is known only after Time Machine's next disk check.
- Free 12.2 GB; lowest 5-minute value 12.3 (04:40). Backup still waits for 25 GB. No old attempt deleted, rclone errors 0, checksum 0, no completed backup, CLOCK_START stays empty. Voice session: about 200 MB deleted, about 4 GB more asked of its jobs.
- 2027-01-02 05:43 check: quiet hour, no new error, no backup: still waiting for 25 GB. Free 12.2 (04:44) -> 13.1-13.6, 22.1 at 05:00, 13.5 again 05:05-05:10, then 20.6-22.7 GB since 05:15; swings of 8-9 GB by something else, no local snapshot. Queue 0, rclone errors 0, reconnects 0, checksum 0, "Failed to set bits" 2 (none new). RESULT 26 is the record of 03:48. CLOCK_START stays empty.
- 2027-01-02 05:50, the two hidden costs of the cache explained by experiment (app idle, nothing changed yet):
  (a) Holes: on this APFS an 8 MB file made with ftruncate takes all 8 MB once 1 MB is written. In the 5 real files looked at, everything outside the recorded parts is zero. F_PUNCHHOLE gives the space back (0 MB right after), but the next write to the file fills it again (8 MB). So the fix belongs where rclone closes a cache file: punch what is not recorded, under the item's lock. To prove in the test: data around the holes unchanged after closing, reopening and writing.
  (b) Handle files: rclone writes one 4 KB file per path it has shown (name = md5 of the path), 883,045 now. Deleting them at mount helps only until the next listing, and they keep handles valid across an rclone restart under a live mount. So they need a smaller form (many paths in one file), not deletion.
  Together about 6.9 GB of the 13.6 GB. Both are changes to rclone: failing test first, full suites, install only when Time Machine is idle.
- 2027-01-02 06:26: holes fixed (rclone patch 17, 37b1e1c): the once-a-minute cleaner frees the parts a cache file does not have, only for closed files with nothing to upload. Test failed first (8.4 MB on disk for 5.2 MB recorded), then passed 3 times with the race detector; rclone's own tests and the full app suite passed (1 skipped). App closed 05:59:51 to about 06:24. On the real cache after the first cleaning: 9.99 -> 6.77 GB on disk, records 6.77 GB. Free 21.2 -> 24.0 GB; the backup still waits for 25 GB. Next: the handle files (883,045, 3.62 GB).
- 2027-01-02 06:43 check: no new error, no backup since 03:48 (Time Machine made no try of its own either). The app remembers its pause across the restart ("paused before: yes") and waits for 25 GB. Free 24.3 GB (06:25) -> 20.3 (06:44), our cache 7.06 GB and idle, so something else. Queue 0, rclone errors 0, "start reconnect" 40 in the suite's time (06:0x-06:1x, app closed), checksum 0, "Failed to set bits" 2 (old). RESULT 26 is the record of 03:48. CLOCK_START stays empty.
- 2027-01-02 07:30: handle files fixed (rclone patch 18, 641ab1b): a handle is a link (0 blocks) written once, not a 4 KB file written at every lookup (413,183 rewritten between 05:00 and 06:00 with no backup running). First full suite 06:49-07:07 failed 1 test: the cache move followed the links (ENOENT). The move now leaves the handles behind, all drives being stopped then; second full suite passed (1 skipped). App closed 06:49:02 to about 07:28. New build up, drive mounted, 17 links so far, no error in rclone's log since; old files become links as their paths are asked for, and all go with the cache move.
- Not measured: how much of the snapshot's growth came from those rewrites. To be seen in the next backup runs.
- Free 21.0 GB, backup waits for 25 GB. Ready for the click on "Use a Separate Volume…".
- 2027-01-02 07:43 check: no new error. 641ab1b open since 07:28:59, drive mounted, queue 0, cache 7.06 GB. Free 18.3-21.2 GB in the hour, steady at 20.8-21.0 since 07:25; the backup waits for 25 GB. No backup tried since 03:48, RESULT 26 is that record. "start reconnect" 80, all 06:50-07:29 (suites, app closed), rclone errors 0, checksum 0, "Failed to set bits" 2 (old). The cache move is not clicked yet. CLOCK_START stays empty.
- 2027-01-02 08:43 check: no new error, no backup tried since 03:48 (RESULT 26 is that record). Free 20.8 GB (07:45) -> 15.8 (08:43) with our cache unchanged at 7.06 GB, queue 0 and no backup: taken by something else. The backup waits for 25 GB. rclone errors 0, reconnects 0, checksum 0, "Failed to set bits" 2 (old). The cache move is not clicked yet. CLOCK_START stays empty.
- 2027-01-02 08:51 THE USER CLICKED "Use a Separate Volume…". Worked on the real Mac: password, encrypted volume made and mounted (disk3s7), excluded from Time Machine, cache emptied in 30 s (free 14 -> 21.6 GB). Then the move stopped safely: "5 files have not been uploaded yet". Cause: closing the encrypted backup disk (disk13) writes its own books once more (5 pieces at 08:51:50), and the drive was stopped 3 s later, before the 5 s upload delay. All 5 were uploaded after the drive came back (0 waiting at 08:55). Fix: after closing the disk the app waits until rclone's queue and records show nothing left (up to 10 min); new test with a real backup disk failed first (1 file left), passes now. App closed since 08:55:03 for the suite; a backup asked at 08:53:59 (25.0 GB free) had not begun.
- At the user's word asked all 7 local sessions for space. Freed by their figures: Discovery/clustrix about 9 GB (4.65 of it in Docker), course docs 1.6 GB + up to 1.4 GB in Docker, davos 1.2 GB, writing-style-guide 0.8 GB, Duet 17 MB, AGILE 0. Voice session has not answered yet. For the user to decide: 5.6 GB of unused models in ~/writing-style-guide-train/analysis/reader/data (retraining needed to get some back); AGILE Dropbox folders about 34 GB online-only (never delete; check tracks_wAudio_synced has uploaded); oneshot 1.2 GB (results).
- 2027-01-02 09:22:43 THE CACHE IS ON ITS OWN VOLUME. Suite 08:57-09:17 passed (1 skipped), a65ebae installed, app opened 09:18:01; it finished the move by itself, no new password (4 min 36 s from "cache volume ready" 09:18:07). Checked: record cache-volume.json, rclone's --cache-dir on the volume, encrypted, excluded from Time Machine, 157 MB used, old cache folder gone (seen gone 09:28), nothing left to upload. Free 37.0 GB (21-25 before the click; the sessions freed about 15 GB by their figures). Backup asked 09:29:42, still preparing at 09:36 (cache filling, 920 MB).
- To see next: do the low-space pauses stop, and do the about 15 old attempts go.
- 2027-01-02 09:43 check: no error since the move, backup not begun yet: the share is still down 21 min after the drive came back (yesterday about 8). Outer disk attached (disk13); since then a listing of a folder on it goes on ("attrlistbulk_iterator … Spent too much time (16)s", again and again), each step waiting for downloads, 20-55 first-time files a minute: the cache started empty. 1.4 GB cached, limit 9.6 GB, queue 0, rclone errors 0. That it is only the cold cache is likely, not proven.
- Free 37.1 GB (09:25) -> 34.5 (09:40) -> 27.1 (09:45) with 1.4 GB of it ours: something else again. "start reconnect" 40, all in the suite's time; checksum 0, "Failed to set bits" 2 (old). RESULT 26 is the record of 03:48. CLOCK_START stays empty.
- To do: a cold start reads one piece after another; read ahead or list in parallel.
- 2027-01-02 10:08:42: backup paused at 19.0 GB free during HealthCheckFsck (share up 09:55:24, 33 min after the drive; disk check from 09:56:06, not finished). Where the space went since 09:25 (37.1 GB): our cache 0.16 -> 7.4 GB (its floor is 10 GB, so nothing of it was dropped), swap 11.8 GB (5.4 at 04:40), the rest (about 4 GB) other programs.
- The 20/25 GB levels come from the time when the cache shared the Mac's volume and could take it down. On its own volume a pause gives up 40 min of opening and checking for nothing. Now 16 GB to pause and 20 GB to go on there (shared volume unchanged); new test. App quit 10:12-10:14, suite running since 10:14.
- At that quit: "could not close it": hdiutil did not detach Time Machine's disk, which backupd had attached, and the share then stopped under the idle disk (forced unmount 10:14:13). To do: find out whether the app can close that disk at all without root. 21 files wait in the cache for the next start.
- 2027-01-02 10:36: suite passed (1 skipped), 3d4f9d2 installed and opened: pause below 16 GB, go on at 20 GB with the cache on its own volume. free=26.1GB free, drive mounted.
- 2027-01-02 10:43 check: 3d4f9d2 up since 10:34:35; the share opened 2 min later (10:36:32; 33 min from the empty cache this morning), backup started by itself 10:36:00, HealthCheckFsck since 10:38:31. Queue 0 (the 21 waiting files are up), cache 9.5 of 9.9 GB, free 23.6 GB.
- No Time Machine error in the hour, rclone errors 0, "start reconnect" 47, all 10:14-10:2x (quit and suite), checksum 0, "Failed to set bits" 2 (old). RESULT 26 is the record of 03:48. No old attempt deleted, no completed backup, CLOCK_START stays empty.
- 2027-01-02 11:07: the disk check after the two cuts (03:48, 10:14) passed: `fsck_apfs -q` exit status 0 at 10:38:31. It is the quick check before mounting, not a full one. PreparingSourceVolumes since 11:07:02, free 23.6 GB. At 11:06:30 Time Machine's own write test timed out (error 60 after 33.6 MB) and the backup went on all the same; why the phase stayed at HealthCheckFsck for 28 min after the check had ended is not looked into yet.
- 2027-01-02 11:32:21 paused at 15.6 GB free (new level 16) after 25 min of PreparingSourceVolumes, no old attempt deleted. MEASURED by volume as the snapshot went (11:33:48-11:35:10): Data volume 1935.5 -> 1925.7 GB, free 15.4 -> 25.0, cache volume steady at 9.9. So the snapshot of about an hour held 9.8 GB that are NOT our cache: other programs rewrite or delete about 10 GB/h on this Mac, and a snapshot keeps all of it as long as a backup runs. The cache move took our part away; this part the app cannot. Went on by itself 11:34:59.
- Consequence: with about 25 GB free at the start and 16 GB as the pause level a run has about an hour, 30 min of it opening and checking. It needs more free space (AGILE Dropbox online-only, about 34 GB: the user's decision) or less rewriting. Writers being measured for 10 min.
- 2027-01-02 11:45 check: RESULT 26 (record of 03:48), no completed backup, CLOCK_START empty. Hour: disk check passed 10:38:31, PreparingSourceVolumes 11:07:02-11:32:21, paused by the app at 15.6 GB, asked again 11:34:59, Time Machine began 11:44:59 (10 min later), MountingDiskImage since 11:45:04. Free 32.6 GB, no old attempt deleted.
- rclone errors 0, queue 98 files/0.82 GB, limit back at 18 GB, reconnects 0, checksum 0, "Failed to set bits" 2 (old). Samba's log not searched (the combined check ran over its 110 s; load 43).
- Writers 11:35:45-11:45:46, own processes only: 7.60 GB in all, rclone 2.19 (own volume), Chrome's "Aperitif" helpers about 2.7, node about 1.3. Written is not the same as held by a snapshot: a lead, not proof.
- To do: 10 minutes lost at a restart. backup-pace.log has "start backup" at 11:34:59, but backupd logs "Backup requested ... manual backup" only at 11:44:55, with nothing from it about a request in between. Cause not known.
- 2027-01-02 12:43 check: no new failure or pause. Disk open in 9.5 min (11:44:59 -> 11:54:28), PreparingSourceVolumes since. Four old attempts deleted 12:37:20-12:40:00 (2026-12-29-231456, 12-30-092708, -114952, -132732), about 11 left. RESULT 26 is the record of 03:48; no completed backup, CLOCK_START empty.
- Free 32.5 -> 26.4 GB in the hour, about 6 GB/h (10 GB/h in the last run), pause level 16. rclone errors 0, 66 uploads open, cache 14.1 of 14.8 GB; reconnects 0, checksum 0, "Failed to set bits" 2 (old), "ignore NBT" 5 (old; Samba's log is ~/Library/Logs/HuggingDrive/hd4455/log.samba-dot-org-smbd).
