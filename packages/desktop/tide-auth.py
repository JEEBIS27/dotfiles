"""Validate sudo on the calling terminal. Tide is only a status display."""
import argparse
import contextlib
import fcntl
import json
import os
from pathlib import Path
import re
import socket
import subprocess
import sys
import time

SUDO = "/run/wrappers/bin/sudo" if Path("/etc/NIXOS").exists() else "/usr/bin/sudo"
RUNTIME = Path(os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}")) / "tide-island"
OPERATIONS = ("validate", "switch", "build", "setup", "sync")
SOURCES = ("terminal", "codex", "claude", "gemini", "antigravity")


def send(connection, data):
    if connection is None:
        return False
    try:
        connection.sendall((json.dumps(data) + "\n").encode())
        return True
    except OSError:
        return False


def connect(info, phase):
    # Neither the broker nor a broken desktop session can delay an OS prompt.
    client = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    client.settimeout(0.15)
    try:
        client.connect(str(RUNTIME / "activity.sock"))
        if send(client, dict(info, op="auth", phase=phase)):
            return client
    except OSError:
        pass
    client.close()
    return None


def cached():
    # sudo's documented read-only, noninteractive check. Never refresh a
    # timestamp from the monitor, including when the terminal is idle.
    try:
        result = subprocess.run([SUDO, "-Nnv"], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                stderr=subprocess.DEVNULL, timeout=2)
        return result.returncode == 0
    except (OSError, subprocess.TimeoutExpired):
        return None


def observe(info, terminal):
    # Stay in the original tty session, but neither read nor write its I/O.
    # One unprivileged observer per tty, even across repeated builds.
    lock = RUNTIME / ("auth-" + info["tty"].replace("/", "-") + ".lock")
    with lock.open("a") as handle:
        try:
            fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return
        client = None
        try:
            while True:
                os.tcgetpgrp(terminal)  # Fails as soon as the terminal goes away.
                valid = cached()
                if not valid:
                    if valid is False:
                        send(client, {"phase": "expired"})
                    return
                if not send(client, {"phase": "cached"}):
                    if client:
                        client.close()
                    client = connect(info, "cached")
                    if not client:
                        return
                time.sleep(20)
        finally:
            if client:
                client.close()


def start_observer(info):
    # No new session: sudo's timestamp is scoped to the current controlling tty.
    with contextlib.suppress(OSError):
        if os.fork() == 0:
            try:
                os.setpgid(0, 0)
                with open(os.devnull, "r+b") as null:
                    for fd in (0, 1, 2):
                        os.dup2(null.fileno(), fd)
                os.closerange(3, os.sysconf("SC_OPEN_MAX"))
                terminal = os.open("/dev/tty", os.O_WRONLY | os.O_NOCTTY)
                observe(info, terminal)
            finally:
                os._exit(0)


def validate(info, popup=False):
    if cached():
        if (RUNTIME / "activity.sock").is_socket():
            start_observer(info)
        return 0
    client = connect(dict(info, popup=True) if popup else info, "waiting")
    try:
        if popup:
            env = dict(os.environ, SUDO_ASKPASS=os.environ["TIDE_ASKPASS"], TIDE_AUTH_TTY=info["tty"])
            result = subprocess.run([SUDO, "-A", "-v"], env=env).returncode
        else:
            result = subprocess.run([SUDO, "-v"]).returncode
        phase = "cancelled" if result < 0 else "success" if result == 0 else "failure"
        send(client, {"phase": phase})
    except KeyboardInterrupt:
        send(client, {"phase": "cancelled"})
        return 130
    finally:
        if client:
            client.close()
    if result == 0 and client:
        start_observer(info)
    return result if result >= 0 else 128 - result


def main():
    parser = argparse.ArgumentParser(prog="tide-auth", description=__doc__)
    parser.add_argument("operation", choices=OPERATIONS, default="validate", nargs="?")
    parser.add_argument("--source", choices=SOURCES, default="terminal")
    parser.add_argument("--revision", default="")
    parser.add_argument("--terminal", action="store_true", help="Keep the sudo prompt on this terminal")
    args = parser.parse_args()
    if args.revision and not re.fullmatch("[0-9a-f]{7,40}", args.revision):
        parser.error("expected a short or full Git revision")
    if not os.isatty(0):
        parser.error("run in an interactive terminal")
    popup = bool(not args.terminal and os.environ.get("TIDE_ASKPASS")
                 and os.environ.get("WAYLAND_DISPLAY") and not os.environ.get("SSH_CONNECTION")
                 and Path("/etc/NIXOS").exists())
    return validate(dict(tty=os.ttyname(0).removeprefix("/dev/"), source=args.source,
                         operation=args.operation, revision=args.revision[:10]), popup=popup)


if __name__ == "__main__":
    sys.exit(main())
