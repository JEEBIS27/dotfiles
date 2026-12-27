"""Exercise socket delivery and verifier refresh without systemd, sudo or FCM."""

import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

PACKAGE = Path(__file__).resolve().parents[1] / "packages/phone-approval"
sys.path.insert(0, str(PACKAGE))
import push_worker


class WorkerTests(unittest.TestCase):
    def test_sender_receives_no_request_or_ticket(self):
        msg = {
            "op": "send",
            "endpoint": "https://fcm.googleapis.com/wp/mock",
            "deadline": 110.9,
        }
        with (
            patch("push_worker.time.clock_gettime", return_value=100),
            patch("push_worker.send", return_value=201) as send,
        ):
            self.assertEqual(
                push_worker.dispatch(None, msg), {"ok": True, "status": 201}
            )
            send.assert_called_once_with(None, msg["endpoint"], 10)
            for extra in ({"op": "switch"}, {"ticket": "secret"}, {"body": "details"}):
                with self.assertRaises(ValueError):
                    push_worker.dispatch(None, {**msg, **extra})
            send.assert_called_once()

    def test_refresh_waits_for_switch_and_poll(self):
        with tempfile.TemporaryDirectory() as folder:
            work = Path(folder)
            (work / "states").write_text(
                "pending\nrunning\nrunning\ncomplete\nfailed-read\ncomplete\ncomplete\ncomplete\n"
            )
            # Executable shell functions replace every external action in the fixture.
            script = """
            sleep() { :; }
            setpriv() {
                read -r phase <states
                tail -n +2 states >next
                mv next states
                test "$phase" != failed-read || return 1
                echo "登録済み $phase"
            }
            export -f sleep setpriv
            exec bash "$1"
            """
            control = work / "systemctl"
            control.write_text(
                "#!" + shutil.which("bash") + "\n"
                'test ! -s states && echo "$@" >result\n'
            )
            control.chmod(0o700)
            subprocess.run(
                ["bash", "-ec", script, "fixture", PACKAGE / "refresh.sh"],
                env={**os.environ, "PATH": folder + os.pathsep + os.environ["PATH"]},
                cwd=folder,
                timeout=5,
                check=True,
            )
            self.assertEqual(
                (work / "result").read_text().strip(),
                "try-restart tide-phone-gate.service",
            )


if __name__ == "__main__":
    unittest.main()
