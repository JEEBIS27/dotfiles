"""Read-only, fixed-schema status for the paired phone, running as the desktop user."""

import json
import os
import re
import socket
import subprocess
from collections import Counter
from pathlib import Path

DESKTOP = "/etc/profiles/per-user/jeebis/bin/jeebis-desktop"
PROFILE = Path("/nix/var/nix/profiles/system")
HOST_LOCK = Path("/etc/nixos/flake.lock")
PROC = Path("/proc")
AGENT_PROCESSES = {
    "codex": "Codex",
    "codex-desktop": "Codex",
    "claude": "Claude",
    "claude-code": "Claude",
    "gemini": "Gemini",
    "gemini-cli": "Gemini",
    "antigravity": "Antigravity",
}
NAMES = frozenset(AGENT_PROCESSES.values()) | {"Agent"}
STATES = {"working", "needs", "idle", "error"}


def runtime():
    return Path(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}")


def locked():
    """Keep an unknown state distinct from a confirmed unlocked desktop."""
    env = os.environ.copy()
    env.setdefault("XDG_RUNTIME_DIR", str(runtime()))
    env.setdefault("DBUS_SESSION_BUS_ADDRESS", f"unix:path={runtime()}/bus")
    try:
        result = subprocess.run(
            [DESKTOP, "shell", "tide", "lockStatus"],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            check=True,
            timeout=1.5,
            env=env,
        )
        return {b"true": True, b"false": False}.get(result.stdout.strip())
    except (OSError, subprocess.SubprocessError):
        return None


def broker_agents():
    """An old Tide generation may still own the lock until local sign-in."""
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as sock:
            sock.settimeout(0.35)
            sock.connect(str(runtime() / "tide-island/activity.sock"))
            sock.sendall(b'{"op":"remote-summary"}\n')
            with sock.makefile("rb") as stream:
                line = stream.readline(4097)
        if len(line) > 4096 or not line.endswith(b"\n"):
            return None
        rows = json.loads(line)["agents"]
        if not isinstance(rows, list) or len(rows) > len(NAMES):
            return None
        agents = []
        for row in rows:
            name, state, count = row["name"], row["state"], row["count"]
            if (
                name in NAMES
                and state in STATES
                and type(count) is int
                and 0 < count <= 9999
            ):
                agents.append({"name": name, "state": state, "count": count})
        return agents
    except (OSError, KeyError, ValueError, TypeError, RecursionError):
        return None


def process_summary(include_agents):
    # Never inspect process arguments, environment, task text or window titles.
    providers = Counter()
    state = "idle"
    try:
        for entry in PROC.iterdir():
            if not entry.name.isdecimal():
                continue
            try:
                name = (entry / "comm").read_bytes().strip().decode("ascii").lower()
                if name in {"switch-to-confi", ".switch-to-conf"}:
                    state = "switching"
                elif state == "idle" and name in {
                    "nix-store",
                    "nix-build",
                    "nixos-rebuild",
                    ".nixos-rebuild-",
                }:
                    state = "building"
                if (
                    include_agents
                    and name in AGENT_PROCESSES
                    and entry.stat().st_uid == os.getuid()
                ):
                    providers[AGENT_PROCESSES[name]] += 1
            except (OSError, UnicodeError):
                continue
    except OSError:
        pass
    # A running process is evidence of presence only. Never claim a turn is working.
    return state, [
        {"name": name, "state": "idle", "count": count}
        for name, count in sorted(providers.items())
    ]


def nix_status(state):
    generation, revision = 0, ""
    try:
        match = re.fullmatch(r"system-([0-9]{1,10})-link", PROFILE.readlink().name)
        if match:
            generation = int(match[1])
    except OSError:
        pass
    try:
        if HOST_LOCK.stat().st_size <= 2**20:
            rev = json.loads(HOST_LOCK.read_bytes())["nodes"]["dotfiles"]["locked"][
                "rev"
            ]
            if isinstance(rev, str) and re.fullmatch("[0-9a-f]{40}", rev):
                revision = rev[:7]
    except (OSError, KeyError, ValueError, TypeError, RecursionError):
        pass
    return {"state": state, "generation": generation, "revision": revision}


def snapshot(include_lock=True):
    agents = broker_agents()
    state, fallback = process_summary(agents is None)
    result = {
        "agents": fallback if agents is None else agents,
        "nix": nix_status(state),
    }
    if include_lock:
        result["locked"] = locked()
    return result


if __name__ == "__main__":
    print(json.dumps(snapshot(), separators=(",", ":")))
