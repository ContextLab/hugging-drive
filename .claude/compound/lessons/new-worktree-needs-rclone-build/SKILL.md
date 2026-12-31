---
name: new-worktree-needs-rclone-build
description: Use when running swift test in a new git worktree of hugging-drive, or when CoreTests dies with "Unexpectedly found nil while unwrapping an Optional value" near its rclone setup.
created: 2026-12-31
origin: project dip-and-crash, session e442ad24
---
A new worktree has no `.build/rclone/rclone`, and the tests look for it there: CoreTests ends with "Fatal error: Unexpectedly found nil while unwrapping an Optional value" (CoreTests.swift:36) and 0 tests run. From the worktree, first run `cp -Rc <main checkout>/.build/rclone .build/rclone && scripts/build-rclone.sh`; the script then prints the worktree's own rclone path. Then run `swift test`.
