#!/bin/bash
# Give this Mac its own signing identity for Hugging Drive, once, and print its name.
#
#   scripts/signing.sh            make the identity if it is missing, then unlock it
#   scripts/signing.sh --check    exit 0 if the identity exists (makes nothing, asks nothing)
#   scripts/signing.sh --lock     lock the identity again (done after every signing)
#
# Why: macOS remembers permissions (Full Disk Access, network volumes) by who signed an
# app. An app signed "ad hoc" looks like a new app after every build and loses them.
# Signed with an identity that stays the same, it keeps them across updates.
#
# The identity is a self-signed certificate that exists only on this Mac. Its key lives
# in its own keychain (hugging-drive-signing), which is locked except while a build is
# being signed. Its password is generated here and kept in your login keychain, in an
# entry that no program may read without asking you: every build shows one macOS
# keychain question. That question is the protection. A program that could sign as
# Hugging Drive without it would inherit the app's permissions, so if the question
# ever appears when you are not installing or updating Hugging Drive, deny it.
# Nothing is sent anywhere. macOS also asks for your password once, to mark the
# certificate as trusted for signing code on this Mac.

set -euo pipefail

name="Hugging Drive Local Signing"
keychain="$HOME/Library/Keychains/hugging-drive-signing.keychain-db"
service="hugging-drive-signing"

password() { security find-generic-password -s "$service" -a keychain -w 2>/dev/null; }
works() {
  local probe; probe="$(mktemp "${TMPDIR:-/tmp}/hd-sign-probe.XXXXXX")"
  cp /usr/bin/true "$probe"
  local ok=1
  if codesign --force --sign "$name" --keychain "$keychain" "$probe" >/dev/null 2>&1; then ok=0; fi
  rm -f "$probe"
  return $ok
}
unlock() {
  local pw; pw="$(password)" || return 1
  security unlock-keychain -p "$pw" "$keychain" 2>/dev/null
}
listed() { security list-keychains -d user | tr -d '" ' | grep -qx "$keychain"; }
list() {
  listed && return 0
  local current=()
  while IFS= read -r line; do current+=("$(printf '%s' "$line" | sed -e 's/^ *"//' -e 's/"$//')"); done \
    < <(security list-keychains -d user)
  security list-keychains -d user -s "${current[@]}" "$keychain"
}

present() { [ -f "$keychain" ] && security find-certificate -c "$name" "$keychain" >/dev/null 2>&1; }

if [ "${1:-}" = "--check" ]; then present; exit $?; fi
if [ "${1:-}" = "--lock" ]; then security lock-keychain "$keychain" 2>/dev/null || true; exit 0; fi

if present; then
  echo "==> macOS will ask whether \"security\" may use the Hugging Drive signing keychain entry: allow it" >&2
fi
if present && unlock && list && works; then
  printf '%s\n' "$name"
  exit 0
fi

work="$(mktemp -d "${TMPDIR:-/tmp}/hd-signing.XXXXXX")"
trap 'if [ -n "$work" ] && [ -d "$work" ]; then rm -rf "$work"; fi' EXIT
chmod 700 "$work"

# A half-made identity from an earlier try is replaced.
if [ -f "$keychain" ]; then security delete-keychain "$keychain" >/dev/null 2>&1 || true; fi

pw="$(/usr/bin/openssl rand -hex 20)"
# -T "" leaves the entry with no program allowed to read it unasked.
security delete-generic-password -s "$service" -a keychain >/dev/null 2>&1 || true
security add-generic-password -s "$service" -a keychain -l "Hugging Drive signing keychain" -T "" -w "$pw"

cat > "$work/cert.conf" <<CONF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $name
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CONF
# /usr/bin/openssl is the one every Mac has; its PKCS#12 files are the kind macOS reads.
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -config "$work/cert.conf" \
  -keyout "$work/key.pem" -out "$work/cert.pem" >/dev/null 2>&1
/usr/bin/openssl pkcs12 -export -inkey "$work/key.pem" -in "$work/cert.pem" \
  -name "$name" -out "$work/identity.p12" -passout pass:transfer >/dev/null 2>&1

security create-keychain -p "$pw" "$keychain"
security set-keychain-settings -l -u -t 300 "$keychain"       # locks at sleep and after 5 minutes
security unlock-keychain -p "$pw" "$keychain"
security import "$work/identity.p12" -k "$keychain" -P transfer -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$pw" "$keychain" >/dev/null
list

if ! works; then
  echo "==> macOS will ask for your password, to trust this Mac's own signing certificate" >&2
  security add-trusted-cert -r trustRoot -p codeSign -k "$keychain" "$work/cert.pem"
fi
works || { echo "The signing identity could not be set up." >&2; exit 1; }
printf '%s\n' "$name"
