#!/usr/bin/env python3
"""How long the share took to answer each SMB2 request, from a Samba log written with
`log level = 1 smb2:10` (each request logs smbd_smb2_request_dispatch and, when answered,
smbd_smb2_request_done_ex, both with its message id).

Prints, per kind of request: how many, the median, the longest; then every request slower than
SECONDS, and every request that was never answered (still open when the log ends, or when the
client hung up). macOS drops a share that does not answer within 30 s.

Usage: samba-request-times.py LOG [SECONDS=2] [--from HH:MM:SS] [--to HH:MM:SS]
"""
import re, sys, datetime, statistics, collections

args = sys.argv[1:]
def option(name):
    if name in args:
        i = args.index(name); value = args[i + 1]; del args[i:i + 2]; return value
since, until = option('--from'), option('--to')
path = args[0]; slow = float(args[1]) if len(args) > 1 else 2.0

head = re.compile(r'^\[(\d+/\d+/\d+ \d+:\d+:\d+\.\d+),\s+\d+, pid=(\d+)')
start = re.compile(r'smbd_smb2_request_dispatch: opcode\[SMB2_OP_(\w+)\] mid = (\d+)')
done = re.compile(r'smbd_smb2_request_done_ex: mid \[(\d+)\].*status\[(\w+)\]')

open_requests = {}            # (pid, mid) -> (time, kind)
times = collections.defaultdict(list); slow_ones = []; when = None; pid = None; last = None
for line in open(path, errors='replace'):
    m = head.match(line)
    if m:
        when = datetime.datetime.strptime(m.group(1), '%Y/%m/%d %H:%M:%S.%f'); pid = m.group(2)
        continue
    if when is None:
        continue
    clock = when.strftime('%H:%M:%S')
    if (since and clock < since) or (until and clock > until):
        continue
    last = when
    m = start.search(line)
    if m:
        open_requests[(pid, m.group(2))] = (when, m.group(1)); continue
    m = done.search(line)
    if m and (pid, m.group(1)) in open_requests:
        began, kind = open_requests.pop((pid, m.group(1)))
        took = (when - began).total_seconds(); times[kind].append(took)
        if took >= slow:
            slow_ones.append((began, kind, took, m.group(2)))

print(f'{"request":<18}{"count":>8}{"median ms":>11}{"longest s":>11}')
for kind, t in sorted(times.items(), key=lambda kv: -max(kv[1])):
    print(f'{kind:<18}{len(t):>8}{statistics.median(t) * 1000:>11.1f}{max(t):>11.2f}')
print(f'\nslower than {slow:g} s: {len(slow_ones)}')
for began, kind, took, status in slow_ones[-40:]:
    print(f'  {began:%H:%M:%S.%f}  {kind:<16}{took:8.2f} s  {status}')
never = sorted((began, kind, key) for key, (began, kind) in open_requests.items() if kind not in ('NOTIFY', 'CANCEL'))
print(f'\nnever answered: {len(never)}' + (f' (log ends {last:%H:%M:%S})' if last else ''))
for began, kind, (pid, mid) in never[-40:]:
    print(f'  {began:%H:%M:%S.%f}  {kind:<16}open {(last - began).total_seconds():8.2f} s at the end  pid {pid} mid {mid}')
