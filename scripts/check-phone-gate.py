"""Exercise the authorization boundary in memory, without privileged operations."""

import runpy
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import Mock, patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "packages/phone-approval"))
import gate
import operations

Authenticator = runpy.run_path(str(ROOT / "scripts/check-phone-passkeys.py"))[
    "TestAuthenticator"
]


class GateChecks(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.path = Path(folder.name) / "record"
        self.invoke = Mock(return_value="ok")
        self.peer = self.enterContext(patch("gate.peers.resolve", return_value="test-phone"))
        self.g = gate.Gate(self.path, "https://tide.example.ts.net", self.invoke)
        self.auth = Authenticator(self.g.keys)
        self.pending = self.g.dispatch("root", {"op": "register"})
        self.ticket = self.pending["url"].split("#")[1]
        self.ask("options")
        self.cookie = self.ask(
            "finish", credential=self.auth.response(self.g.challenge, create=True)
        )["cookie"]
        self.assertEqual(self.path.stat().st_mode & 0o777, 0o600)
        self.ticket = self.cookie

    def ask(self, route, **data):
        return self.g.dispatch(
            "web",
            {
                "op": "web",
                "route": route,
                "origin": self.g.origin,
                "ticket": self.ticket,
                "data": {"id": self.pending["id"], **data},
            },
        )

    def start(self):
        self.pending = self.g.dispatch("desktop", {"op": "request", "kind": "verify"})
        self.assertTrue(self.pending["ok"])

    def test_verified_device_is_pinned_even_for_static_requests(self):
        self.assertEqual(self.g.record["node"], "test-phone")
        self.assertTrue(self.g.dispatch("web", {"op": "peer"})["ok"])
        self.peer.return_value = "different-phone"
        with self.assertRaises(ValueError):
            self.g.dispatch("web", {"op": "peer"})
        with self.assertRaises(ValueError):
            self.ask("status")
        self.invoke.assert_not_called()

    def test_legacy_pin_requires_verified_assertion(self):
        del self.g.record["node"]
        self.start()
        self.ask("options")
        self.peer.assert_called_with(None, unique=True)
        self.assertNotIn("node", self.g.record)
        credential = self.auth.response(self.g.challenge)
        self.peer.return_value = "other-node"
        with self.assertRaises(ValueError):
            self.ask("finish", credential=credential)
        self.assertNotIn("node", self.g.record)
        self.peer.return_value = "test-phone"
        self.ask("finish", credential=credential)
        self.assertEqual(self.g.record["node"], "test-phone")

    def test_notification_settings_need_current_browser(self):
        endpoint = "https://fcm.googleapis.com/wp/test_123"
        with patch("gate.call", return_value={"ok": True, "publicKey": "key"}):
            msg = {
                "op": "web",
                "route": "push",
                "origin": self.g.origin,
                "ticket": self.cookie,
                "data": {},
            }
            self.assertEqual(
                self.g.dispatch("web", msg)["body"],
                {"enabled": False, "publicKey": "key"},
            )
            for value in (
                "http://localhost",
                "https://other.invalid/wp/unsafe",
                False,
                {},
            ):
                with self.assertRaises(ValueError):
                    self.g.dispatch("web", {**msg, "data": {"endpoint": value}})
            settings = {**msg, "data": {"endpoint": endpoint}}
            self.assertEqual(
                self.g.dispatch("web", settings)["body"], {"enabled": True}
            )
            self.assertEqual(
                self.g.dispatch("web", msg)["body"],
                {"enabled": True, "publicKey": "key"},
            )
            self.assertNotIn(
                endpoint, str(self.g.dispatch("desktop", {"op": "status"}))
            )
            self.assertEqual(
                self.g.dispatch("web", {**msg, "data": {"endpoint": None}})["body"],
                {"enabled": False},
            )
            self.start()
            with self.assertRaises(ValueError):
                self.g.dispatch("web", {**settings, "ticket": self.g.ticket})
            self.assertFalse(self.g.notifications_enabled())
            with (
                patch("gate.time.time", return_value=self.g.record["until"] + 1),
                self.assertRaises(ValueError),
            ):
                self.g.dispatch("web", settings)
        self.invoke.assert_not_called()

    def test_delivery_is_optional_and_does_not_authorize(self):
        endpoint = "https://fcm.googleapis.com/wp/test_123"
        for result, enabled in ((201, True), (503, True), (0, True), (410, False)):
            self.g.store({**self.g.record, "endpoint": endpoint})
            with patch("gate.threading.Thread") as thread, patch("gate.call") as send:
                if result:
                    send.return_value = {"ok": True, "status": result}
                else:
                    send.side_effect = OSError()
                self.start()
                thread.return_value.start.assert_called_once()
                self.g.notify(self.g.ident)
                self.assertEqual(
                    send.call_args.args[0],
                    {"op": "send", "endpoint": endpoint, "deadline": self.g.deadline},
                )
                self.assertEqual(send.call_args.kwargs["path"], gate.PUSH_SOCKET)
                self.assertEqual(self.g.notifications_enabled(), enabled)
                self.assertEqual(self.g.phase, "pending")
                self.ask("deny")
                self.g.notify(self.g.ident)
                send.assert_called_once()
        self.invoke.assert_not_called()

    def test_delivery_disabled_or_expired(self):
        with patch("gate.threading.Thread") as thread:
            self.start()
            self.ask("deny")
            self.g.store(
                {
                    **self.g.record,
                    "endpoint": "https://fcm.googleapis.com/wp/demo",
                    "until": 0,
                }
            )
            self.start()
            thread.assert_not_called()
        self.invoke.assert_not_called()

    def test_qr_cookie_renewal_drops_previous_subscription(self):
        self.start()
        self.g.store(
            {**self.g.record, "endpoint": "https://fcm.googleapis.com/wp/demo"}
        )
        self.ticket = self.g.ticket
        self.ask("options")
        response = self.ask("finish", credential=self.auth.response(self.g.challenge))
        self.assertNotEqual(response["cookie"], self.cookie)
        self.assertFalse(self.g.notifications_enabled())
        self.assertNotIn("endpoint", self.g.record)

    def test_role_separation(self):
        for role in ("web", "desktop"):
            for op in ("register", "revoke"):
                with self.assertRaises(ValueError):
                    self.g.dispatch(role, {"op": op})
        with self.assertRaises(ValueError):
            self.g.dispatch("web", {"op": "request", "kind": "verify"})
        for kind in ("exec", "shell", "switch", "validate"):
            with self.assertRaises(ValueError):
                self.g.dispatch(
                    "desktop", {"op": "request", "kind": kind, "system": "/tmp/example"}
                )
        self.invoke.assert_not_called()

    def test_expiry_and_revocation(self):
        self.start()
        self.ask("options")
        credential = self.auth.response(self.g.challenge)
        with (
            patch.object(gate, "stamp", return_value=self.g.deadline + 10),
            self.assertRaises(ValueError),
        ):
            self.ask("finish", credential=credential)
        self.assertEqual(self.g.phase, "expired")
        self.assertTrue(self.g.dispatch("root", {"op": "revoke"})["ok"])
        self.assertFalse(self.path.exists())
        with self.assertRaises(ValueError):
            self.ask("status")
        self.invoke.assert_not_called()

    def test_refuse_swapped_or_cancelled_request(self):
        self.start()
        self.ask("options")
        first = self.g.challenge
        signature = self.auth.response(first)
        self.assertFalse(
            self.g.dispatch("desktop", {"op": "request", "kind": "verify"})["ok"]
        )
        self.ask("deny")
        self.start()
        self.ask("options")
        self.assertNotEqual(first, self.g.challenge)
        with self.assertRaises(ValueError):
            self.ask("finish", credential=signature)
        self.invoke.assert_not_called()

    def test_allowlisted_execution_only(self):
        op = operations.describe("verify")
        with (
            patch("operations.os.geteuid", return_value=0),
            patch("operations.subprocess.run") as run,
        ):
            run.return_value.stdout = b"0\n"
            operations.execute(op)
            self.assertEqual(
                run.call_args.args[0],
                [operations.SUDO, "-n", "--", operations.BIN + "id", "-u"],
            )
            with patch("operations.CURRENT", self.path), self.assertRaises(ValueError):
                operations.execute(op)
            run.assert_called_once()

    def test_switch_error_is_fixed_and_only_for_current_request(self):
        target = operations.Operation("switch", "Switch", (), "private")
        self.g.begin(target)
        self.invoke.side_effect = operations.SwitchFailure(
            operations.provenance.FETCH_FAILED
        )
        self.g.run(target)
        status = self.g.dispatch("desktop", {"op": "status"})
        poll = self.g.dispatch("desktop", {"op": "poll", "id": self.g.ident})
        dashboard = self.g.web(
            {
                "origin": self.g.origin,
                "ticket": self.ticket,
                "route": "remote",
                "data": {},
            },
            "test-phone",
        )["body"]["nix"]
        self.assertEqual(dashboard["state"], "error")
        self.assertIn("通信", dashboard["message"])
        for response in (status, poll, dashboard):
            self.assertEqual(response["message"], dashboard["message"])
            self.assertNotIn("private", str(response))
        self.start()
        self.assertNotIn("message", self.g.dispatch("desktop", {"op": "status"}))
        self.invoke.assert_called_once_with(target)

    def test_other_exceptions_never_expose_details(self):
        target = operations.Operation("switch", "Switch", (), "private")
        self.g.begin(target)
        self.invoke.side_effect = OSError("private")
        self.g.run(target)
        status = self.g.dispatch("desktop", {"op": "status"})
        self.assertEqual(status["phase"], "error")
        self.assertNotIn("private", status["message"])


if __name__ == "__main__":
    unittest.main()
