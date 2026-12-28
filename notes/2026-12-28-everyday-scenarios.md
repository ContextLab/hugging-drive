# Everyday situations Hugging Drive must survive by itself

User, 2026-12-28: "backups must also be robust to spontaneous shutdowns, without the user doing anything actively to 'warn' the app"; "this app needs to endure and stay reliable across any scenario lab users are likely to encounter in everyday use"; "Suspends, shutdowns, network flakiness, high load, upgrades mid backup or at other awkward points, low disk space, and so on."

Rule: no weakness is answered with an instruction to the user. Each line needs a real test that cuts things off without warning, on the installed build. "Done" means: the backup set is undamaged, nothing acknowledged is lost, and the next backup goes on by itself.

|Situation|What is known (2026-12-28)|Missing|
|-|-|-|
|Power cut, forced restart, macOS crash|GAP: the NFS server in rclone answers every write as on disk, its COMMIT does nothing, and the cache's list of unsent parts is not forced to disk|patch 14, `kill-integrity-test.sh ... power`; does Samba's flush reach the disk (fsync, not F_FULLFSYNC)?|
|Shutdown or restart from the menu, backup running|Quit closes in order; since 20598f6 the brake is lifted and a disk left open is closed. First real quit (no backup yet copying): 47 s|does macOS wait for it, and does it end rclone or smbd first? Must be harmless even if it does|
|Sleep and wake|passed 12-17 (4 min) and 12-25 to 12-27 (two days), older builds|on the current build; 403 errors after sleep|
|App crash or force-quit|opens again by itself (12-25); kill tests of rclone in the suite of scripts|repeat on the real set needs the user's yes|
|Network drops, no network|reads wait up to 5 min (patch 13); uploads retry|how long the Mac stands a held read; longer than 5 min|
|Switching networks, VPN on or off|dead connections given up after 15 s|a real switch; login-page networks (wrong answers, certificate errors)|
|Slow connection|brake; 10 h at about 2 MB/s without a failure on 12-28, one share drop fixed in 93b7089|under 400 kB/s for hours|
|High load|adapting uploads (patch 11)|a real load on the current build|
|App upgrade during a backup|app: stops the backup, starts it again|cut at each point of the update, with a backup copying|
|Samba upgraded by Homebrew during a backup|share counted as down and started again (test)|with a real backup running|
|macOS update, which restarts by itself|as a shutdown|as a shutdown|
|Low disk space|pause at 20 GB, thinning only with no backup running; snapshots held about 97 GB on 12-28|thin during a long backup, or Option A (cache on its own volume)|
|Several backup disks connected|not tried|needs the "array" disk|

## Power cut: failing test and the design of the fix (2026-12-28 07:26)
- `scripts/kill-integrity-test.sh RCLONE WORKDIR 3 power` (cache on its own disk image; frozen copy = what had reached the disk). Build 20598f6, first cut 07:22:21, 38 unsent files: fsck clean, but 4 of 34 files acknowledged with F_FULLFSYNC read back wrong.
- Two faults, both to fix: (a) go-nfs answers WRITE as FILE_SYNC and COMMIT is a no-op, so nothing is forced to disk; (b) the cache's list of present parts (patch 08 saves it at every close, by rename) can reach the disk BEFORE the data it describes, so after a cut a part is taken for present that is not, downloaded parts included.
- Fix: WRITE answers "unstable" when asked so; COMMIT makes the item durable: data, then the list, then F_FULLFSYNC. Every save of the list is preceded by a barrier (F_BARRIERFSYNC) on the data. go-nfs is a module, so the build script must replace it with a patched copy.
- Also open: Samba answers the Mac's FLUSH after fsync, which on macOS does not empty the drive's own cache. The relay could do F_FULLFSYNC on the backup disk before it passes that answer on.
- State: app QUIT ON PURPOSE since 07:20:55, no backup running, build 20598f6 installed. Safe to suspend. To go on without the fix: `open -g -a "Hugging Drive" --args --background`; the backup starts by itself.
