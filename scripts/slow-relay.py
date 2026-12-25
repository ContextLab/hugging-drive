#!/usr/bin/env python3
"""A TCP relay with one small budget of bytes a second for all connections, both ways together.

    scripts/slow-relay.py LISTEN_PORT TARGET_PORT

Listens on 127.0.0.1:LISTEN_PORT, forwards to 127.0.0.1:TARGET_PORT. Every connection that has
data takes its turn for 4 KB pieces, so eight uploads leave a download about a ninth of the rate,
as on the VPN under load on 2026-12-24. The rate (bytes a second, 0 = no limit) is read from
standard input, one number a line, and can change at any time. Standard library only.
"""
import queue
import socket
import sys
import threading
import time

PIECE = 4096
turns = queue.Queue()       # connections waiting to send one piece; first come, first served
rate = [0]


def pace():
    while True:
        turn = turns.get()
        if rate[0]:
            time.sleep(PIECE / rate[0])
        turn.set()


def pump(source, target):
    turn = threading.Event()
    try:
        while data := source.recv(PIECE):
            if rate[0]:
                turn.clear()
                turns.put(turn)
                turn.wait()
            target.sendall(data)
    except OSError:
        pass
    for s in (source, target):
        try:
            s.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass


def accept(server, port):
    while True:
        a, _ = server.accept()
        b = socket.create_connection(("127.0.0.1", port))
        # Set on the connection itself, or macOS grows it: 400 KB of each cancelled upload then
        # still went through the relay's budget after its sender was gone.
        for x in (a, b):
            x.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 16384)
        for x, y in ((a, b), (b, a)):
            threading.Thread(target=pump, args=(x, y), daemon=True).start()


server = socket.socket()
server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
server.bind(("127.0.0.1", int(sys.argv[1])))
server.listen(64)
threading.Thread(target=pace, daemon=True).start()
threading.Thread(target=accept, args=(server, int(sys.argv[2])), daemon=True).start()
for line in sys.stdin:
    rate[0] = int(line)
