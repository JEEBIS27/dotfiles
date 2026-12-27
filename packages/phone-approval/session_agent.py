"""Private stdin/stdout for one Tide locker. There is no desktop unlock IPC method."""

import json
import math
import secrets
import subprocess
import sys
import time

from phone_rpc import call

SYSTEMD = "/run/current-system/sw/bin/"
DESKTOP = "/etc/profiles/per-user/jeebis/bin/jeebis-desktop"


def stamp():
    return time.clock_gettime(time.CLOCK_BOOTTIME)


def watchdog(seconds):
    # A separate timer survives a shell crash or a disconnected phone. Refuse
    # the unlock if its fallback could not be installed first.
    unit = "tide-remote-relock-" + secrets.token_hex(12)
    subprocess.run(
        [
            SYSTEMD + "systemd-run",
            "--user",
            "--quiet",
            "--collect",
            "--description=Jeebis Remote deadline lock",
            "--unit=" + unit,
            "--on-active=" + str(seconds) + "s",
            "--timer-property=AccuracySec=1s",
            DESKTOP,
            "lock",
        ],
        check=True,
        timeout=2,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    return unit


def disarm(unit):
    subprocess.run(
        [SYSTEMD + "systemctl", "--user", "stop", unit + ".timer"],
        check=False,
        timeout=2,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )


class Session:
    def __init__(self):
        self.version = None
        self.epoch = ""
        self.deadline = 0
        self.timer = ""

    def update(self, state):
        if state["version"] != self.version:
            self.version = state["version"]
            self.epoch = secrets.token_hex(16)
            if state["locked"] and self.timer:
                self.deadline = 0
                disarm(self.timer)
                self.timer = ""
        reply = {"version": self.version, "sample": state["sample"], "waiting": False}
        if self.deadline and stamp() >= self.deadline and not state["locked"]:
            return {**reply, "action": "lock", "source": "boottime"}
        observation = {
            "epoch": self.epoch,
            "locked": state["locked"],
            "awake": state["awake"],
            "awakeSeconds": state["awakeSeconds"],
            "remaining": max(0, math.ceil(self.deadline - stamp())),
        }
        result = call(
            {"op": "screen", "data": observation}, timeout=2, require_root=True
        )
        if not result.get("ok"):
            return reply
        reply["waiting"] = result.get("waiting") is True
        command = result.get("command")
        if (
            not command
            or command["epoch"] != self.epoch
            or stamp() >= command["expires"]
        ):
            return reply
        action, minutes = command["action"], command["minutes"]
        if action == "unlock":
            if not state["locked"] or minutes not in (5, 15, 30) or self.timer:
                return reply
            # Preparation time counts against the grant. Never pay it back to
            # the client, even if installing the watchdog is slow.
            deadline = stamp() + minutes * 60
            self.timer = watchdog(minutes * 60)
            armed = stamp()
            if armed >= command["expires"] or armed >= deadline:
                disarm(self.timer)
                self.timer = ""
                return reply
            self.deadline = deadline
            reply["relockMs"] = int((deadline - armed) * 1000)
        elif action == "awake":
            if minutes not in (0, 30, 60, -1):
                return reply
        elif action == "lock":
            reply["source"] = "phone"
        else:
            return reply
        return {
            **reply,
            "action": action,
            "minutes": minutes,
            "validMs": max(0, int((command["expires"] - stamp()) * 1000)),
        }


def main():
    session = Session()
    for line in sys.stdin:
        try:
            state = json.loads(line)
            response = session.update(state)
        except (OSError, ValueError, TypeError, KeyError, subprocess.SubprocessError):
            response = {"waiting": False}
        print(json.dumps(response), flush=True)


if __name__ == "__main__":
    main()
