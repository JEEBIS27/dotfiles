"""The chat link is a plain origin and never carries pairing or request credentials."""

import runpy
import unittest
from pathlib import Path

home = runpy.run_path(
    str(Path(__file__).resolve().parents[1] / "packages/phone-approval/link.py")
)["home"]
NAME = "desktop.example.ts.net"


class PhoneLinkTests(unittest.TestCase):
    def setUp(self):
        self.status = {
            "BackendState": "Running",
            "Self": {"DNSName": NAME + ".", "Online": True},
            "CertDomains": [NAME],
        }
        self.route = {"Proxy": "unix:/run/tide-phone/serve.sock"}
        self.serve = {
            "TCP": {"443": {"HTTPS": True}},
            "Web": {NAME + ":443": {"Handlers": {"/": self.route}}},
        }

    def test_no_request_data(self):
        self.status["AuthURL"] = "https://ignored.invalid/#private"
        self.assertEqual(home(self.status, self.serve), "https://" + NAME + "/")

    def test_no_public_or_unrelated_handler(self):
        self.serve["AllowFunnel"] = {NAME + ":443": True}
        with self.assertRaises(ValueError):
            home(self.status, self.serve)
        self.serve["AllowFunnel"] = {}
        self.route["Proxy"] = "http://localhost:7777"
        with self.assertRaises(ValueError):
            home(self.status, self.serve)

    def test_unexpected_second_service(self):
        self.serve["TCP"]["8080"] = {"HTTP": True}
        with self.assertRaises(ValueError):
            home(self.status, self.serve)
        del self.serve["TCP"]["8080"]
        self.serve["Web"][NAME + ":443"]["Handlers"]["/other"] = self.route
        with self.assertRaises(ValueError):
            home(self.status, self.serve)

    def test_offline_or_missing_certificate(self):
        self.status["Self"]["Online"] = False
        with self.assertRaises(ValueError):
            home(self.status, self.serve)
        self.status["Self"]["Online"] = True
        self.status["CertDomains"] = []
        with self.assertRaises(ValueError):
            home(self.status, self.serve)

    def test_reject_malformed_host(self):
        for suffix in ("#secret", "/?code=value", "@another.example.ts.net", "\n"):
            name = NAME + suffix
            self.status["Self"]["DNSName"] = name
            self.status["CertDomains"] = [name]
            with self.assertRaises(ValueError):
                home(self.status, self.serve)


if __name__ == "__main__":
    unittest.main()
