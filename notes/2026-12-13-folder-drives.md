# 2026-12-13: a drive can be a folder inside a bucket

Goal: several lab Macs back up to one bucket, each to its own folder (`owner/bucket/alice-mbp`).

## What changed

- `Drive.folder: String?` (nil = whole bucket). Synthesized Codable: an old drives.json with no
  `folder` key loads (test `testDriveListFromBeforeFoldersStillLoads`, real file).
- `Drive.parseBucketID` returns `(namespace, bucket, folder?)`; accepts `owner/bucket/a/b`; no empty
  segments, folder segments not `.`/`..`. The old test listed `a/b/c` as invalid; that case is now
  valid by design and was moved to the positive cases of `testFolderLocationsAreParsed`.
- `Drive.location` (display), `Drive.remotePath` (rclone path after `HD:`), `Drive.overlaps`.
- Engine: `nfsmount HD:<remotePath>`; `mountProcesses(remote:mountPoint:)` (renamed from
  `bucket:`); the trailing space in the match keeps `bucket` and `bucket/folder` apart (tested).
- Key check (`openProblem`) still lists `HD:<bucket>`, not the folder: keys are per bucket, and an
  empty prefix may be "not found" on some S3 services. rclone's VFS treats a missing root folder as
  empty (`vfs/dir.go` `_readDir`: ErrorDirNotFound -> empty), so a new folder mounts empty.
  On `rclone serve s3`, `lsf HD:bucket/missing` also succeeds (empty), checked by hand.
- App: default name = last folder segment; refuses same location / inside / holds an existing drive.
- README: Add a drive, Several Macs in one bucket, Where things are kept, Known limits.

## Not done

- Not tested against Hugging Face by the implementing agent. Tested afterwards by the main session
  (2026-12-13 21:29 and 21:30, `scripts/hf-folder-check.sh`, contextlab/hypernet-backup, keys from the
  existing drive's keychain entries, never printed): `lsf` of a folder that did not exist returned
  nothing and exit 0; `nfsmount` of it mounted with 0 entries; a 3 MB random file and `sub/a.txt`
  written there read back the same from the mount and from the bucket (`rclone cat | cmp`); the
  bucket top did not get them; `purge` removed the folder (its only ERROR, GetBucketVersioning 501,
  is from purge, which the app does not use).
- Not yet run: a Time Machine backup into a folder drive, and adding one through the app's window.
