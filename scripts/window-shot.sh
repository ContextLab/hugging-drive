#!/bin/bash
# usage: scripts/window-shot.sh PID OUT.png [TITLE]
# Screenshot one on-screen window of a process (the first one, or the one whose title
# contains TITLE), without the rest of the screen. Used to check the app's windows.
PID="$1"; OUT="$2"; TITLE="${3:-}"
ID=$(/usr/bin/swift -e '
import CoreGraphics
let pid = Int(CommandLine.arguments[1])!, title = CommandLine.arguments[2]
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]
for w in list where (w[kCGWindowOwnerPID as String] as? Int) == pid && (w[kCGWindowLayer as String] as? Int) == 0 {
    let name = w[kCGWindowName as String] as? String ?? ""
    if title.isEmpty || name.contains(title) { print(w[kCGWindowNumber as String]!); break }
}' "$PID" "$TITLE" 2>/dev/null)
[ -n "$ID" ] || { echo "no window found for pid $PID"; exit 1; }
/usr/sbin/screencapture -x -o -l "$ID" "$OUT" && echo "$OUT"
