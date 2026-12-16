"""After the kill -9 of rclone at 02:17:03: which files that were dirty before the kill were
uploaded afterwards, and which were not? Reads the rclone log(s) and kill-dirty-before.txt."""
import glob
import os
import re

S = "/private/tmp/claude-501/s/599024425287/scratchpad"
logs = sorted(glob.glob(os.path.expanduser(
    "~/Library/Logs/HuggingDrive/479184F0-FFD5-4EC0-B457-214B97666658*.log")))
dirty = {}
for line in open(S + "/kill-dirty-before.txt"):
    parts = line.rsplit(" ", 2)
    if len(parts) == 3:
        dirty[parts[0]] = (int(parts[1]), int(parts[2]))

pat = re.compile(rb"^(2026/12/16 \d\d:\d\d:\d\d) (\w+) *: (.+?): (.*)$")
snap, kill, restart = b"2026/12/16 02:16:40", b"2026/12/16 02:17:03", b"2026/12/16 02:17:18"
up_before, up_after, queued_after, other_after = set(), set(), set(), {}
for path in logs:
    with open(path, "rb") as f:
        for raw in f:
            if not raw.startswith(b"2026/12/16 02:"):
                continue
            m = pat.match(raw.rstrip())
            if not m:
                continue
            t, _, name, msg = m.groups()
            name = name.decode("utf-8", "replace")
            if name not in dirty:
                continue
            if b"upload succeeded" in msg:
                (up_before if t < restart else up_after).add(name)
            elif b"queuing for upload" in msg and t >= restart:
                queued_after.add(name)
            elif t >= restart and t < b"2026/12/16 02:30:00" and b"last modified" not in msg:
                other_after.setdefault(msg[:70].decode("utf-8", "replace"), set()).add(name)

print("dirty before the kill:", len(dirty))
print("of those, upload succeeded between 02:00 and the restart:", len(up_before))
print("of those, upload succeeded after the restart:", len(up_after))
print("queued after the restart:", len(queued_after))
never = sorted(n for n in dirty if n not in up_after)
print("dirty before, NO upload after the restart:", len(never))
never2 = [n for n in never if n not in up_before]
print("... and no upload logged before the restart either:", len(never2))
for n in never2[:15]:
    print("   ", n, dirty[n])
print("other messages after the restart for these files:")
for k, v in sorted(other_after.items(), key=lambda kv: -len(kv[1]))[:8]:
    print("  %5d  %s" % (len(v), k))
