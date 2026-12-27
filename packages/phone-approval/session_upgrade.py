"""One-time user-session migration, started only for a known legacy locker."""

import argparse
import re
import subprocess
import time

import telemetry

BIN = "/run/current-system/sw/bin/"
UNIT = "tide-island.service"


def output(*args):
    return subprocess.check_output(
        args, stdin=subprocess.DEVNULL, stderr=subprocess.DEVNULL, text=True, timeout=4
    ).strip()


def check(pid, session, target):
    def field(name):
        return output(BIN + "systemctl", "--user", "show", UNIT, "-p", name, "--value")

    if field("MainPID") != pid or "path=" + target + "/bin/tide-island ;" not in field(
        "ExecStart"
    ):
        return "changed"
    if (
        output(BIN + "loginctl", "show-session", session, "-p", "LockedHint", "--value")
        != "no"
    ):
        return "wait"
    if (
        output(BIN + "loginctl", "show-session", session, "-p", "Active", "--value")
        != "yes"
    ):
        return "wait"
    if telemetry.locked() is not False:
        return "wait"
    # The screen may be open under a short mobile grant. Preserve its
    # original locker and its independent expiry watchdog for the whole lease.
    if output(
        BIN + "systemctl",
        "--user",
        "list-units",
        "--all",
        "--no-legend",
        "--plain",
        "tide-remote-relock-*.timer",
    ):
        return "wait"
    return "ready"


def run(pid, session, target):
    if not (
        pid.isdecimal()
        and int(pid) > 1
        and session.isalnum()
        and re.fullmatch(r"/nix/store/[0-9a-z]{32}-tide-island-[0-9.]+", target)
    ):
        raise ValueError()
    stable = 0
    while True:
        try:
            state = check(pid, session, target)
        except (subprocess.SubprocessError, OSError, ValueError):
            state = "wait"
        if state == "changed":
            return
        stable = stable + 1 if state == "ready" else 0
        if stable >= 3:
            # The authorized migration must never restart a different session.
            if check(pid, session, target) == "ready":
                subprocess.run(
                    [BIN + "systemctl", "--user", "try-restart", UNIT],
                    check=True,
                    timeout=35,
                )
                return
            stable = 0
        time.sleep(3)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    for field in ("pid", "session", "target"):
        parser.add_argument(field)
    args = parser.parse_args()
    run(args.pid, args.session, args.target)
