# <img src="docs/icon.png" alt="" width="44" align="top"> Hugging Drive

A macOS app that turns a private [Hugging Face Storage Bucket](https://huggingface.co/docs/hub/storage-buckets) into a drive on your Mac. The drive appears in Finder and works like any other disk: save, open, copy and organize files on it with any app. Everyone who adds the same bucket sees the same files, so a drive can hold shared datasets as well as your own work. A drive can also be a Time Machine backup destination.

| Main window | Adding a drive | Time Machine setup |
|-|-|-|
| ![Main window](docs/screenshots/main.png) | ![Adding a drive](docs/screenshots/add-drive.png) | ![Time Machine setup](docs/screenshots/time-machine.png) |

The screenshots show the demo mode (`scripts/demo.sh`), which uses sample drives on a local test server.

## What it does

- Mounts a bucket, or one folder of a bucket, at `~/HuggingDrive/<name>`; it appears in Finder like any network drive.
- Keeps working through dropped connections: it reconnects by itself after the network drops or the Mac wakes. Problems are shown as a status line on the drive; the app does not raise alert dialogs.
- Mounts drives when you log in (optional, per drive).
- Refuses to add a bucket that is publicly readable.
- Stores the bucket's S3 keys in the macOS keychain.
- Optionally, backs up the Mac with Time Machine to an encrypted disk (AES-256) kept inside the bucket, and opens that disk read-only on the same Mac or another one to restore from it.

## Requirements

- macOS 14 or later
- A Hugging Face account with a private bucket
- [Homebrew](https://brew.sh) and the Xcode command-line tools (`xcode-select --install`)

The installer adds [Go](https://go.dev) (to build Hugging Drive's own copy of [rclone](https://rclone.org)) and [Samba](https://www.samba.org) with Homebrew if they are missing.

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/ContextLab/hugging-drive/main/install.sh | bash
```

The script fetches the source into `~/.hugging-drive`, builds `Hugging Drive.app` and copies it to `/Applications`. Running it again updates the app; drives, keys and the cache are left as they are. If the app is running, the script quits it (which unmounts its drives and interrupts a running backup) and reopens it afterwards.

**Updates.** The app compares its version with the newest one on GitHub when it opens and once a day; **Check for Updates…** (in the app menu and the menu bar item) asks at once. When a newer version exists, a card at the top of the window offers **Update**. The app then pulls the newest source into the folder it was built from (`~/.hugging-drive` for an install made with the command above) and builds the new version there, with a progress bar, while the drives and any backup carry on. When the build is done, the app puts the new version in `/Applications` and restarts into it by itself, which takes about a minute. A backup running at that moment is stopped cleanly as the app quits and starts again by itself once the drive is back. The build shows the same keychain question as the installer before signing. The build's output is kept in `~/Library/Logs/HuggingDrive/update.log`.

**Signing.** The first install on a Mac makes a signing certificate that exists only on that Mac (`scripts/signing.sh`) and signs the app with it; you may be asked for your Mac password once, to trust the certificate. macOS remembers an app's permissions by who signed it, so with this the app keeps Full Disk Access and its other permissions when it is updated. The certificate's key is in its own keychain (`hugging-drive-signing`), which is locked except while a build is being signed. Its generated password is in your login keychain, in an entry no program may read without asking you, so every update shows one keychain question before signing. Allow it then; deny it if it ever appears when you are not installing or updating Hugging Drive, because a program able to sign as Hugging Drive would inherit the app's permissions. The app is not notarized. If the certificate cannot be made, the app is signed ad hoc and macOS asks for its permissions again after each update.

**Passwords you will be asked for.** Your Mac password once during the first install (above), and an administrator password when you set up or remove a Time Machine backup in the app.

## Add a drive

1. On huggingface.co, create a private bucket.
2. In Hugging Drive, click **+** at the bottom of the sidebar and enter the bucket as `owner/bucket`, or `owner/bucket/folder` (for example `owner/bucket/macs/alice`) to make the drive one folder inside the bucket. The endpoint is worked out from the name (`https://<owner>.s3.hf.co`).
3. Get a pair of S3 keys for the bucket from [your Access Tokens page](https://huggingface.co/settings/tokens):
   - Create a token that may read and write the bucket, or use one you have. In the app, **Get Keys From Hugging Face…** has a **New Token** button that opens Hugging Face's form already set to a fine-grained token for that one bucket.
   - Open the token's menu and choose **Generate S3 credentials**.
   - Enter the two values Hugging Face shows, **AWS access key ID** (it starts with `HFAK`) and **AWS secret access key**. The secret is shown only once. The token itself (it starts with `hf_`) is not one of them.
4. Click **Add Drive**.

The app checks that the bucket is private and that the keys can list it, saves the keys in the keychain, and mounts the drive.

**A folder as a drive.** A drive for `owner/bucket/folder` shows only what is in that folder, and what you save on it goes into that folder of the bucket. The folder does not have to exist: the keys are checked by listing the bucket, the new drive starts empty, and the first file saved on it creates the folder. Privacy and keys are per bucket, so the bucket must be private and the keys must be for the whole bucket. The drive is named after the last part of the folder (`alice` for `owner/bucket/macs/alice`). The app does not add a drive over files another drive on the same Mac already shows: the same location, a folder inside a drive's folder, or a bucket that holds a drive's folder. Two such drives would each keep and upload their own copies of the same files.

**If the keys are refused.** The message says why. S3 keys carry the permissions of the token they were generated from, so:

- A fine-grained token must be allowed to read and write the bucket. For a bucket owned by an organization and placed in a resource group, a token with read and write on that resource group works.
- After changing a token's permissions, generate S3 credentials again and enter the new pair.
- Refreshing a token gives a new `hf_` token, not new S3 keys.

## Use the drive

Use the drive as you would any disk: drag files to it in Finder, save to it from any app, open files on it directly. Others who add the same bucket in Hugging Drive, with their own keys, see the same files; files they add show up on your Mac within about 5 minutes.

Files you write to a drive are saved on your Mac first and uploaded in the background, so nothing is lost if the network drops. Files that have not finished uploading stay on the Mac across unmounts, crashes and restarts, and are uploaded at the next mount. The drive's card shows how much is still to send. Files you open from the drive are downloaded as they are read.

Large copies go at the speed of your upload, as they would to a network disk: once half the cache limit is waiting to upload, writes to the drive wait for uploads to catch up. A copy of a folder bigger than the cache therefore works, and does not fill the Mac's disk. A single file bigger than half the cache limit is the exception: a file is uploaded whole, so it is kept on the Mac in full until its upload finishes.

Uploads adapt to the connection. Up to 8 files upload at once; when each gets little speed, fewer do. When something waits more than 3 seconds to read a file that has to be downloaded, only one upload goes on until it has arrived.

The space the drive may use on your Mac is its cache limit, chosen per drive (50 GB by default), so the Mac does not need room for a full copy of the bucket. Files already uploaded leave the cache only when space is needed, least recently read first, however long ago they were read; so the cache size stays near its limit after a while, and the files used most (such as the parts of a backup disk every backup reads) stay on the Mac; the amount still to send is the number that shows uploads progressing.

The cache limit is fitted to the Mac's free space when the drive mounts and again every minute while it runs (every 15 seconds while less than 40 GB is free): the drive uses the limit you chose, or less if that would leave under 45 GB free once the cache is full (counting what its cache already holds). Up to 25 GB of cache only 25 GB must stay free, because space the cache gives up during a backup may not come back (Time Machine's local snapshot keeps it) and a very small cache slows the backup down; it is never less than 10 GB, and while a backup runs it is not cut below 25 GB (if space runs out all the same, the backup pauses). The chosen limit stays saved with the drive, so the next mount uses more again once space is freed. The card then says, for example, "Cache limited to 18 GB of 50 GB: this Mac has only 31 GB free." When the limit drops while the drive runs, files already uploaded leave the cache at once, least recently read first, down to the new limit; files still waiting to upload stay. The limit is the space taken on the Mac: a backup disk piece rclone has only partly read takes its full 8 MiB on the Mac but counts only for the part read, so the app converts the limit to rclone's count before setting it. The limit in use is also what writes wait at (half of it) and what a backup is paused by.

## Remove a drive

Select the drive and click **−** at the bottom of the sidebar. To remove several, click **Edit**, tick the drives, and click **Remove…**. Either way the app asks first. Removing a drive unmounts it and deletes its keys and recovery key from this Mac's keychain; the bucket and everything in it stay on Hugging Face.

## Settings

- **Mount when I log in** (per drive) installs a launch agent at `~/Library/LaunchAgents/com.contextlab.hugging-drive.plist` that opens the app in the background at login.
- **Show Hugging Drive in the menu bar** (on by default) and **Show Hugging Drive in the Dock** (off by default) are in the app's Settings, reached from the menu bar item or with ⌘,. At least one of the two stays on.

Closing the window leaves drives mounted. Quitting the app unmounts them. **About Hugging Drive** (in the menu bar item, and in the app menu when the app is in the Dock) shows the version and links to the source code and the Contextual Dynamics Lab.

## Where things are kept

| What | Where |
|-|-|
| Drive list (no secrets) | `~/Library/Application Support/HuggingDrive/drives.json` |
| S3 keys, recovery keys, share password | macOS keychain, service `com.contextlab.hugging-drive` |
| Drive icon | `.VolumeIcon.icns`, `._.` and `._.VolumeIcon.icns` at the top of each drive (in the bucket) |
| Backup disk | `TimeMachine.sparsebundle` at the top of the drive (in the bucket; for a folder drive, inside its folder) |
| Upload cache | `~/Library/Caches/HuggingDrive/`, or the volume "Hugging Drive Cache" after **Use a Separate Volume…** |
| Logs (including `backup-pace.log`, the app's pause decisions near low space, and the backup share's own log in `hdPORT/`, which names any file operation slower than 5 s) | `~/Library/Logs/HuggingDrive/` |
| Mount points | `~/HuggingDrive/` |

## How it works

Each drive is an `rclone nfsmount` process pointed at Hugging Face's [S3-compatible endpoint](https://huggingface.co/docs/hub/storage-buckets-s3), supervised by the app. The rclone is Hugging Drive's own build of rclone 1.76.0 (`scripts/build-rclone.sh`, kept inside the app), with fifteen changes (`patches/rclone/`, and `patches/go-nfs/` for the NFS library in it). One adds an option, `--vfs-write-backlog`, that makes writes wait while more than a set amount is waiting to upload; stock rclone takes writes as fast as the Mac's disk allows, so a large copy filled the cache faster than it could be uploaded. The other fixes files that were still waiting to upload when rclone stopped: stock rclone uploads them after it starts again, then throws its copy away the next time the file is opened and reads the file as empty, which damaged a Time Machine backup twice. The third fixes what that left behind: an empty cached copy that hid the file in the bucket, so it read as zeros even after a restart. The fourth adds a control command, `vfs/cache-max-size`, that changes the cache limit while rclone runs and empties uploaded files down to it; the app uses it to refit the cache each minute. The fifth adds `vfs/write-backlog`, which changes the first option's amount while rclone runs; the app keeps it at half the cache limit, so it rises again after a start with the disk nearly full. The sixth moves a download out of the way of writes: when part of a file that is not in the cache is changed, stock rclone downloads the rest of the file before the write's close returns, and Time Machine's disk, which changes a few blocks in many 8 MB pieces, waited so long for its flushes that macOS gave up on the disk; now the uploader fetches the rest before it uploads, and refuses to upload a file with parts missing. The seventh fixes two races that lost writes to a file written by several writers at once: a write could be overwritten by old data that the uploader was fetching for the same part, and an open that arrived while a written file was closing removed the cached copy with its unsent writes. The eighth fixes writes lost when rclone is killed: the list of which parts of a cached file hold data was saved only when the last handle on the file closed, so a write made while the uploader held the file was gone from the list after a kill, and its part was replaced with the bucket's old bytes (after `kill -9` during a backup, Time Machine's disk had a zeroed block); the list is now saved at every close of a written file, and written so that a kill in the middle of a save leaves the old list whole. The ninth fixes files that were waiting to upload when rclone stopped and were not opened again until after their upload: rclone listed them at its next start without the object they were then uploaded to, so once the cached copy was dropped they read as empty although the bucket held them, and a write to one replaced the object in the bucket with the written parts only (on 2026-12-20, after the app was replaced during a backup, 22 pieces of Time Machine's disk were replaced this way and the backup volume was damaged beyond repair); the upload now hands its object to the listed file. The tenth fixes the listing of very large folders over NFS, which is read in pages: rclone listed and sorted the whole folder again for every page, so a search of the whole Mac (`find /`) that reached the 379,000 pieces of Time Machine's disk kept rclone at more than one full processor core for over an hour (2026-12-21); a listing is now kept between its pages for as long as the folder does not change, and asking for a name the folder does not have (macOS does so for every file) no longer goes through all its names. rclone retries requests that Hugging Face answers with 429 (too many requests) or 503 (slow down), waiting longer each time. The keys are passed to rclone in its environment, not on its command line or in a config file. The app restarts rclone if it exits, waits while the network is down, and replaces a mount left behind by a force-quit. The eleventh makes uploads adapt to the connection and make way for a read that waits for a download. The twelfth drops what is not yet sent when a connection is closed: macOS went on sending the rest of cancelled uploads, which kept the connection from the read they were cancelled for. With both, on a connection of 200 KB/s with 8 uploads running, a 2 MB read took 36 s instead of 123 s (`scripts/slow-connection-test.py`). The fourteenth makes a flush real: stock rclone tells macOS that every write is on the disk while it may still be only in memory, so a power cut could lose data that Time Machine had been told was safe. Rclone now puts the data on the Mac's disk when macOS asks for that, and notes which parts of a file it holds only after the parts themselves (`scripts/kill-integrity-test.sh`, mode `power`). The backup share does the same for Time Machine's flushes, which Samba alone does not finish. The fifteenth sets how long a read waits for the network (`--vfs-offline-wait`), and counts broken connections as a missing network, as a Mac that sleeps gets them.

Keychain items are written and read through macOS's `/usr/bin/security` tool. Other programs run by the same user can also read them with that tool.

The drive icon is made at run time from the Mac's own network-drive icon, turned gray, with the Hugging Face logo drawn on it. This project is not affiliated with Hugging Face.

## Time Machine backups

A drive can be a Time Machine destination. The backup is an encrypted disk image kept in the bucket; only the 8 MB pieces of it that changed are uploaded. The recovery key for that disk is kept in the macOS keychain too.

### Set up

1. Select a mounted drive and click **Set Up…** in the Time Machine card.
2. Choose the largest size the backup disk may grow to (4 TB by default).
3. Save the recovery key somewhere other than this Mac. It is the disk's password. It is also kept in this Mac's keychain, which is no help if the Mac is lost.
4. Click **Create Backup Disk**.
5. Give Hugging Drive Full Disk Access when the app asks (System Settings > Privacy & Security > Full Disk Access), and reopen the app if macOS asks.
6. Click **Add to Time Machine** and enter an administrator password.

Time Machine then backs up to the drive like any other destination. While a backup runs, the Time Machine card shows Time Machine's own progress: its phase and percentage, the bytes and files copied in this session, the size of the whole backup, and the time it estimates is left. A backup that picks up an interrupted one carries over what that one already copied without counting it in the session's figures, so the percentage is the number to go by. The first backup uploads everything and moves at the speed of your connection: writes to the drive wait for uploads, so the cache stays within its limit. Between backups the card says when the last backup to the drive finished. If the Mac also backs up to other disks, Time Machine goes through them in turn and reports on each; a disk that is not connected shows as failed there, which says nothing about the drive's backups.

### Several Macs in one bucket

Each Mac keeps its backup disk at the top of its drive. With a folder drive (see Add a drive), several Macs can back up to one bucket: give each Mac a drive for its own folder, such as `owner/bucket/alice-mbp` on one and `owner/bucket/bob-imac` on another. Each disk then lives in its own folder, and each Mac is offered its own setup rather than another Mac's disk. Never point two Macs at the same folder: they would both write to one backup disk. Adding the whole bucket on a Mac shows every Mac's folder, but no backup disk at its top, so it offers to set one up there rather than a restore; to restore one Mac's backup, add a drive for that Mac's folder.

### Restore

Select the drive and click **Restore From This Drive…**. On a Mac that did not make the backup, add the drive first, then enter the recovery key. The backup disk opens read-only. **Open the Backups** then opens the Time Machine backups on it, read-only, for Finder and Migration Assistant.

### Backups that keep going by themselves

Nobody has to restart a backup to the drive by hand:

- **Paused for uploads.** Writes to the drive wait for uploads (see Use the drive), so Time Machine backs up at the speed of the upload and is normally not paused. As a safety net, the app pauses a backup to the drive once files waiting to upload reach three quarters of the cache limit, and starts it again when they are down to half; it also pauses the backup when the Mac has had less than 20 GB free for 90 seconds while files are waiting to upload (at once below 5 GB; until then the share takes data at its slowest), and starts it again only once 25 GB is free (and the files waiting to upload allow it). macOS starts removing purgeable data by itself at about 15 GB free, and that includes the local snapshot a running backup works from, which fails the backup (seen 2026-12-13: a backup failed after 39 minutes with about 12 GB free). The pause is saved with the drive, so it ends by itself even if the app or the Mac restarts in between. While paused, the Time Machine card shows how much is still to send, how fast it is going and about when the backup goes on.
- **A backup that did not finish.** When Time Machine's last attempt to the drive ended without finishing (the share was not reachable yet, the backup disk took too long to open, the network dropped), and the app did not stop it on purpose, the app starts it again after 1, 2, 5, 15 and 30 minutes, then every hour. The Time Machine card shows when. The app reads how the attempt ended from Time Machine's settings file, `/Library/Preferences/com.apple.TimeMachine.plist`. With Time Machine's automatic backups turned off, it retries only a backup that it or **Back Up Now** started. A backup stopped from the Time Machine menu also counts as unfinished, so the app starts it again. If at least 1 GB is waiting to upload and less than 2 MB a second leaves the Mac, it waits for a faster connection first, for at most an hour.
- **Before each start**, the app waits until the drive's backup share takes connections, then reads through the backup image, so a cache that has just been emptied does not make Time Machine give up opening it.
- **Cache on its own volume.** **Use a Separate Volume…** makes an encrypted APFS volume, "Hugging Drive Cache", on the same disk and asks for an administrator password once. Backups then pause, and the cache moves as soon as everything is uploaded; the drives are away for a few minutes and the backup goes on afterwards. On a nearly full disk the uploaded files leave the cache first, so the move needs about 10 GB free. A move cut short by a restart goes on by itself. Local snapshots do not cover that volume, so files the cache gives up free their space at once, also during a backup, and the cache makes room when other programs fill the disk. 10 GB per drive is kept for it if the disk has the room.
- **Low disk space.** Time Machine's local snapshots keep every piece of the cache that was uploaded and deleted after they were taken, so the space does not come back, and giving up cache during a backup frees none of it. When less than 100 GB is free, local snapshots exist and no Time Machine backup is running (to any disk), the app asks macOS to thin them (`tmutil thinlocalsnapshots`), at most once every 10 minutes, so that each backup begins with the room back. This removes the oldest local snapshots, which macOS would itself remove when space runs out; on a Mac with less than 100 GB free that means they are usually gone soon after each backup, and recent files can then be restored only from the bucket. A Mac with more free space keeps them. It never runs during a backup, because the oldest snapshot can be the one that backup works from, and for the same reason the app does not start a backup itself while the thinning runs (a start asked for in that time waits until it ends), nor thin while one of its own starts is on its way. Before the app itself asks for a backup with less than 100 GB free, it first waits up to a minute for the last one to end and looks at the snapshots; each thinning and each backup the app starts is written to `backup-pace.log` with its reason; it also runs while a backup is paused for space, which is what brings the space back to 25 GB. Backups in the bucket are not touched.

### How backups work

Time Machine accepts a real disk or a network share, so the backup goes through three layers:

1. An encrypted disk image stored in the bucket, attached as a local volume that is not shown in Finder.
2. A Samba server run by the app as the logged-in user, sharing a folder on that volume. It listens on 127.0.0.1 only, on a port chosen at setup, with a generated password kept in the keychain.
3. Time Machine, pointed at that share. It creates and manages its own backup image there.

## Known limits

Drives:

- A single file bigger than half the cache limit needs that much free space on the Mac until it has uploaded (see Use the drive).
- After the app restarts with files still waiting to upload, the drive takes a few minutes to appear while those files are checked (about 12 a second; a full 20 GB cache held around 5,000). The window shows the progress and the estimated time remaining; uploading goes on meanwhile.
- The cache limit means the same to rclone as on the card: 50 GB is 50,000,000,000 bytes. rclone reads such a byte count very slightly inexactly (it reported 9,999,757,606 bytes for 10,000,000,000), less than 0.01% off.
- The cache limit follows the free space within a minute, never under 10 GB. If other apps leave less than 25 GB free even with the cache at 10 GB, a backup stays paused below 20 GB free until space is freed. With the cache on its own volume, where it gives space back at once, a backup pauses only below 16 GB free and goes on at 20 GB.
- macOS holds an app's first access to a mounted drive until its "access files on a network volume" question is answered. Until then, unmounting or quitting can stall.
- The automatic key pick-up in **Get Keys From Hugging Face…** has been tested against a stand-in page only; entering the two keys by hand is the tested path.
- Whether a token limited to a single bucket can reach a bucket that sits in a resource group has not been tested.
- Folder drives have been tested against rclone's own S3 server (`rclone serve s3`) and, with `scripts/hf-folder-check.sh`, against a Hugging Face bucket: a folder that did not exist yet listed as empty, mounted, took files that read back the same and landed only inside it. A Time Machine backup into a folder drive has not been run yet.
- Keys are per bucket, not per folder. Anyone whose keys can write the bucket can also delete or overwrite the files in every folder of it, including other Macs' backup disks. Those disks are encrypted, so they cannot read them.

Time Machine backups:

- Each time a backup goes on after a pause, Time Machine spends 10 to 30 minutes opening the backup disk and finding what changed before it copies again; the card calls this "Opening the backup disk". Only after a failed check does Time Machine check the whole backup disk, which can take hours, and the card then says so.
- A drive that holds a Time Machine backup never lists its bucket again while it is mounted: rclone keeps the list it read at the start, plus what this Mac wrote, which saves listing tens of thousands of pieces every 5 minutes. Files added to that bucket from elsewhere show up after the drive is mounted again.
- When Time Machine checks a backup and finds it damaged, it will not add to it again. The app then stops starting backups to the drive and says so on the Time Machine card.
- On a slow connection the backup goes at the speed of the upload. The app passes Time Machine's connection on to Samba itself, and slows the writes in it as the upload queue fills (from half of rclone's write limit); other requests overtake the held writes, so the share keeps answering. With the wait inside rclone alone, a flush of the backup disk stood still for minutes and macOS dropped the share.
- If the network goes away, or the Mac sleeps, reads from a drive wait for it (tried again every 5 s) instead of failing at once: up to 5 minutes, and on a drive that holds a backup up to a week. macOS gives up on a file share that has not answered for 2 minutes, so the backup share tells it every 15 s that the request takes longer (`scripts/slow-read-test.py`).
- Quitting, unmounting or updating the app stops a running Time Machine backup first and waits for Time Machine to close it. After an update the app starts that backup again by itself once the backup disk is served again. If Samba is replaced on disk while the share runs (a Homebrew upgrade), the app starts the share again from the new Samba before its next backup. The share lets the Mac have at most 8 MB of writes unanswered (128 SMB credits, 1 MB per write) and gives the connection a 7 MB receive buffer to hold them, because with Samba's defaults a file call that takes over 5 s on the bucket could break the connection and fail the backup. If the app crashes or is force-quit, its helpers keep serving the backup, and the next launch takes them down in the same order. If rclone itself stops during a backup, the app starts it again, uploads what was already saved, and opens and serves the backup disk again; the backup that was running fails and the next one starts from there. If the Mac loses power or the helpers themselves are killed in the middle of a backup, that backup can be damaged beyond repair and has to be started again.
- If the app crashes or is force-quit, it opens again by itself within a few seconds, without its window, and goes on with the drives and their backups. Quitting it leaves it closed. After three such restarts within ten minutes it stays closed.
- A restore of a real Time Machine backup, with Migration Assistant or otherwise, has not been run yet.
- The share's password is on `tmutil`'s command line for a moment while the destination is added, where other accounts on this Mac could see it in the process list.
- Each piece of the backup disk has a 4 KB companion file beside it in the bucket, so the bucket holds about twice as many objects as pieces.

## Develop

```bash
./install.sh              # build this checkout and install it
scripts/build-app.sh      # build only; the app is left in dist/
swift test                # 116 integration tests (one needs a person and is skipped by default)
scripts/build-rclone.sh   # build the patched rclone (also run by build-app.sh)
scripts/demo.sh           # run the app with sample drives on a local test server
scripts/slow-connection-test.py "$(scripts/build-rclone.sh)"   # a read must get its data in time while uploads fill a very slow connection
scripts/full-disk-test.py "$(scripts/build-rclone.sh)"         # files waiting to upload must all go up, and the drive answer, after the cache's disk was full (uses a small disk image)
scripts/stop-backup-and-quit.sh        # before a suspend or tests: stop the backup cleanly, then quit the app
sudo scripts/verify-backup-volume.sh   # read-only check (fsck_apfs -n) of the Time Machine backup volume; only while no backup runs. Best with the app opened by `open -a "Hugging Drive" --args --check-backup`: it then opens the backup disk read-only and offers Time Machine no share; quit and open it as usual afterwards
scripts/pending-upload-restart-test.sh "$(scripts/build-rclone.sh)" /tmp/pending-test   # files left unsent by an rclone restart must read whole after upload (also QUIET=1, QUIET=list)
```

The tests use no mocks: they start a local S3 server (`rclone serve s3`), make real mounts, use the real keychain (under a separate test service name) and create real encrypted disk images. The Time Machine test (`HD_TIME_MACHINE_TEST=1 swift test --filter testTimeMachineBacksUpIntoTheBucket`) runs a real backup; it asks for an administrator password and needs Full Disk Access for the terminal.
