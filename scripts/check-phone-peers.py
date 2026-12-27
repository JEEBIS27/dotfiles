#!/usr/bin/env python3
"""Exercise the Android device policy with a synthetic Tailscale status."""

import json
import subprocess
import sys
import unittest
from copy import deepcopy
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "packages/phone-approval"))
import peers

V4, V6 = "100.80.0.12", "fd7a:115c:a1e0::12"
ANDROID = {
    "UserID": 7,
    "ID": "phoneA",
    "OS": "android",
    "TailscaleIPs": [V4, V6],
    "Online": True,
    "InNetworkMap": True,
}
STATE = {
    "BackendState": "Running",
    "Self": {"UserID": 7, "ID": "desktop", "Online": True},
    "Peer": {"device": ANDROID},
}


class PeerChecks(unittest.TestCase):
    def setUp(self):
        self.enterContext(patch.object(peers, "_cache", None))
        self.query = self.enterContext(patch.object(peers.subprocess, "check_output"))
        self.clock = self.enterContext(
            patch.object(peers.time, "clock_gettime", return_value=42.0)
        )
        self.state = deepcopy(STATE)
        self.query.side_effect = lambda *args, **kwargs: json.dumps(self.state).encode()

    def test_private_status_and_stable_node(self):
        self.assertEqual(peers.resolve(V4, unique=True), "phoneA")
        self.assertEqual(peers.resolve("FD7A:115C:A1E0:0:0:0:0:12"), "phoneA")
        self.query.assert_called_once_with(
            ["/run/current-system/sw/bin/tailscale", "status", "--json"],
            stderr=subprocess.DEVNULL,
            timeout=1.5,
        )
        self.state["Peer"]["device"]["ID"] = "phoneB"
        self.clock.return_value += 3
        self.assertEqual(peers.resolve(V4), "phoneB")
        self.assertEqual(self.query.call_count, 2)

    def test_status_failure_never_reuses_expired_snapshot(self):
        self.assertEqual(peers.resolve(V4), "phoneA")
        self.clock.return_value += 4
        for failure in (OSError(), subprocess.TimeoutExpired("mock", 1), ValueError()):
            self.query.side_effect = failure
            with self.assertRaises(ValueError):
                peers.resolve(V4)
        self.query.side_effect = None
        for malformed in (b"{", b"{}", b"null", b"[]"):
            self.query.return_value = malformed
            with self.assertRaises(ValueError):
                peers.resolve(V4)

    def test_offline_second_android_requires_explicit_pairing(self):
        self.state["Peer"]["other"] = {
            **ANDROID,
            "ID": "phoneB",
            "TailscaleIPs": ["100.80.0.13"],
            "Online": False,
        }
        with self.assertRaises(ValueError):
            peers.resolve(V4, unique=True)
        self.assertEqual(peers.resolve(V4), "phoneA")
        with self.assertRaises(ValueError):
            peers.resolve("100.80.0.13")

    def test_other_accounts_do_not_identify_the_owner(self):
        self.state["Peer"]["other"] = {
            **ANDROID,
            "ID": "phoneB",
            "UserID": 8,
            "TailscaleIPs": ["100.80.0.13"],
        }
        self.assertEqual(peers.resolve(V4, unique=True), "phoneA")
        with self.assertRaises(ValueError):
            peers.resolve("100.80.0.13")

    def test_peer_ownership_and_identity(self):
        for change in (
            {"UserID": 8},
            {"UserID": True},
            {"UserID": "7"},
            {"UserID": 7.0},
            {"OS": "linux"},
            {"Tags": ["tag:server"]},
            {"ID": "desktop"},
            {"ID": ""},
            {"ID": None},
            {"AltSharerUserID": 8},
            {"Expired": True},
            {"Shared": True},
            {"ShareeNode": True},
            {"InNetworkMap": False},
            {"Online": False},
            {"TailscaleIPs": []},
            {"TailscaleIPs": None},
            {"TailscaleIPs": ["100.80.0.99"]},
        ):
            with self.subTest(change=change), self.assertRaises(ValueError):
                self.clock.return_value += 4
                self.state["Peer"]["device"] = {**ANDROID, **change}
                peers.resolve(V4)

    def test_running_personal_computer_required(self):
        for change in (
            {"UserID": 0},
            {"UserID": True},
            {"UserID": "7"},
            {"UserID": 7.0},
            {"Expired": True},
            {"Online": False},
            {"Tags": ["tag:server"]},
        ):
            with self.subTest(change=change), self.assertRaises(ValueError):
                self.clock.return_value += 4
                self.state["Self"] = {**STATE["Self"], **change}
                peers.resolve(V4)
        self.state = {**STATE, "BackendState": "Stopped"}
        with self.assertRaises(ValueError):
            peers.resolve(V4)

    def test_reject_ambiguous_assignment(self):
        self.state["Peer"]["other"] = {**ANDROID, "UserID": 8, "ID": "phoneB"}
        with self.assertRaises(ValueError):
            peers.resolve(V4)

    def test_require_one_tailnet_address(self):
        for value in (
            None,
            1,
            "",
            "127.0.0.1",
            "192.0.2.1",
            "100.128.0.1",
            "::1",
            "2001:db8::1",
            V6 + "%en0",
            V4 + ", " + V4,
            V4 + ":443",
            V4 + "/32",
        ):
            with self.subTest(value=value), self.assertRaises(ValueError):
                peers.resolve(value)
        self.query.assert_not_called()


if __name__ == "__main__":
    unittest.main()
