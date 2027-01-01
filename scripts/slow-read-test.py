#!/usr/bin/env python3
"""How long macOS waits for a read from an SMB share, and whether "still working" makes it wait longer.

  scripts/slow-read-test.py [--delay 90] [--pending SECONDS]

A private Samba share, set up as the app's, behind a relay that keeps back the first answer to a READ
for --delay seconds. macOS gives up on a request after 120 s of being awake (SMB_SEND_WAIT_TIMO in
Apple's SMBClient, smb_iod.c) and starts that count again at a STATUS_PENDING. With --pending the relay
sends one every so many seconds, as SMB2 allows, and marks the answer as the one that belongs to it. Prints how long the read took, its error if any, and whether the data is right. On 2026-12-28 five
such reads failed while the Mac slept ("READ failed with an error of 60"), and macOS mounted the
backup disk in an older state. Touches only a share and folders of its own. Not to be run during a backup.
"""
import argparse, fcntl, getpass, os, secrets, shutil, socket, struct, subprocess, sys, tempfile, threading, time

p = argparse.ArgumentParser()
p.add_argument("--delay", type=float, default=90)
p.add_argument("--pending", type=float, default=0)
p.add_argument("--port", type=int, default=4655)
o = p.parse_args()
if "Running = 1" in subprocess.run(["tmutil", "status"], capture_output=True, text=True).stdout:
    sys.exit("A backup is running.")
user, account, password = getpass.getuser(), f"hd{o.port}", secrets.token_hex(12)
d = tempfile.mkdtemp(prefix="hds", dir="/tmp")
share, mnt = f"{d}/share", f"{d}/mnt"
for name in ("private", "state", "lock", "pid", "cache", "rpc", "mnt", "share"):
    os.mkdir(f"{d}/{name}", 0o700)
open(f"{d}/usermap", "w").write(f"{user} = {account}\n")
open(f"{d}/smb.conf", "w").write(f"""[global]
  smb ports = {o.port + 1}
  bind interfaces only = yes
  interfaces = lo0
  hosts allow = 127.0.0.1 ::1
  hosts deny = ALL
  private dir = {d}/private
  state directory = {d}/state
  lock directory = {d}/lock
  pid directory = {d}/pid
  cache directory = {d}/cache
  ncalrpc dir = {d}/rpc
  log file = {d}/log
  security = user
  username map = {d}/usermap
  map to guest = never
  server role = standalone server
  server min protocol = SMB3
  smb2 max credits = 128
  smb2 max write = 1048576
  vfs objects = catia fruit streams_xattr
  fruit:metadata = stream
  fruit:aapl = yes
  ea support = yes
  disable spoolss = yes
  load printers = no
[{account}]
  path = {share}
  read only = no
  valid users = {user}
  force user = {user}
  fruit:time machine = yes
""")
content = os.urandom(1 << 20)
open(f"{share}/file", "wb").write(content)
armed = threading.Event()
start = time.time()
def say(*x): print(f"{time.time() - start:7.1f}", *x, flush=True)

def take(s, n):
    b = b""
    while len(b) < n:
        more = s.recv(n - len(b))
        if not more: raise EOFError
        b += more
    return b

def requests(client, server):
    try:
        while True:
            b = client.recv(1 << 20)
            if not b: break
            server.sendall(b)
    except OSError: pass
    for s in (client, server):
        try: s.shutdown(socket.SHUT_RDWR)
        except OSError: pass

def answers(server, client):
    lock = threading.Lock()
    def late(m):
        head = bytearray(m[:64])
        number, = struct.unpack_from("<Q", head, 24)
        say(f"read {number} kept back; signed: {bool(head[16] & 8)}")
        due = time.time() + o.delay
        if o.pending:
            note = bytearray(head)
            struct.pack_into("<I", note, 8, 0x103)          # STATUS_PENDING
            struct.pack_into("<H", note, 14, 0)             # credits come with the answer
            struct.pack_into("<I", note, 16, 1 | 2)         # an answer, async
            struct.pack_into("<I", note, 20, 0)
            struct.pack_into("<Q", note, 32, number + 1)    # async id
            note[48:64] = bytes(16)
            body = bytes(note) + struct.pack("<HBBIB", 9, 0, 0, 0, 0)
            while due - time.time() > o.pending:
                time.sleep(o.pending)
                with lock: client.sendall(struct.pack(">I", len(body)) + body)
                say("told the Mac that it takes longer")
            struct.pack_into("<I", head, 16, struct.unpack_from("<I", head, 16)[0] | 2)
            struct.pack_into("<Q", head, 32, number + 1)
        time.sleep(max(0, due - time.time()))
        try:
            with lock: client.sendall(struct.pack(">I", len(m)) + bytes(head) + m[64:])
            say(f"read {number} answered")
        except OSError as e: say(f"read {number}: connection gone ({e})")
    try:
        while True:
            m = take(server, struct.unpack(">I", take(server, 4))[0])
            if armed.is_set() and m[:4] == b"\xfeSMB" and m[12:14] == b"\x08\0":
                armed.clear()
                threading.Thread(target=late, args=(m,), daemon=True).start()
                continue
            with lock: client.sendall(struct.pack(">I", len(m)) + m)
    except (OSError, EOFError): pass
    for s in (client, server):
        try: s.shutdown(socket.SHUT_RDWR)
        except OSError: pass

def relay():
    while True:
        client, _ = listener.accept()
        server = socket.create_connection(("127.0.0.1", o.port + 1))
        say("connection")
        threading.Thread(target=requests, args=(client, server), daemon=True).start()
        threading.Thread(target=answers, args=(server, client), daemon=True).start()

smbd = None
ok = False
try:
    subprocess.run(["/opt/homebrew/bin/pdbedit", "-s", f"{d}/smb.conf", "-a", "-t", "-u", user],
                   input=f"{password}\n{password}\n", text=True, check=True, capture_output=True)
    smbd = subprocess.Popen(["/opt/homebrew/sbin/samba-dot-org-smbd", "-s", f"{d}/smb.conf", "-F", "--no-process-group", "-l", d],
                            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    listener = socket.create_server(("127.0.0.1", o.port))
    time.sleep(3)
    threading.Thread(target=relay, daemon=True).start()
    subprocess.run(["/sbin/mount_smbfs", "-o", "nobrowse", f"//{account}:{password}@127.0.0.1:{o.port}/{account}", mnt], check=True)
    f = os.open(f"{mnt}/file", os.O_RDONLY)
    fcntl.fcntl(f, fcntl.F_NOCACHE, 1)
    armed.set()
    began = time.time()
    try:
        got = b""
        while len(got) < len(content):
            more = os.pread(f, 65536, len(got))
            if not more: break
            got += more
        ok = got == content
        say(f"read done after {time.time() - began:.1f} s, data {'right' if ok else 'WRONG'}")
    except OSError as e:
        say(f"read FAILED after {time.time() - began:.1f} s: {e}")
    os.close(f)
finally:
    subprocess.run(["/sbin/umount", "-f", mnt], capture_output=True)
    if smbd: smbd.terminate(); smbd.wait(10)
    if not os.path.ismount(mnt): shutil.rmtree(d, ignore_errors=True)
sys.exit(0 if ok else 1)
