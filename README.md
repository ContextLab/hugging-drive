# Hugging Drive

A macOS app that mounts a private [Hugging Face Storage Bucket](https://huggingface.co/docs/hub/storage-buckets) as a drive in Finder, with a way to make it a Time Machine backup destination (see [Time Machine](#time-machine) for what works so far).

| Main window | Adding a drive | Time Machine setup |
|-|-|-|
| ![Main window](docs/screenshots/main.png) | ![Adding a drive](docs/screenshots/add-drive.png) | ![Time Machine setup](docs/screenshots/time-machine.png) |

The screenshots show the demo mode (`scripts/demo.sh`), which uses sample drives on a local test server.

## What it does

- Mounts a bucket at `~/HuggingDrive/<name>`; it appears in Finder like any network drive.
- Refuses to add a bucket that is publicly readable.
- Stores the bucket's S3 keys, and the backup disk's recovery key, in the macOS keychain.
- Gives each mounted drive the gray drive icon in Finder and on the desktop.
- Mounts drives when you log in (optional, per drive).
- Reconnects by itself after the network drops or the Mac wakes. Problems are shown as a status line on the drive; the app does not raise alert dialogs.
- Creates an encrypted disk (AES-256 sparse bundle) inside the bucket and serves a folder on it to Time Machine as a private network share on this Mac. Only the 8 MB pieces of the disk that changed are uploaded.
- Opens that disk read-only on the same Mac or another one, using the recovery key, and opens the Time Machine backups on it.
- Pauses a running backup when local disk space runs low while uploads are behind.

Files written to a drive are saved to a local cache first and uploaded in the background. The cache has a size limit you choose per drive, so the Mac does not need room for a full copy of the bucket. Files that have not finished uploading stay in the cache across unmounts, crashes and restarts, and are uploaded at the next mount.

## Requirements

- macOS 14 or later
- [rclone](https://rclone.org) (tested with 1.76): `brew install rclone`
- [Samba](https://www.samba.org) (tested with 4.25.2), for Time Machine only: `brew install samba`
- Xcode command-line tools: `xcode-select --install`
- A Hugging Face account with a private bucket

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/ContextLab/hugging-drive/main/install.sh | bash
```

The script installs rclone and Samba with Homebrew if they are missing, fetches the source into `~/.hugging-drive`, builds `Hugging Drive.app` and copies it to `/Applications`. Running it again updates the app; drives, keys and the cache are left as they are. If the app is running, the script quits it (which unmounts its drives) and reopens it afterwards.

From a checkout, `./install.sh` does the same using that checkout, and `scripts/build-app.sh` alone leaves the app in `dist/`. 

**Signing.** The first install on a Mac makes a signing certificate that exists only on that Mac (`scripts/signing.sh`) and signs the app with it; you may be asked for your Mac password once, to trust the certificate. macOS remembers an app's permissions by who signed it, so with this the app keeps Full Disk Access and its other permissions when it is updated. The certificate's key is in its own keychain (`hugging-drive-signing`), which is locked except while a build is being signed. Its generated password is in your login keychain, in an entry no program may read without asking you, so every update shows one keychain question before signing. Allow it then; deny it if it ever appears when you are not installing or updating Hugging Drive, because a program able to sign as Hugging Drive would inherit the app's permissions. The app is not notarized. If the certificate cannot be made, the app is signed ad hoc and macOS asks for its permissions again after each update.

**Passwords you will be asked for.** Your Mac password once during the first install (above), and an administrator password when you set up or remove a Time Machine backup in the app.

## Add a drive

1. On huggingface.co, create a private bucket.
2. In Hugging Drive, click **+** and enter the bucket as `username/bucket`.
3. Click **Get Keys From Hugging Face…**. A window opens on Hugging Face's Access Tokens page. Sign in there, then:
   - if you have no token yet, click **Create new token** and give it Write access;
   - open the token's menu and choose **Generate S3 credentials**.

   The app watches that page for the new key pair and fills in both fields. The secret key is shown by Hugging Face only once.
4. Click **Add Drive**.

You can also paste an access key ID and secret access key you already have. Hugging Face documents no API for creating S3 credentials, which is why this step goes through their web page.

The app checks that the bucket is private and that the keys can list it, saves the keys in the keychain, and mounts the drive.

## Time Machine

### How it is put together

Time Machine on macOS 27 accepts a real disk or a network share. It refused every disk image tried as a destination ("Operation not supported (error 45)"), and a share whose folder is the mounted bucket fails Time Machine's own write test, because on an rclone mount a file that is renamed or deleted while open can no longer be written or flushed ("Stale NFS file handle"). The app therefore stacks three things:

1. An encrypted disk image stored in the bucket (`TimeMachine.sparsebundle`), attached as a local volume that is not shown in Finder. Its pieces are only ever rewritten in place, which the mount handles.
2. A Samba server run by the app as the logged-in user, sharing a folder on that volume. It listens on 127.0.0.1 only, on a port chosen at setup (4455 or the next free one), with a generated password kept in the keychain. The server checks that it is the program listening on that port and refuses to start if another program already answers there.
3. Time Machine, pointed at `smb://hd<port>@127.0.0.1:<port>/hd<port>`. It creates and manages its own backup disk image on the share, in whatever format this macOS uses.

Adding the destination takes one administrator password. Besides `tmutil setdestination -a`, the app replaces the login Time Machine saves in the system keychain, because that entry leaves out the port and the backup then fails with an authentication error. (macOS also refuses to connect to its own address on the standard port, which is why a port is always used.)

### What works

- By hand, with these same pieces, Time Machine backed up 9.8 GB (more than 52,000 files) in four minutes into a test bucket on a local S3 server, creating its own backup image on the share.
- The app's code for the disk image, the share, and reading the backups back is covered by the tests, including the open-file rename and delete that the bucket mount alone cannot do.

### What does not work yet

- Started from the app's own code, Time Machine backs up into the bucket: `HD_TIME_MACHINE_TEST=1 swift test --filter testTimeMachineBacksUpIntoTheBucket` passed on 2026-12-08 on macOS 27.2 (it asks for an administrator password twice, needs Full Disk Access for the terminal, and waits until more than 200 MB has been copied). Earlier runs were refused with a wrong-password error because macOS keeps a sign-in in memory under "account at 127.0.0.1", without the port, and reuses it without reading the keychain; each share now signs in under its own account name (`hd<port>`, which the server maps to the logged-in user). The test uses a local test server, not Hugging Face, and stops the backup before it completes.
- The share's password is on `tmutil`'s command line for a moment while the destination is added, where other accounts on this Mac could see it in the process list.
- macOS holds an app's first access to a mounted drive until its "access files on a network volume" question is answered. Until then, unmounting or quitting can take up to 75 seconds.
- No restore of a real Time Machine backup has been run, with Migration Assistant or otherwise.
- Nothing here has run against Hugging Face's own S3 gateway.

### Steps in the app

1. Select a mounted drive and click **Set Up…** in the Time Machine card.
2. Choose the largest size the backup disk may grow to (4 TB by default).
3. Save the recovery key somewhere other than this Mac. It is the disk's password. It is also kept in this Mac's keychain, which is no help if the Mac is lost.
4. Click **Create Backup Disk**.
5. Give Hugging Drive Full Disk Access when the app asks (System Settings > Privacy & Security > Full Disk Access), reopen the app if macOS asks, then click **Add to Time Machine** and enter your macOS password. macOS allows `tmutil setdestination` only from an app with Full Disk Access; because the app is signed ad hoc, macOS may ask for it again after an update.

## Restore

Select the drive and click **Restore From This Drive…**. On a Mac that did not make the backup, add the drive first, then enter the recovery key. The backup disk opens read-only. **Open the Backups** then opens the Time Machine backup images on it, read-only, for Finder and Migration Assistant.

## Settings

- **Mount when I log in** (per drive) installs a launch agent at `~/Library/LaunchAgents/com.contextlab.hugging-drive.plist` that opens the app in the background at login.
- **Show Hugging Drive in the menu bar** (on by default) and **Show Hugging Drive in the Dock** (off by default) are in the app's Settings, reached from the menu bar item or with ⌘,. At least one of the two stays on.

Closing the window leaves drives mounted. Quitting the app unmounts them.

## Where things are kept

| What | Where |
|-|-|
| Drive list (no secrets) | `~/Library/Application Support/HuggingDrive/drives.json` |
| S3 keys, recovery keys | macOS keychain, service `com.contextlab.hugging-drive` |
| Drive icon | `.VolumeIcon.icns`, `._.` and `._.VolumeIcon.icns` at the top of each drive (in the bucket) |
| Upload cache | `~/Library/Caches/HuggingDrive/` |
| Logs | `~/Library/Logs/HuggingDrive/` |
| Mount points | `~/HuggingDrive/` |

## How it works

Each drive is an `rclone nfsmount` process pointed at Hugging Face's S3-compatible endpoint (`https://<namespace>.s3.hf.co`), supervised by the app. The keys are passed to rclone in its environment, not on its command line or in a config file. The app restarts rclone if it exits, waits while the network is down, and replaces a mount left behind by a force-quit.

Keychain items are written and read through macOS's `/usr/bin/security` tool. The app is signed ad hoc, so each build is a different program as far as the keychain is concerned; items made by the app itself would bring up a permission prompt at launch after every update. Items made through `security` stay readable without prompts. Other programs run by the same user can also read them with `security`.

The icon is made at run time from the Mac's own network-drive icon, turned gray, with the Hugging Face logo drawn on it. On macOS 26 and later the system places any app icon that is not its rounded-square shape on a gray plate, so the app's icon in the Dock and in Applications has one; the icon on mounted drives does not. This project is not affiliated with Hugging Face.

## Develop

```bash
swift test            # 21 integration tests (one needs a person and is skipped by default)
scripts/demo.sh       # run the app with sample drives on a local test server
```

The tests use no mocks: they start a local S3 server (`rclone serve s3`), make real mounts, use the real keychain (under a separate test service name) and create real encrypted disk images. They cover mounting and writing, wrong keys, killing rclone mid-upload and checking the upload completes after the restart, replacing a mount left by a force-quit, and reading an encrypted disk back from the bucket with the local cache emptied. A second set runs the actions behind the app's buttons: adding a drive, preparing the backup disk, then restoring it from a second, empty installation with only the keys and the recovery key.

## Not yet tested

- The engine has been tested against a local S3 server, not yet against Hugging Face's gateway.
- Time Machine: see [what does not work yet](#what-does-not-work-yet).
- The key pick-up in **Get Keys From Hugging Face…** is tested against a stand-in page, not against Hugging Face's signed-in page.
- Upload speed and storage cost for a full-size backup have not been measured.
