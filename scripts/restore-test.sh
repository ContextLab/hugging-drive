#!/bin/bash
# Restore test for the bucket's Time Machine backups.
#
#   scripts/restore-test.sh create DIR MANIFEST   make DIR with files of many kinds; write MANIFEST
#   scripts/restore-test.sh manifest DIR OUT      describe DIR (paths, kinds, sizes, modes, mtimes,
#                                                 symlink targets, xattrs, SHA-256) into OUT
#   scripts/restore-test.sh run DIR MANIFEST RESTORED
#       the whole test: wait for a backup to the bucket to complete after now, delete DIR, wait for
#       the next one, restore DIR from that backup's previous one into RESTORED with tmutil, and
#       compare RESTORED with MANIFEST. Exits 0 only if they match (names may differ only in
#       Unicode normalization, which Time Machine changes; it says so).
#   scripts/restore-test.sh restore NAME DIR MANIFEST RESTORED
#       the last step alone: restore DIR from backup NAME (e.g. 2026-12-13-122317.backup).
#   scripts/restore-test.sh after-backup NAME DIR MANIFEST RESTORED
#       the second half of run, for a backup NAME known to hold DIR: delete DIR, wait for the
#       next backup, restore DIR from NAME and compare.
#
# The destination is the one named hd4455 (Hugging Drive's Samba share). Reads no secrets.
set -euo pipefail
plist=/Library/Preferences/com.apple.TimeMachine.plist
dest_name=hd4455

manifest() {   # manifest DIR OUT
    python3 - "$1" "$2" <<'EOF'
import hashlib, json, os, stat, subprocess, sys
root, out = sys.argv[1], sys.argv[2]
entries = []
for dirpath, dirnames, filenames in os.walk(root):
    dirnames.sort()
    for name in sorted(dirnames) + sorted(filenames):
        p = os.path.join(dirpath, name)
        rel = os.path.relpath(p, root)
        st = os.lstat(p)
        e = {"path": rel, "mode": oct(stat.S_IMODE(st.st_mode)), "mtime": int(st.st_mtime)}
        if stat.S_ISLNK(st.st_mode):
            e.update(kind="link", target=os.readlink(p))
        elif stat.S_ISDIR(st.st_mode):
            e.update(kind="dir")
        else:
            h = hashlib.sha256()
            with open(p, "rb") as f:
                for chunk in iter(lambda: f.read(1 << 20), b""):
                    h.update(chunk)
            e.update(kind="file", size=st.st_size, sha256=h.hexdigest(), links=st.st_nlink)
        if not stat.S_ISLNK(st.st_mode):
            xs = {}
            # macOS's Python has no os.listxattr: ask the xattr tool.
            names = subprocess.run(["xattr", p], capture_output=True, text=True).stdout.split("\n")
            for x in sorted(n for n in names if n):
                if x.startswith("com.apple.") and x != "com.apple.FinderInfo":
                    continue   # system bookkeeping (quarantine, provenance), not content
                v = subprocess.run(["xattr", "-px", x, p], capture_output=True, text=True, check=True).stdout
                xs[x] = hashlib.sha256(v.encode()).hexdigest()
            e["xattrs"] = xs
            # ACL entries: the lines after the first of `ls -lde`.
            acl = subprocess.run(["/bin/ls", "-lde", p], capture_output=True, text=True).stdout
            e["acl"] = [l.strip() for l in acl.splitlines()[1:]]
        entries.append(e)
json.dump(entries, open(out, "w"), indent=1, ensure_ascii=False)
print("%d entries, %d bytes in files" % (len(entries), sum(e.get("size", 0) for e in entries)))
EOF
}

create() {   # create DIR MANIFEST
    local d=$1
    [ ! -e "$d" ] || { echo "$d exists already" >&2; exit 1; }
    mkdir -p "$d/text" "$d/binary" "$d/media" "$d/nested/a/b/c/d" "$d/empty folder" "$d/links"
    # Text: prose, a CSV, a long log, a file with no newline at the end, a zero-length file.
    cp "$(dirname "$0")/../README.md" "$d/text/README.md"
    python3 -c '
import random, sys
r = random.Random()   # new contents on every run
with open(sys.argv[1], "w") as f:
    f.write("id,value,label\n")
    for i in range(50000): f.write("%d,%.6f,%s\n" % (i, r.random(), r.choice("abcdef")))
with open(sys.argv[2], "w") as f:
    for i in range(200000): f.write("2026-12-13 line %d %s\n" % (i, "x" * r.randrange(80)))
' "$d/text/data.csv" "$d/text/long.log"
    printf 'no newline at the end' > "$d/text/no-newline.txt"
    : > "$d/text/empty.txt"
    printf 'r\xc3\xa9sum\xc3\xa9 \xe6\x97\xa5\xe6\x9c\xac\n' > "$d/text/résumé 日本 (unicode name).txt"
    # Binary: random bytes at sizes around block and band edges.
    for n in 1 4095 4096 4097 1048576 $((8388608 + RANDOM)) $((67108864 + RANDOM)) 134217729; do
        head -c "$n" /dev/urandom > "$d/binary/random-$n.bin"
    done
    # Zeros compress to nothing and may be stored sparse.
    dd if=/dev/zero of="$d/binary/zeros-16M.bin" bs=1048576 count=16 2>/dev/null
    # Media: an image converted from a system icon, and a PDF made from text.
    sips -s format png /System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/GenericDocumentIcon.icns \
        --out "$d/media/icon.png" >/dev/null
    sips -s format jpeg "$d/media/icon.png" --out "$d/media/icon.jpg" >/dev/null
    cupsfilter "$d/text/README.md" > "$d/media/readme.pdf" 2>/dev/null || true
    [ -s "$d/media/readme.pdf" ] || rm -f "$d/media/readme.pdf"
    ditto -c -k --sequesterRsrc "$d/text" "$d/media/text.zip"
    # Deep nesting, permissions, an executable, extended attributes, symbolic links.
    printf 'deep\n' > "$d/nested/a/b/c/d/deep.txt"
    printf '#!/bin/sh\necho hello\n' > "$d/nested/run.sh"; chmod 755 "$d/nested/run.sh"
    printf 'private\n' > "$d/nested/private.txt"; chmod 600 "$d/nested/private.txt"
    printf 'tagged\n' > "$d/nested/tagged.txt"
    xattr -w org.contextlab.restore-test "a value of the test's own" "$d/nested/tagged.txt"
    ln -s ../text/README.md "$d/links/readme-link"
    ln -s /nonexistent/target "$d/links/dangling-link"
    # A hard link, an access control entry, an emoji in a name, a name with a leading dot.
    ln "$d/nested/tagged.txt" "$d/nested/tagged-hardlink.txt"
    printf 'acl\n' > "$d/nested/with-acl.txt"; chmod +a "everyone deny delete" "$d/nested/with-acl.txt"
    printf 'emoji\n' > "$d/text/notes 📦 $(date +%H%M).txt"
    printf 'hidden\n' > "$d/nested/.hidden"
    # A file with an older time, to check that times come back.
    printf 'old\n' > "$d/nested/old.txt"; touch -t 202612120900.00 "$d/nested/old.txt"
    manifest "$d" "$2"
}

completed() {   # newest completed backup to the bucket, as seconds since the epoch (0 if none)
    plutil -extract Destinations xml1 -o - "$plist" | python3 -c '
import datetime, plistlib, sys
for d in plistlib.loads(sys.stdin.buffer.read()):
    if d.get("LastKnownVolumeName") == sys.argv[1]:
        s = d.get("SnapshotDates", [])
        # plistlib gives UTC times without a zone; naive .timestamp() would read them as local.
        print(int(max(s).replace(tzinfo=datetime.timezone.utc).timestamp()) if s else 0); break
else: print(0)' "$dest_name"
}

wait_for_backup_after() {   # wait_for_backup_after EPOCH: wait (3 h at most) for one to complete
    local after=$1 deadline=$(( $(date +%s) + 3 * 3600 ))
    while [ "$(completed)" -le "$after" ]; do
        [ "$(date +%s)" -lt "$deadline" ] || { echo "no backup completed within 3 h" >&2; exit 1; }
        sleep 60
    done
    echo "$(date '+%F %T') backup completed at $(date -r "$(completed)" '+%F %T')"
    # The completion date is recorded before the job ends: it goes on thinning old backups
    # (ThinningPostBackup), and the restore step refuses to run until it does (2026-12-13 20:01).
    while tmutil status 2>/dev/null | grep 'Running = 1' >/dev/null; do
        [ "$(date +%s)" -lt "$deadline" ] || { echo "backup still running after 3 h" >&2; exit 1; }
        sleep 30
    done
    echo "$(date '+%F %T') Time Machine idle"
}

rt_mnt=""
release() {   # unmount the snapshot this script mounted
    if [ -n "$rt_mnt" ]; then umount "$rt_mnt" 2>/dev/null || true; rmdir "$rt_mnt" 2>/dev/null || true; rt_mnt=""; fi
}

restore_from() {   # restore_from NAME DIR MANIFEST RESTORED: restore DIR from backup NAME, compare
    local name=$1 d=$2 m=$3 r=$4
    # grep -q would stop reading early and, under pipefail, fail on tmutil's SIGPIPE.
    tmutil listbackups 2>/dev/null | grep -F "/$name/" >/dev/null \
        || { echo "tmutil does not list $name" >&2; tmutil listbackups 2>&1 | tail -5 >&2; exit 1; }
    # listbackups names each backup's path but leaves it unmounted (2026-12-13 15:02): mount
    # the backup's snapshot read-only from the volume Time Machine has attached, and let it go after.
    # Only between backups: a snapshot mounted during one may keep Time Machine from unmounting.
    tmutil status 2>/dev/null | grep 'Running = 0' >/dev/null || { echo "a backup is running; try after it" >&2; exit 1; }
    # The volume inside the bucket's image: listbackups (above) attaches the image and leaves it
    # attached. Find it with hdiutil, which needs no access to the share's mount point: that
    # folder is root's only, so a find there gets "Permission denied" (2026-12-13 20:05).
    local dev
    dev=$(hdiutil info -plist | python3 -c '
import plistlib, sys
for i in plistlib.loads(sys.stdin.buffer.read())["images"]:
    if i.get("image-path", "").startswith("/Volumes/.timemachine/"):
        for e in i.get("system-entities", []):
            if e.get("content-hint") == "41504653-0000-11AA-AA11-00306543ECAC":
                print(e["dev-entry"]); sys.exit()')
    [ -n "$dev" ] || { echo "the bucket's backup image is not attached (tmutil listbackups attaches it)" >&2; exit 1; }
    echo "$(date '+%F %T') backup volume: $dev"
    # Globals, not locals: the EXIT trap runs after this function has returned.
    rt_mnt=$(mktemp -d -t restore-snapshot)
    trap release EXIT
    mount_apfs -o rdonly,nobrowse -s "com.apple.TimeMachine.$name" "$dev" "$rt_mnt"
    local mnt=$rt_mnt
    local src="$mnt/$name" inside="" v
    for v in "$src"/*/; do [ -e "$v${d#/}" ] && { inside=${v%/}; break; }; done
    [ -n "$inside" ] || { echo "$d is not in $name" >&2; ls "$src" >&2; exit 1; }
    echo "$(date '+%F %T') restoring from $name ($dev)"
    tmutil restore -v "$inside$d" "$r" | tail -2
    release
    local got
    got=$(mktemp -t restore-manifest)
    manifest "$r" "$got"
    if cmp -s "$m" "$got"; then
        echo "$(date '+%F %T') MATCH: $r is the same as the folder that was deleted"
    elif python3 - "$m" "$got" <<'PY'
import json, sys, unicodedata
a, b = (json.load(open(f)) for f in sys.argv[1:3])
nfc = lambda es: [dict(e, path=unicodedata.normalize("NFC", e["path"])) for e in es]
sys.exit(0 if nfc(a) == nfc(b) else 1)
PY
    then
        # Time Machine's copy stores names decomposed (NFD): the 12:23 backup itself held the
        # name that way. Finder and APFS treat the two forms as the same name.
        echo "$(date '+%F %T') MATCH except Unicode normalization of names:"
        # diff exits 1 on any difference: under pipefail that would fail a passing test (20:04).
        { diff "$m" "$got" || true; } | grep '"path"'
    else
        echo "$(date '+%F %T') DIFFERENT:"; diff "$m" "$got" | head -40; exit 1
    fi
}

run() {   # run DIR MANIFEST RESTORED
    local d=$1 m=$2 r=$3
    [ -d "$d" ] && [ -s "$m" ] || { echo "make $d first: $0 create $d $m" >&2; exit 1; }
    [ ! -e "$r" ] || { echo "$r exists already" >&2; exit 1; }
    # A backup already running may have passed the folder: let it finish first.
    if tmutil status 2>/dev/null | grep 'Running = 1' >/dev/null; then
        echo "$(date '+%F %T') a backup is running; waiting for it to finish"
        while tmutil status 2>/dev/null | grep 'Running = 1' >/dev/null; do sleep 30; done
    fi
    local created
    created=$(( $(date +%s) ))
    echo "$(date '+%F %T') waiting for a backup that includes $d (made $(date -r "$created" '+%T'))"
    wait_for_backup_after "$created"
    after_backup "$(date -r "$(completed)" '+%Y-%m-%d-%H%M%S').backup" "$d" "$m" "$r"
}

after_backup() {   # after_backup NAME DIR MANIFEST RESTORED: NAME has DIR; delete DIR, wait for
                   # the next backup, then restore DIR from NAME and compare
    local name=$1 d=$2 m=$3 r=$4
    local with
    with=$(date -j -f '%Y-%m-%d-%H%M%S' "${name%.backup}" +%s)
    if [ -e "$d" ]; then
        # The folder's own ACL denies deletion (2026-12-13 17:52): take the ACLs off first.
        # Not `chmod -RN`: it fails on a link whose target is missing (2026-12-15 04:37).
        find "$d" ! -type l -exec chmod -N {} +
        rm -rf "$d"
    fi
    echo "$(date '+%F %T') deleted $d; waiting for the next backup"
    wait_for_backup_after "$with"
    restore_from "$name" "$d" "$m" "$r"
}

case "${1:-}" in
    create) create "$2" "$3" ;;
    manifest) manifest "$2" "$3" ;;
    run) run "$2" "$3" "$4" ;;
    restore) restore_from "$2" "$3" "$4" "$5" ;;
    after-backup) after_backup "$2" "$3" "$4" "$5" ;;
    *) sed -n '2,18p' "$0"; exit 2 ;;
esac
