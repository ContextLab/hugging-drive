#!/bin/bash
# Install or update Hugging Drive. Safe to run again at any time.
#
#   curl -fsSL https://raw.githubusercontent.com/ContextLab/hugging-drive/main/install.sh | bash
#
# It installs Go (to build its own rclone) and Samba with Homebrew if they are missing, fetches the source into
# ~/.hugging-drive (or uses the checkout this script sits in), builds the app and
# copies it to /Applications. Your drives, keys and cache are not touched.

set -euo pipefail

say() { printf '==> %s\n' "$1"; }
fail() { printf 'Hugging Drive was not installed: %s\n' "$1" >&2; exit 1; }

[ "$(uname -s)" = "Darwin" ] || fail "this app is for macOS."
major="$(sw_vers -productVersion | cut -d. -f1)"
[ "$major" -ge 14 ] || fail "macOS 14 or later is needed (this Mac has $(sw_vers -productVersion))."
command -v swift >/dev/null 2>&1 || fail "the Xcode command-line tools are needed. Run: xcode-select --install"
command -v git >/dev/null 2>&1 || fail "git is needed. Run: xcode-select --install"

# Hugging Drive builds its own rclone (scripts/build-rclone.sh), which needs Go.
if ! command -v go >/dev/null 2>&1 && [ ! -x /opt/homebrew/bin/go ] && [ ! -x /usr/local/bin/go ]; then
  command -v brew >/dev/null 2>&1 || fail "Go is needed to build rclone. Install Homebrew (https://brew.sh) and run this again."
  say "Installing Go (to build rclone)"
  brew install go
fi

# Samba serves the share Time Machine backs up to. Mounting drives works without it.
if [ ! -x /opt/homebrew/sbin/samba-dot-org-smbd ] && [ ! -x /usr/local/sbin/samba-dot-org-smbd ]; then
  if command -v brew >/dev/null 2>&1; then
    say "Installing Samba (for Time Machine backups)"
    brew install samba || say "Samba could not be installed; Time Machine backups will not be available."
  fi
fi

# Use the checkout this script is in, or fetch one.
here=""
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fi
if [ -n "$here" ] && [ -f "$here/Package.swift" ]; then
  source_dir="$here"
else
  source_dir="${HUGGING_DRIVE_SRC:-$HOME/.hugging-drive}"
  if [ -d "$source_dir/.git" ]; then
    say "Updating the source in $source_dir"
    git -C "$source_dir" pull --ff-only --quiet
  else
    say "Fetching the source into $source_dir"
    git clone --quiet https://github.com/ContextLab/hugging-drive.git "$source_dir"
  fi
fi

# A running copy is asked to quit first, which unmounts its drives cleanly.
was_running=0
if pgrep -x HuggingDrive >/dev/null 2>&1; then
  was_running=1
  say "Quitting the running copy"
  say "If a Time Machine backup is running it is stopped first; this can take a few minutes"
  pkill -TERM -x HuggingDrive || true
  for _ in $(seq 1 520); do
    pgrep -x HuggingDrive >/dev/null 2>&1 || break
    sleep 0.5
  done
  if pgrep -x HuggingDrive >/dev/null 2>&1; then
    echo "Hugging Drive is still shutting down. Nothing was changed; run this again in a minute." >&2
    exit 1
  fi
fi

if ! "$source_dir/scripts/signing.sh" --check >/dev/null 2>&1; then
  cat <<'NOTE'

==> One-time setup: signing the app on this Mac
    macOS remembers an app's permissions by who signed it. So that Hugging Drive keeps
    its permissions when it is updated, this installer makes a signing certificate that
    exists only on this Mac and signs the app with it. Nothing is sent anywhere.

    You may be asked for your Mac password now, to trust that certificate. Each later
    update shows one keychain question before signing; allow it. If that question ever
    appears when you are not installing or updating Hugging Drive, deny it.

    Later, inside the app, setting up a Time Machine backup asks for an administrator
    password once more (to add the backup disk to Time Machine), and needs Full Disk
    Access for Hugging Drive in System Settings > Privacy & Security.

NOTE
fi

say "Building"
"$source_dir/scripts/build-app.sh" --install

if [ "$was_running" = 1 ]; then open -g "/Applications/Hugging Drive.app"; fi
say "Done. Open Hugging Drive from Applications."
