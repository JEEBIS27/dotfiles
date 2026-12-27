"""Single-use WebAuthn grants, screen expiry, role separation and relock guards."""

import runpy
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import Mock, patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "packages/phone-approval"))
import session_agent as bridge
import session_upgrade
from gate import Gate
from remote import Remote

Authenticator = runpy.run_path(str(ROOT / "scripts/check-phone-passkeys.py"))[
    "TestAuthenticator"
]
STATE = {
    "locked": True,
    "epoch": "b" * 32,
    "awake": 0,
    "awakeSeconds": 0,
    "remaining": 0,
}
SUMMARY = {
    "locked": True,
    "agents": [],
    "nix": {"state": "idle", "generation": 39, "revision": "abc1234"},
}


class GrantTests(unittest.TestCase):
    def setUp(self):
        folder = self.enterContext(tempfile.TemporaryDirectory())
        self.runner = Mock()
        self.peer = self.enterContext(patch("gate.peers.resolve", return_value="test-phone"))
        self.g = Gate(
            Path(folder) / "fixture", "https://tide.example.ts.net", self.runner
        )
        self.auth = Authenticator(self.g.keys)
        link = self.g.dispatch("root", {"op": "register"})
        self.ticket = link["url"].split("#")[1]
        self.web("options", id=self.g.ident)
        self.ticket = self.web(
            "finish",
            id=self.g.ident,
            credential=self.auth.response(self.g.challenge, create=True),
        )["cookie"]
        self.g.remote.observe(12, STATE)

    def web(self, route, **data):
        return self.g.dispatch(
            "web",
            {
                "op": "web",
                "origin": self.g.origin,
                "ticket": self.ticket,
                "route": route,
                "data": data,
            },
        )

    def test_auth_is_per_screen_and_cannot_outlive_lock(self):
        pending = self.web("remote", action="unlock", minutes=5)["body"]
        self.assertEqual(pending["seconds"], 30)
        self.web("options", id=pending["id"])
        response = self.auth.response(self.g.challenge)
        self.g.remote.observe(12, {**STATE, "epoch": "c" * 32})
        result = self.web("finish", id=pending["id"], credential=response)
        self.assertEqual(result["body"]["phase"], "expired")
        self.assertEqual(self.g.remote.observe(12, STATE), {})
        self.runner.assert_not_called()

    def test_new_agent_or_timeout_invalidates_grant(self):
        op = self.g.remote.plan("unlock", 5)
        self.g.remote.observe(99, STATE)
        self.assertFalse(self.g.remote.matches(op))
        with patch("remote.now", return_value=op.expires + 1):
            self.g.remote.observe(12, STATE)
            self.assertFalse(self.g.remote.matches(op))
        self.g.remote.expires = 0
        self.assertFalse(self.g.remote.dashboard()["ready"])
        with self.assertRaises(ValueError):
            self.g.remote.plan("unlock", 15)

    def test_strict_allowlist_and_cookie_required(self):
        for kind, duration in (
            ("switch", 0),
            ("verify", 0),
            ("exec", 5),
            ("lock", 5),
            ("unlock", -1),
            ("unlock", True),
            ("unlock", 1),
            ("awake", 200),
            ("unlock", 5.0),
        ):
            with self.assertRaises((ValueError, KeyError)):
                self.web("remote", action=kind, minutes=duration)
        for role in ("web", "desktop", "monitor"):
            with self.assertRaises(ValueError):
                self.g.dispatch(role, {"op": "screen", "data": STATE})
        ticket = self.g.dispatch(
            "desktop", {"op": "request", "kind": "unlock", "minutes": 30}
        )
        self.ticket = ticket["url"].split("#")[1]
        with self.assertRaises(ValueError):
            self.web("remote")
        self.assertEqual(self.web("status")["body"]["kind"], "unlock")
        self.web("deny", id=ticket["id"])
        self.assertEqual(self.g.remote.observe(12, STATE), {})
        self.runner.assert_not_called()

    def test_legacy_monitor_cannot_unlock_or_forward_raw_text(self):
        r = Remote()
        r.report(
            {
                **SUMMARY,
                "title": "secret",
                "nix": {**SUMMARY["nix"], "details": "secret"},
            }
        )
        self.assertNotIn("secret", str(r.dashboard()))
        with self.assertRaises(ValueError):
            r.plan("unlock", 5)
        with self.assertRaises(ValueError):
            r.report(
                {
                    **SUMMARY,
                    "agents": [{"name": "secret", "state": "working", "count": 1}],
                }
            )
        r.report({**SUMMARY, "locked": False})
        self.assertEqual(r.plan("lock", 0).target, ())
        self.assertFalse(r.dashboard()["ready"])

    def test_overlapping_action_is_rejected(self):
        first = self.web("remote", action="awake", minutes=60)["body"]
        with self.assertRaises(ValueError):
            self.web("remote", action="unlock", minutes=5)
        self.assertEqual(first["id"], self.g.ident)
        self.web("deny", id=self.g.ident)
        self.runner.assert_not_called()


class WatchdogTests(unittest.TestCase):
    def setUp(self):
        self.s = bridge.Session()
        self.state = {
            "locked": True,
            "awake": 0,
            "awakeSeconds": 0,
            "version": 2,
            "sample": 10,
        }
        self.call = self.enterContext(patch.object(bridge, "call"))
        self.call.return_value = {"ok": True}
        self.s.update(self.state)
        self.now = bridge.stamp()
        self.call.return_value = {
            "ok": True,
            "command": {
                "action": "unlock",
                "minutes": 5,
                "epoch": self.s.epoch,
                "expires": self.now + 30,
            },
        }
        self.arm = self.enterContext(
            patch.object(bridge, "watchdog", return_value="unit")
        )
        self.stop = self.enterContext(patch.object(bridge, "disarm"))

    def test_fail_closed_if_cannot_arm(self):
        self.arm.side_effect = subprocess.TimeoutExpired("mock", 2)
        with self.assertRaises(subprocess.TimeoutExpired):
            self.s.update(self.state)
        self.assertEqual(self.s.deadline, 0)
        self.assertTrue(self.call.call_args.kwargs["require_root"])

    def test_watchdog_setup_counts_against_grant(self):
        clock = self.enterContext(patch.object(bridge, "stamp", return_value=self.now))

        def slow_start(seconds):
            self.assertEqual(seconds, 300)
            clock.return_value += 1.5
            return "unit"

        self.arm.side_effect = slow_start
        reply = self.s.update(self.state)
        self.assertEqual(reply["relockMs"], 298500)
        self.assertEqual(self.s.deadline, self.now + 300)
        clock.return_value = self.now + 300
        state = {**self.state, "version": 3, "locked": False}
        self.assertEqual(self.s.update(state)["source"], "boottime")

    def test_grant_expiring_while_arming_is_cancelled(self):
        clock = self.enterContext(patch.object(bridge, "stamp", return_value=self.now))

        def late_start(seconds):
            clock.return_value += 31
            return "unit"

        self.arm.side_effect = late_start
        self.assertNotIn("action", self.s.update(self.state))
        self.stop.assert_called_once_with("unit")
        self.assertFalse(self.s.timer)
        self.assertEqual(self.s.deadline, 0)

    def test_phone_lock_has_fixed_audit_source(self):
        open_state = {**self.state, "version": 3, "locked": False}
        self.call.return_value = {"ok": True}
        self.s.update(open_state)
        self.call.return_value = {
            "ok": True,
            "command": {
                "action": "lock",
                "minutes": 0,
                "epoch": self.s.epoch,
                "expires": self.now + 30,
                "source": "not logged",
            },
        }
        self.assertEqual(self.s.update(open_state)["source"], "phone")

    def test_relock_survives_disconnected_broker_and_awake(self):
        self.assertEqual(self.s.update(self.state)["action"], "unlock")
        self.arm.assert_called_once_with(300)
        self.call.side_effect = OSError()
        with patch.object(bridge, "stamp", return_value=self.now + 301):
            reply = self.s.update(
                {**self.state, "version": 3, "locked": False, "awake": -1}
            )
        self.assertEqual(reply["action"], "lock")
        self.assertEqual(reply["source"], "boottime")
        self.call.side_effect = None
        self.s.update({**self.state, "version": 4})
        self.stop.assert_called_once_with("unit")
        self.assertEqual(self.s.deadline, 0)

    def test_earlier_screen_cannot_unlock_new_one(self):
        self.assertNotIn("action", self.s.update({**self.state, "version": 6}))
        self.arm.assert_not_called()


class UpgradeTests(unittest.TestCase):
    def test_never_restart_while_temporary_unlock_is_active(self):
        target = "/nix/store/" + "a" * 32 + "-tide-island-1.0.52"
        status = ["100", "path=" + target + "/bin/tide-island ;", "no", "yes"]
        for timer, result in (("tide-remote-relock-test.timer", "wait"), ("", "ready")):
            with (
                patch("session_upgrade.output", side_effect=[*status, timer]),
                patch("session_upgrade.telemetry.locked", return_value=False),
            ):
                self.assertEqual(session_upgrade.check("100", "3", target), result)

    def test_defer_until_stable_manual_unlock(self):
        with (
            patch("session_upgrade.time.sleep"),
            patch(
                "session_upgrade.check",
                side_effect=[
                    "wait",
                    "ready",
                    "ready",
                    OSError(),
                    "wait",
                    "ready",
                    "ready",
                    "ready",
                    "ready",
                ],
            ) as check,
            patch("session_upgrade.subprocess.run") as restart,
        ):
            session_upgrade.run(
                "100", "3", "/nix/store/" + "a" * 32 + "-tide-island-1.0.52"
            )
            self.assertEqual(check.call_count, 9)
            restart.assert_called_once()
            self.assertEqual(
                restart.call_args.args[0][-2:], ["try-restart", "tide-island.service"]
            )

    def test_no_restart_of_replaced_session(self):
        with (
            patch("session_upgrade.time.sleep"),
            patch(
                "session_upgrade.check",
                side_effect=["wait", "ready", "ready", "ready", "changed", "changed"],
            ),
            patch("session_upgrade.subprocess.run") as restart,
        ):
            session_upgrade.run(
                "100", "3", "/nix/store/" + "a" * 32 + "-tide-island-1.0.52"
            )
            restart.assert_not_called()


if __name__ == "__main__":
    unittest.main()
