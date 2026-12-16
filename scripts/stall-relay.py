#!/usr/bin/env python3
"""A TCP relay that can turn its live connections into silent, dead ones.

    scripts/stall-relay.py LISTEN_PORT TARGET_HOST TARGET_PORT

Listens on 127.0.0.1:LISTEN_PORT and forwards every connection to TARGET_HOST:TARGET_PORT.
On SIGUSR1 every connection that exists at that moment is frozen: nothing more is forwarded
in either direction, and both sockets stay open, so neither end sees a close or a reset. That
is what a connection looks like to a program after the Mac has slept and the far end has
forgotten it. Connections accepted after the signal work normally (a later SIGUSR1 freezes
those too). Logs to stderr with timestamps. Standard library only.
"""
import os
import signal
import socket
import sys
import threading
import time

CHUNK = 16384
generation = 0          # raised by each SIGUSR1; a connection older than it is frozen
connections = []        # every Connection made, kept so frozen sockets are never closed
counter = 0


def log(text):
    now = time.time()
    stamp = time.strftime("%H:%M:%S", time.localtime(now)) + ".%03d" % (now % 1 * 1000)
    os.write(2, ("%s %s\n" % (stamp, text)).encode())


class Connection:
    def __init__(self, number, client, server):
        self.number = number
        self.client = client
        self.server = server
        self.born = generation
        self.bytes = {"up": 0, "down": 0}
        self.open = True

    def frozen(self):
        return self.born < generation

    def pump(self, source, sink, direction):
        try:
            while True:
                if self.frozen():
                    return self.park(direction)
                data = source.recv(CHUNK)
                if self.frozen():           # the signal came while waiting: drop, keep open
                    return self.park(direction)
                if not data:
                    break
                sink.sendall(data)
                self.bytes[direction] += len(data)
        except OSError as error:
            if self.frozen():
                return self.park(direction)
            log("#%d %s: %s" % (self.number, direction, error))
        self.close(direction)

    def park(self, direction):
        log("#%d %s: frozen after %d bytes, sockets left open" % (self.number, direction, self.bytes[direction]))

    def close(self, direction):
        if not self.open or self.frozen():
            return
        self.open = False
        log("#%d closed by the %s side (up %d, down %d bytes)" % (
            self.number, "client" if direction == "up" else "server", self.bytes["up"], self.bytes["down"]))
        for sock in (self.client, self.server):
            try:
                sock.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass
            sock.close()


def freeze(_signal, _frame):
    global generation
    live = sum(1 for c in connections if c.open and c.born == generation)
    generation += 1
    log("SIGUSR1: froze %d live connection(s); new connections are forwarded" % live)


def main():
    global counter
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    port, host, target = int(sys.argv[1]), sys.argv[2], int(sys.argv[3])
    signal.signal(signal.SIGUSR1, freeze)
    listener = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    listener.bind(("127.0.0.1", port))
    listener.listen(64)
    log("relay pid %d: 127.0.0.1:%d -> %s:%d" % (os.getpid(), port, host, target))
    while True:
        client, _ = listener.accept()
        try:
            server = socket.create_connection((host, target), timeout=10)
            server.settimeout(None)
        except OSError as error:
            log("could not reach %s:%d: %s" % (host, target, error))
            client.close()
            continue
        counter += 1
        connection = Connection(counter, client, server)
        connections.append(connection)
        log("#%d accepted" % counter)
        threading.Thread(target=connection.pump, args=(client, server, "up"), daemon=True).start()
        threading.Thread(target=connection.pump, args=(server, client, "down"), daemon=True).start()


if __name__ == "__main__":
    main()
