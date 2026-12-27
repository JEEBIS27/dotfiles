"""Low-privilege status relay, also supporting a legacy Tide that can only lock."""

import subprocess
import time

import telemetry
from phone_rpc import call


def main():
    while True:
        try:
            state = telemetry.snapshot()
            result = call(
                {"op": "telemetry", "data": state}, require_root=True, timeout=3
            )
            if (
                result.get("ok")
                and result.get("command") == {"action": "lock"}
                and state["locked"] is False
            ):
                subprocess.run(
                    [telemetry.DESKTOP, "lock"],
                    timeout=12,
                    stdin=subprocess.DEVNULL,
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    check=False,
                )
        except (OSError, ValueError, TypeError, subprocess.SubprocessError):
            pass
        time.sleep(3)


if __name__ == "__main__":
    main()
