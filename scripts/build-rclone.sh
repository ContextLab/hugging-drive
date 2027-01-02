#!/usr/bin/env bash
# Builds the rclone that Hugging Drive runs: rclone at a fixed release with the patches in
# patches/rclone/ applied.
#
#   scripts/build-rclone.sh            # prints the path of the built rclone
#
# 01: --vfs-write-backlog: writes to a drive wait while more than that many bytes are waiting to
#     upload, so copies and backups go at the speed of the upload (as they do to a network disk)
#     instead of filling the Mac's disk with data that cannot leave the cache. Stock rclone (v1.76)
#     never makes a write wait.
# 02: after a restart, rclone uploads the files left waiting but never gives their directory
#     entries the uploaded object; the next open then threw the cached data away as "stale (remote
#     deleted)" and read the file as empty. That damaged a Time Machine backup twice (2026-12-10
#     08:05, 2026-12-11 09:22). The open now takes the object from the cache item.
# 03: a cached copy with no fingerprint that is not being written (such as the empty one 02's bug
#     left behind) hid the file in the bucket: reads returned zeros, even after a restart. Opening
#     the file now discards such a copy, and a read opens the file before it checks the size.
# 04-06: see the head of each patch (cache limit and write backlog through rc; the uploader, not
#     the close, downloads the missing parts of a file that was partly written).
# 07: two races that lost writes to a file written by several writers at once, as a disk image
#     on the drive is. (a) A write went into the cache file with the item's lock dropped and was
#     recorded as present only afterwards; a downloader fetching that part for the uploader (06)
#     could write the remote's old bytes over it in between, and the file was then uploaded and
#     marked clean without the write. (b) Closing a written file drops the lock while it stops
#     the downloaders, with the handle still open; an open arriving then failed with "internal
#     error: didn't Close file" and removed the cache file, unsent writes included (seen
#     2026-12-15 13:23:52). Writes now keep the lock, and an open waits for the close.
# 08: writes lost when rclone is killed. Which parts of a cache file hold data is kept in memory
#     and was saved only when the last handle on the file closed; a write made while another
#     handle held the file (the uploader's fill of 06) was answered as stored with nothing saved.
#     A process killed then started again with the old list, took the written parts for absent,
#     and read or filled them with the bucket's old bytes. After `kill -9` during a backup the
#     disk image on the drive had a zeroed metadata block (2026-12-16 02:17). The list is now
#     saved at every close of a written file, and written to a temporary file and renamed, so a
#     kill in the middle of a save cannot leave a half-written list (which removes the item).
#     The temporary file is made in a folder of its own (vfsMetaSaving), emptied at each start:
#     beside the list, its name could be another file's list.
# 09: files that were waiting to upload when rclone stopped are put in the directory listing at
#     the next start without an object, and nothing gave them one when the upload finished. Once
#     the cache item was gone (02 covers only while it is there), such a file read as an empty
#     new file although the remote held it, and a write to it was uploaded as a new object made
#     of the written parts only. With --dir-cache-time 87600h the listing is never read again.
#     After the app was replaced during a backup (2026-12-20 03:22, 3218 bands unsent), 22 bands
#     of the disk image were replaced that way and the backup volume in it was damaged beyond
#     repair. The reload's upload now hands its object to the directory entry.
#     End to end: scripts/pending-upload-restart-test.sh (fails without 09 with QUIET=list).
# 10: reading a folder over NFS goes page by page, and the server made the full, sorted listing
#     anew for every page: go-nfs keeps it only for a handler that has VerifierFor and
#     DataForVerifier, and rclone's has not. In the folder with a disk image's 379,000 bands,
#     six `find` runs kept rclone at over 150 % CPU for more than an hour (2026-12-21). The
#     handler now keeps the listings of the 16 folders read last, each only while the folder's
#     entries stay the same, and sorting no longer builds two paths per comparison.
#     Asking for a name that is not in the folder (macOS asks for "._name" beside every file)
#     also went through all its names, to compare their normal forms: now only through the
#     names that are not in normal form themselves.
# 11: uploads adapt to the connection. With a busy Mac and a VPN the connection fell to 140 KB/s;
#     8 uploads shared it with two downloads that Time Machine's reads waited for, the share timed
#     out and the backup failed (2026-12-24 19:29). A read waiting over 3 s for a download now
#     puts all uploads but one back in the queue until it has its data. An upload under 100 kB/s
#     halves how many run at once, one over 400 kB/s allows one more, up to --transfers.
# 12: a cancelled upload's connection was closed, but macOS went on sending what its buffer still
#     held: seven cancelled uploads left 2.9 MB that took the connection from the read they had
#     been cancelled for (scripts/slow-connection-test.py, 2026-12-25). Closing now drops it.
# 13: a read waits up to 5 minutes for a network that is gone, trying every 5 s. Without a network
#     each try fails at once, so the 10 tries were over in moments and Time Machine got a disk
#     error (RESULT 70, 2026-12-27 13:34: "no such host" for two minutes).
# 14: a power cut lost writes that Time Machine had been told were on the disk, and could make
#     lost data look present. The NFS server now does what a flush asks for (COMMIT), and data
#     reaches the disk before the list that says it is there. The server is a library, go-nfs,
#     so the build uses a copy of it with patches/go-nfs/ applied.
#     End to end: scripts/kill-integrity-test.sh, mode power (2026-12-28).
# 15: --vfs-offline-wait sets how long a read waits for the network (5 minutes in 13), and broken,
#     silent or intercepted connections count as a missing network too: a Mac that sleeps gets one
#     at each short wake, and ten in a row failed the read (2026-12-28).
# 16: with the Mac's disk full, the uploader could not save a cache entry, removed the file and so
#     waited for its own upload to end: all uploads hung and the backup disk stood still until a
#     restart (2026-12-30 12:03). An open by another program would have deleted the unsent changes.
#     A changed file now stays in the cache, and its upload is tried again.
# 17: a cache file of which only a part is there took its whole length on APFS: 10.0 GB where rclone
#     counted 6.8 GB (2027-01-02). The cleaner gives back the space of the missing parts of files
#     that are closed and have nothing to upload.
# 18: the NFS server's handles were one 4 KB file per path, written again at every lookup: 883,045
#     files, 3.6 GB (2027-01-02). They are now links, which take no blocks, written once. An older
#     rclone cannot read them: delete serve-nfs-handle-cache-disk before going back to one.
#
# Needs Go (brew install go) and git. The result is kept in .build/rclone/ and rebuilt only
# when the release or a patch changes.

set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
release="v1.76.0"
out="$root/.build/rclone"
src="$out/src"
nfs="$out/go-nfs"
nfs_release="v0.0.4"  # the one rclone's go.mod asks for
binary="$out/rclone"
stamp="$out/stamp"
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

if ! command -v go >/dev/null 2>&1; then
  # An update started from the app runs this without the installer, which installs Go.
  command -v brew >/dev/null 2>&1 || { echo "Go is needed to build rclone: install Homebrew, then brew install go" >&2; exit 1; }
  echo "==> Installing Go (to build rclone)" >&2
  brew install go >&2
fi

want="$release $(cat "$root"/patches/rclone/*.patch "$root"/patches/go-nfs/*.patch | shasum -a 256 | cut -c1-16)"
if [ -x "$binary" ] && [ -f "$stamp" ] && [ "$(cat "$stamp")" = "$want" ]; then
  echo "$binary"
  exit 0
fi

echo "==> Building rclone $release with Hugging Drive's patches" >&2
mkdir -p "$out"
if [ ! -d "$src/.git" ]; then
  git clone --quiet --depth 1 --branch "$release" https://github.com/rclone/rclone.git "$src" 2>/dev/null
fi
git -C "$src" fetch --quiet --depth 1 origin tag "$release" 2>/dev/null || true
git -C "$src" checkout --quiet --force "$release" 2>/dev/null
git -C "$src" clean --quiet -fd
grep -q "willscott/go-nfs $nfs_release\$" "$src/go.mod" || { echo "rclone $release does not use go-nfs $nfs_release" >&2; exit 1; }
# Fetched from rclone's own module file, so checked against its go.sum.
nfs_module="$(cd "$src" && go mod download github.com/willscott/go-nfs && go list -m -f '{{.Dir}}' github.com/willscott/go-nfs)"
rm -rf "$out/go-nfs"
cp -R "$nfs_module" "$nfs"
chmod -R u+w "$nfs"
git -C "$nfs" init --quiet  # else git apply takes the paths for the project's and does nothing
for patch in "$root"/patches/go-nfs/*.patch; do
  git -C "$nfs" apply "$patch"
done
for patch in "$root"/patches/rclone/*.patch; do
  git -C "$src" apply "$patch"
done
# The patched code's own tests, and the tests of the cache and the NFS server it changes.
(cd "$src" && go test ./vfs/ ./vfs/vfscache/... ./cmd/serve/nfs/ ./fs/fshttp/ >&2)
(cd "$nfs" && go test . >&2)
(cd "$src" && go build -trimpath -ldflags "-s -X github.com/rclone/rclone/fs.Version=$release-hd" -o "$binary" .)
echo "$want" > "$stamp"
echo "$binary"
