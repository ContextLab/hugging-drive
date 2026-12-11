
## Correction (2026-12-11)

The 2026-12-10 08:05 cause given in notes/2026-12-10-resume.md (the 5-minute re-listing) was wrong.
The pieces were ones left waiting to upload at the 08:01 restart: rclone's reload uploads them
and then throws them away at the next open. See notes/2026-12-11-resume-cycles.md and
patches/rclone/02-vfs-reload-object.patch.
