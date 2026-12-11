#!/usr/bin/env bash
# Builds the rclone that Hugging Drive runs: rclone at a fixed release with the patches in
# patches/rclone/ applied.
#
#   scripts/build-rclone.sh            # prints the path of the built rclone
#
# The main patch adds --vfs-write-backlog: writes to a drive wait while more than that many
# bytes are waiting to upload, so copies and backups go at the speed of the upload (as they do
# to a network disk) instead of filling the Mac's disk with data that cannot leave the cache.
# Stock rclone (v1.76) never makes a write wait.
#
# Needs Go (brew install go) and git. The result is kept in .build/rclone/ and rebuilt only
# when the release or a patch changes.

set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
release="v1.76.0"
out="$root/.build/rclone"
src="$out/src"
binary="$out/rclone"
stamp="$out/stamp"
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

if ! command -v go >/dev/null 2>&1; then
  # An update started from the app runs this without the installer, which installs Go.
  command -v brew >/dev/null 2>&1 || { echo "Go is needed to build rclone: install Homebrew, then brew install go" >&2; exit 1; }
  echo "==> Installing Go (to build rclone)" >&2
  brew install go >&2
fi

want="$release $(cat "$root"/patches/rclone/*.patch | shasum -a 256 | cut -c1-16)"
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
for patch in "$root"/patches/rclone/*.patch; do
  git -C "$src" apply "$patch"
done
# The patched code's own tests, and the tests of the cache it changes.
(cd "$src" && go test ./vfs/vfscache/writeback/ ./vfs/vfscache/ >&2)
(cd "$src" && go build -trimpath -ldflags "-s -X github.com/rclone/rclone/fs.Version=$release-hd" -o "$binary" .)
echo "$want" > "$stamp"
echo "$binary"
