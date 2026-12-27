#!/usr/bin/env python3
"""Drive a private Chromium through the real loopback handler, broker and WebAuthn verifier."""

import socket
import subprocess
import sys
import tempfile
import threading
import unittest
from pathlib import Path
from unittest.mock import patch

PACKAGE = Path(__file__).resolve().parents[1] / "packages/phone-approval"
sys.path.insert(0, str(PACKAGE))
import gate
import operations
import web


class PhoneApproval(unittest.TestCase):
    def test_virtual_phone(self):
        with tempfile.TemporaryDirectory() as temp, socket.create_server(("127.0.0.1", 0)) as listener:
            root = Path(temp)
            origin = f"http://localhost:{listener.getsockname()[1]}"
            invoked = []
            pending = []
            finished = threading.Event()

            def fake_runner(operation):
                invoked.append(operation)
                finished.set()
                return "テスト完了"

            service = gate.Gate(root / "record.json", origin, runner=fake_runner)
            self.assertIs(service.runner, fake_runner)
            pairing = service.dispatch("root", {"op": "register"})
            self.assertTrue(pairing["ok"])

            # Simulate the trusted Tide channel entirely in memory. The actual
            # WebAuthn ceremony, HTTP routing and request binding run unmodified.
            delivered = []
            outcomes = []
            stop = threading.Event()

            def desktop():
                state = {"epoch": "a" * 32, "locked": True, "awake": 0, "awakeSeconds": 0, "remaining": 0}
                while not stop.is_set():
                    service.dispatch("monitor", {"op": "telemetry", "data": {
                        "locked": state["locked"], "agents": [],
                        "nix": {"state": "idle", "generation": 39, "revision": "f1606cf"},
                    }})
                    response = service.dispatch("session", {"op": "screen", "data": state}, peer=123)
                    command = response["command"]
                    if command:
                        delivered.append(command)
                        if command["action"] == "unlock":
                            state.update(epoch="b" * 32, locked=False, remaining=300)
                        elif command["action"] == "awake":
                            state.update(awake=30, awakeSeconds=1800)
                        elif command["action"] == "lock":
                            state.update(epoch="c" * 32, locked=True, remaining=0)
                    stop.wait(0.04)

            simulator = threading.Thread(target=desktop, daemon=True)

            def rpc(message):
                if message["route"] == "push":
                    return {"ok": False}  # No notification socket in this test.
                if message["route"] == "remote" and message["data"]:
                    outcomes.append((service.phase, service.result))
                result = service.dispatch("web", message)
                # Simulate a new local request after enrollment and one more
                # after denial. Neither artificial request can run sudo.
                if "cookie" in result or message["route"] == "deny":
                    response = service.dispatch("desktop", {"op": "request", "kind": "verify"})
                    if not response.get("ok"):
                        raise ValueError("Fixture could not submit an operation")
                    pending.append(service.operation)
                return result

            server = threading.Thread(target=web.serve, args=(listener, rpc, PACKAGE / "static"), daemon=True)
            # The verify description only needs a current configuration path.
            # Point that path at the test directory rather than the live host.
            with patch.object(operations, "CURRENT", root), patch("gate.peers.resolve", return_value="test-phone"):
                simulator.start()
                server.start()
                try:
                    subprocess.run(
                        ["node", Path(__file__).with_suffix(".cjs")],
                        input=pairing["url"],
                        text=True,
                        check=True,
                        timeout=90,
                    )
                finally:
                    stop.set()
                    simulator.join(timeout=2)
                    listener.shutdown(socket.SHUT_RDWR)
                    server.join(timeout=3)
            self.assertFalse(server.is_alive())
            self.assertTrue(finished.wait(2))
            self.assertEqual(len(pending), 2)
            self.assertEqual(len(invoked), 1)
            self.assertIs(invoked[0], pending[1])
            self.assertTrue(service.record["credential"]["origin"] == origin)
            self.assertFalse(simulator.is_alive())
            self.assertEqual(outcomes[0], ("complete", "テスト完了"))
            self.assertEqual([phase for phase, _ in outcomes], ["complete"] * 3)
            self.assertEqual(service.phase, "complete")
            self.assertEqual([(cmd["action"], cmd["minutes"], cmd["epoch"]) for cmd in delivered], [
                ("unlock", 5, "a" * 32), ("awake", 30, "b" * 32), ("lock", 0, "b" * 32)
            ])


if __name__ == "__main__":
    unittest.main()
