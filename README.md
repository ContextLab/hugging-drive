# Hugging Drive

A macOS app that mounts a private [Hugging Face Storage Bucket](https://huggingface.co/docs/hub/storage-buckets) as a drive in Finder, and can set that drive up as a Time Machine backup destination.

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
- Creates an encrypted disk (AES-256 sparse bundle, APFS) inside the bucket and adds it to Time Machine. A backup uploads only the 8 MB pieces of the disk that changed.
- Opens an existing backup disk read-only for restoring, on the same Mac or another one, using the recovery key.
- Pauses a running backup when local disk space runs low while uploads are behind.

Files written to a drive are saved to a local cache first and uploaded in the background. The cache has a size limit you choose per drive, so the Mac does not need room for a full copy of the bucket. Files that have not finished uploading stay in the cache across unmounts, crashes and restarts, and are uploaded at the next mount.

## Requirements

- macOS 14 or later
- [rclone](https://rclone.org) (tested with 1.76): `brew install rclone`
- Xcode command-line tools: `xcode-select --install`
- A Hugging Face account with a private bucket

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/ContextLab/hugging-drive/main/install.sh | bash
```

The script installs rclone with Homebrew if it is missing, fetches the source into `~/.hugging-drive`, builds `Hugging Drive.app` and copies it to `/Applications`. Running it again updates the app; drives, keys and the cache are left as they are. If the app is running, the script quits it (which unmounts its drives) and reopens it afterwards.

From a checkout, `./install.sh` does the same using that checkout, and `scripts/build-app.sh` alone leaves the app in `dist/`. The app is signed ad hoc (it is not notarized).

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

## Back up with Time Machine

1. Select a mounted drive and click **Set Up…** in the Time Machine card.
2. Choose the largest size the backup disk may grow to.
3. Save the recovery key somewhere other than this Mac. It is the disk's password. It is also kept in this Mac's keychain, which is no help if the Mac is lost.
4. Click **Create Backup Disk**. A second drive named `<drive> Backup` appears: this is the encrypted disk, stored inside the bucket.
5. Give Hugging Drive Full Disk Access when the app asks (System Settings > Privacy & Security > Full Disk Access), reopen the app if macOS asks, then click **Add to Time Machine** and enter your macOS password.

Step 5 exists because the Time Machine settings do not list a disk image as a destination ("No Available Time Machine Destinations"); it can only be added with `tmutil setdestination`, and macOS refuses that command from an app without Full Disk Access. The app runs `tmutil setdestination -a` as administrator through Authorization Services, which keeps your existing destinations. (AppleScript's "with administrator privileges" was tried first: `tmutil` then fails even when the caller has Full Disk Access.) Because the app is signed ad hoc, macOS may ask for Full Disk Access again after an update.

After that the backup disk is attached whenever the drive is mounted, and Time Machine backs up to it on its own schedule.

## Restore

Select the drive and click **Restore From This Drive…**. On a Mac that did not make the backup, add the drive first, then enter the recovery key. The backup disk opens read-only; from there you can open Migration Assistant or browse the dated backups in Finder.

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
swift test            # 17 integration tests
scripts/demo.sh       # run the app with sample drives on a local test server
```

The tests use no mocks: they start a local S3 server (`rclone serve s3`), make real mounts, use the real keychain (under a separate test service name) and create real encrypted disk images. They cover mounting and writing, wrong keys, killing rclone mid-upload and checking the upload completes after the restart, replacing a mount left by a force-quit, and reading an encrypted disk back from the bucket with the local cache emptied. A second set runs the actions behind the app's buttons: adding a drive, preparing the backup disk, then restoring it from a second, empty installation with only the keys and the recovery key.

## Not yet tested

- The engine has been tested against a local S3 server, not yet against Hugging Face's gateway.
- Time Machine: the app creates, attaches and re-attaches the backup disk. Adding it as a destination has not succeeded yet. With Full Disk Access in effect, `tmutil setdestination` refused a plain APFS disk image with "Operation not supported (error 45)". The disk is now created as case-sensitive APFS, the format Time Machine uses for its own disks; whether Time Machine accepts that has not been tested. A full backup and a restore with Migration Assistant have not been run.
- The key pick-up in **Get Keys From Hugging Face…** is tested against a stand-in page, not against Hugging Face's signed-in page.
- Upload speed and storage cost for a full-size backup have not been measured.
