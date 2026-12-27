"""Exercise the two request clients without sudo, a desktop or a real phone."""

import io
import json
import os
import socket
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "packages/phone-approval"))
import client
import operations
import pc


class Requests(unittest.TestCase):
    def setUp(self):
        root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.enterContext(
            patch.dict(
                os.environ,
                XDG_RUNTIME_DIR=str(root),
                WAYLAND_DISPLAY="test",
                TIDE_PC_ASKPASS="/test/askpass",
            )
        )
        (root / "tide-island").mkdir()
        self.server = self.enterContext(socket.socket(socket.AF_UNIX))
        self.server.settimeout(1)
        self.server.bind(str(root / "tide-island/activity.sock"))
        self.server.listen()
        self.enterContext(patch("builtins.print"))
        self.enterContext(patch.object(client.time, "sleep"))
        self.unlocked = self.enterContext(
            patch.object(pc.telemetry, "locked", return_value=False)
        )
        self.start = self.enterContext(patch.object(pc.subprocess, "Popen"))
        self.target = root / "system"
        self.target.mkdir()
        lock = root / "flake.lock"
        lock.write_bytes(b"fixture")
        self.enterContext(patch.object(operations, "CURRENT", self.target))
        self.enterContext(patch.object(operations, "HOST_LOCK", lock))
        self.op = operations.Operation(
            "switch",
            "",
            (),
            "old",
            str(self.target),
            str(lock),
            original="old-lock",
            evidence="private",
        )

    def phases(self):
        conn, _ = self.server.accept()
        with conn, conn.makefile() as stream:
            messages = [json.loads(line) for line in stream]
        self.assertNotIn("private", json.dumps(messages))
        self.assertEqual(set(messages[0]), {"op", "channel", "operation", "phase"})
        return [msg["phase"] for msg in messages]

    def test_phone_distinguishes_approval_from_result(self):
        for result, phase in [
            ("complete", "success"),
            ("error", "failure"),
            ("denied", "cancelled"),
            ("expired", "expired"),
        ]:
            with self.subTest(result=result):
                running = result in ("complete", "error")
                states = (
                    ["pending", "running", "running"] if running else ["pending"]
                ) + [result, "end"]
                with patch.object(
                    client,
                    "call",
                    side_effect=[
                        {"ok": True, "phase": state, "message": "private"}
                        for state in states
                    ],
                ):
                    code = client.follow(
                        {"id": "private", "title": "", "details": []}, False, "switch"
                    )
                self.assertEqual(code, int(result != "complete"))
                self.assertEqual(
                    self.phases(),
                    ["waiting"] + (["processing"] if running else []) + [phase],
                )
        self.start.assert_not_called()

    def test_pc_probe_is_fixed_and_never_validates_a_terminal(self):
        with (
            patch.dict(os.environ, TIDE_PC_PROBE="/test/probe"),
            patch.object(pc.subprocess, "run") as run,
        ):
            run.return_value.returncode = 0
            run.return_value.stdout = b"0\n"
            self.assertEqual(pc.verify(), 0)
            self.assertEqual(self.phases(), ["waiting", "success"])
            self.assertEqual(
                run.call_args.args[0],
                [operations.SUDO, "-k", "-A", "--", operations.BIN + "id", "-u"],
            )
            self.assertEqual(run.call_args.kwargs["env"]["SUDO_ASKPASS"], "/test/probe")
            run.return_value.stdout = b"1000\n"
            self.assertEqual(pc.verify(), 1)
            self.assertEqual(self.phases(), ["waiting", "failure"])

    def test_pc_requires_unlocked_session(self):
        for locked in (None, True):
            self.unlocked.return_value = locked
            with self.assertRaises(ValueError):
                pc.authorize(self.op, "a" * 40)
        self.start.assert_not_called()

    def test_pc_only_reports_success_for_verified_activation(self):
        for ready, code, final in [
            (True, 0, "success"),
            (True, 1, "failure"),
            (False, 1, "failure"),
        ]:
            child = self.start.return_value.__enter__.return_value
            child.stdout = io.BytesIO(pc.READY if ready else b"")
            child.stdin = io.BytesIO()
            child.wait.return_value = code
            self.assertEqual(pc.authorize(self.op, "a" * 40), code)
            args, kwargs = self.start.call_args
            self.assertEqual(
                args[0][:6],
                [operations.SUDO, "-k", "-A", "--", str(pc.PROGRAM), "--apply"],
            )
            self.assertEqual(kwargs["env"]["SUDO_ASKPASS"], "/test/askpass")
            self.assertNotIn("private", str(args))
            self.assertEqual(
                self.phases(), ["waiting"] + (["processing"] if ready else []) + [final]
            )

    def test_changed_host_is_not_activated(self):
        with (
            patch.object(pc.os, "geteuid", return_value=0),
            patch.object(pc.sys, "stdin") as stream,
            patch.object(operations, "describe", return_value=self.op),
            patch.object(operations, "apply_switch") as activate,
        ):
            stream.buffer = io.BytesIO(b"evidence\n")
            with self.assertRaises(ValueError):
                pc.apply(self.op.system, self.op.lock, "stale")
            activate.assert_not_called()


if __name__ == "__main__":
    unittest.main()
