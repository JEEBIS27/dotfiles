"""Translate the extension's small, fixed transfer vocabulary to local Tide jobs."""

import contextlib
import json
import os
import secrets
import socket
import struct
import sys
from pathlib import Path

ORIGIN = "chrome-extension://ahchgfdbabhjljohmphbcmmemhekgmke/"
HEADER = struct.Struct("=I")
LIMIT = 512
TITLES = {
    "down": {
        "running": "受信中", "paused": "一時停止中", "complete": "保存完了",
        "failed": "受信が中断されました", "remove": "",
    },
    "up": {
        "running": "送信中", "paused": "一時停止中", "waiting": "応答待ち",
        "complete": "送信完了", "failed": "送信に失敗しました", "remove": "",
    },
}


def event(data, session):
    # The page can supply states and progress only. No free-form text,
    # application identities, URLs, filenames, commands or notification actions.
    if not isinstance(data, dict) or data.keys() != {"kind", "id", "state", "percent"}:
        raise ValueError
    kind, ident, state, percent = (data[k] for k in ("kind", "id", "state", "percent"))
    if type(ident) is not int or not 0 < ident <= 2**31 - 1:
        raise ValueError
    if not isinstance(kind, str) or not isinstance(state, str) or state not in TITLES.get(kind, {}):
        raise ValueError
    if percent is not None and (type(percent) is not int or not 0 <= percent <= 100):
        raise ValueError
    result = {
        "id": f"browser:{session}:{kind}:{ident}",
        "app": "Helium", "desktop": "helium", "category": "transfer",
        "op": "working", "title": TITLES[kind][state],
    }
    if state == "remove":
        result["op"] = "remove"
    elif state in ("failed", "complete"):
        result.update(op="done", failed=state == "failed")
    elif state == "running" and percent is not None:
        # Receiving the last byte is distinct from a successful save or response.
        result.update(op="progress", value=min(percent, 99))
    return result


def submit(path, msg):
    try:
        with socket.socket(socket.AF_UNIX) as sock:
            sock.settimeout(0.8)
            sock.connect(str(path))
            sock.sendall((json.dumps(msg) + "\n").encode())
            with sock.makefile("rb") as reader:
                result = json.loads(reader.readline(256))
                return isinstance(result, dict) and result.get("ok") is True
    except (OSError, ValueError):
        return False


def serve(reader, writer, path):
    session = secrets.token_hex(6)
    live = set()
    try:
        while header := reader.read(HEADER.size):
            if len(header) != HEADER.size:
                break
            size, = HEADER.unpack(header)
            if not 0 < size <= LIMIT:
                break
            payload = reader.read(size)
            if len(payload) != size:
                break
            try:
                msg = event(json.loads(payload), session)
                key = msg["id"]
                if key not in live and len(live) >= 128:
                    raise ValueError
                ok = submit(path, msg)
                if ok:
                    if msg["op"] in ("remove", "done"):
                        live.discard(key)
                    else:
                        live.add(key)
            except (ValueError, RecursionError):
                ok = False
            reply = json.dumps({"ok": ok}).encode()
            writer.write(HEADER.pack(len(reply)) + reply)
            writer.flush()
    finally:
        for key in live:
            if not submit(path, {"id": key, "op": "remove"}):
                break


def main():
    if sys.argv[1:2] != [ORIGIN]:
        return 1
    runtime = Path(os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}"))
    with contextlib.suppress(BrokenPipeError):
        serve(sys.stdin.buffer, sys.stdout.buffer, runtime / "tide-island" / "activity.sock")
    return 0


if __name__ == "__main__":
    sys.exit(main())
