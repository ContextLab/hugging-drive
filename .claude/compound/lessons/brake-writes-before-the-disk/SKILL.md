---
name: brake-writes-before-the-disk
description: Use when slowing Time Machine or any writer to upload speed through a disk image on an rclone mount shared by Samba, or when smbd logs 'VFS call disk_free took unexpectedly long' and the backup ends with RESULT 26.
created: 2026-12-27
origin: project reads-wait, session e442ad24
---
Slow the writer in front of Samba (hold only SMB2 WRITE requests, let all others overtake), not inside
rclone with --vfs-write-backlog alone. A wait inside rclone holds a flush of the disk image, every smbd
call on that volume waits with it (disk_free 178 s), and macOS drops the share after about 45 s.
Slowing the whole TCP stream is not enough: other requests then queue behind 8 MB of writes (46 s).
Keep the lowest speed at 8 MB / 20 s = 400 kB/s or more, since the Mac asks nothing new until a write is answered.
Samba's aio_ratelimit module reads its limit only at connect, so it cannot follow a changing upload speed.
Test with a queue small enough to fill (256 MB at 1 MB/s); at 1 GB the old code passed by never filling it for long.
