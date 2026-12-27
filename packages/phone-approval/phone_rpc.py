"""Single-message Unix socket transport. No credentials on the command line."""

import json
import socket
import struct

SOCKET = "/run/tide-phone/control.sock"
LIMIT = 65536


def read(sock):
    with sock.makefile("rb") as stream:
        buf = stream.readline(LIMIT + 1)
    if not buf.endswith(b"\n") or len(buf) > LIMIT:
        raise ValueError("invalid message")
    payload = json.loads(buf)
    if not isinstance(payload, dict):
        raise TypeError("invalid message")
    return payload


def write(sock, data):
    buf = (
        json.dumps(
            data, ensure_ascii=False, separators=(",", ":"), allow_nan=False
        ).encode()
        + b"\n"
    )
    if len(buf) > LIMIT:
        raise ValueError("invalid message")
    sock.sendall(buf)


def call(data, *, path=SOCKET, timeout=12, require_root=False):
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as sock:
        sock.settimeout(timeout)
        sock.connect(path)
        if require_root:
            _, uid, _ = struct.unpack(
                "3i", sock.getsockopt(socket.SOL_SOCKET, socket.SO_PEERCRED, 12)
            )
            if uid != 0:
                raise PermissionError()
        write(sock, data)
        return read(sock)
