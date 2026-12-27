"""Socket-activated Web Push worker. Only the local broker can ask it to send."""

import contextlib
import os
import socket
import struct
import threading
import time
from pathlib import Path

from phone_rpc import read, write
from push_sender import load_key, public_key, send

KEY = Path("/var/lib/tide-phone-push/vapid.der")


def dispatch(key, msg):
    if msg == {"op": "public"}:
        return {"ok": True, "publicKey": public_key(key)}
    if msg["op"] != "send" or set(msg) != {"op", "endpoint", "deadline"}:
        raise ValueError()
    remaining = int(msg["deadline"] - time.clock_gettime(time.CLOCK_BOOTTIME))
    return {"ok": True, "status": send(key, msg["endpoint"], remaining)}


def main():
    if (
        os.geteuid() == 0
        or os.environ.get("LISTEN_FDS") != "1"
        or os.environ.get("LISTEN_PID") != str(os.getpid())
    ):
        raise PermissionError()
    key = load_key(KEY)
    with socket.socket(fileno=3) as listener:
        if listener.family != socket.AF_UNIX or listener.type != socket.SOCK_STREAM:
            raise ValueError()

        def serve():
            while True:
                conn, _ = listener.accept()
                with conn, contextlib.suppress(OSError):
                    conn.settimeout(3)
                    _, uid, _ = struct.unpack(
                        "3i", conn.getsockopt(socket.SOL_SOCKET, socket.SO_PEERCRED, 12)
                    )
                    if uid != 0:
                        continue
                    try:
                        reply = dispatch(key, read(conn))
                    except (OSError, ValueError, KeyError, TypeError, OverflowError):
                        reply = {"ok": False}
                    write(conn, reply)

        # Slow delivery must never prevent a browser from reading its settings.
        threading.Thread(target=serve, daemon=True).start()
        serve()


if __name__ == "__main__":
    main()
