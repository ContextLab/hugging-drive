#!/bin/bash
# Build "Hugging Drive.app" into dist/.
#
#   scripts/build-app.sh [--install]
#
# --install also copies the app to /Applications (replacing an earlier copy).
# Needs Xcode's command-line tools (swift, iconutil, codesign). The first build on a Mac
# makes that Mac's signing identity (scripts/signing.sh), which may ask for your password.

set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"
version="$(tr -d ' \n' < VERSION)"
# The commit and checkout this app is built from: the app compares the commit with GitHub to
# offer updates, and builds them in this same checkout.
commit="$(git -C "$root" rev-parse HEAD 2>/dev/null || true)"
app="$root/dist/Hugging Drive.app"
work="$(mktemp -d "${TMPDIR:-/tmp}/hugging-drive-build.XXXXXX")"
trap 'if [ -n "$work" ] && [ -d "$work" ]; then rm -rf "$work"; fi' EXIT

# Hugging Drive runs its own rclone build, with the patches in patches/rclone/.
rclone="$("$root/scripts/build-rclone.sh")"

echo "==> Compiling"
# HD_SCRATCH: a build folder of its own, for a build that runs while `swift test` holds .build
# (SwiftPM locks the folder, and a second build there waits for the first to end).
scratch=()
if [ -n "${HD_SCRATCH:-}" ]; then scratch=(--scratch-path "$HD_SCRATCH"); fi
swift build -c release --product HuggingDrive ${scratch[@]+"${scratch[@]}"}
binary="$(swift build -c release --show-bin-path ${scratch[@]+"${scratch[@]}"})/HuggingDrive"

echo "==> Drawing the icon"
"$binary" --render-icon "$work/icon.png"
iconset="$work/AppIcon.iconset"
mkdir -p "$iconset"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" "$work/icon.png" --out "$iconset/icon_${size}x${size}.png" >/dev/null
  double=$((size * 2))
  sips -z "$double" "$double" "$work/icon.png" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$work/AppIcon.icns"

echo "==> Assembling the app"
if [ -d "$app" ]; then rm -rf "$app"; fi
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Helpers"
cp "$binary" "$app/Contents/MacOS/HuggingDrive"
cp "$rclone" "$app/Contents/Helpers/rclone"
cp "$work/AppIcon.icns" "$app/Contents/Resources/AppIcon.icns"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Hugging Drive</string>
  <key>CFBundleDisplayName</key><string>Hugging Drive</string>
  <key>CFBundleIdentifier</key><string>com.contextlab.hugging-drive</string>
  <key>CFBundleExecutable</key><string>HuggingDrive</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>HDCommit</key><string>$commit</string>
  <key>HDSource</key><string>$root</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>LSUIElement</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>Hugging Drive asks macOS to add your backup disk to Time Machine.</string>
</dict>
</plist>
PLIST
# Signed with this Mac's own identity (scripts/signing.sh), the app keeps its macOS
# permissions across updates. Without one it is signed ad hoc and loses them on each build.
if identity="$("$root/scripts/signing.sh")"; then
  codesign --force --sign "$identity" --keychain "$HOME/Library/Keychains/hugging-drive-signing.keychain-db" \
    --identifier com.contextlab.hugging-drive.rclone "$app/Contents/Helpers/rclone" >/dev/null
  codesign --force --sign "$identity" --keychain "$HOME/Library/Keychains/hugging-drive-signing.keychain-db" \
    --identifier com.contextlab.hugging-drive "$app" >/dev/null
  "$root/scripts/signing.sh" --lock
  echo "    signed as $identity"
else
  codesign --force --sign - "$app/Contents/Helpers/rclone" >/dev/null 2>&1
  codesign --force --sign - "$app" >/dev/null 2>&1
  echo "    signed ad hoc (no signing identity): macOS will ask for its permissions again after each update"
fi
echo "    built $app"

if [ "${1:-}" = "--install" ]; then
  target="/Applications/Hugging Drive.app"
  if [ -d "$target" ]; then rm -rf "$target"; fi
  cp -R "$app" "$target"
  echo "    installed $target"
fi
