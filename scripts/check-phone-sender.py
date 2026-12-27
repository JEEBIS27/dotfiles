"""Validate payload-free push with generated keys and a fake HTTPS connection."""

import base64
import http.client
import json
import ssl
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.asymmetric import ec, utils

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "packages/phone-approval"))
import push_sender as sender

ORIGIN = "https://fcm.googleapis.com"
TOKEN = "example:token_567-890"
ENDPOINT = ORIGIN + "/wp/" + TOKEN


def decode(value):
    return base64.urlsafe_b64decode(value + "=" * (-len(value) % 4))


class PushSenderTests(unittest.TestCase):
    def setUp(self):
        self.connect = self.enterContext(patch("http.client.HTTPSConnection"))
        self.client = self.connect.return_value
        self.response = self.client.getresponse.return_value.__enter__.return_value
        self.path = Path(self.enterContext(tempfile.TemporaryDirectory())) / "push.key"
        self.key = sender.load_key(self.path)

    def test_persistent_private_key(self):
        self.assertEqual(self.path.stat().st_mode & 0o777, 0o600)
        again = sender.load_key(self.path)
        self.assertEqual(sender.public_key(again), sender.public_key(self.key))
        self.path.chmod(0o644)
        with self.assertRaises(ValueError):
            sender.load_key(self.path)
        alias = self.path.with_suffix(".link")
        alias.symlink_to(self.path)
        with self.assertRaises(OSError):
            sender.load_key(alias)

    def test_tampered_state_is_not_replaced(self):
        self.path.write_bytes(b"broken key")
        with self.assertRaises(ValueError):
            sender.load_key(self.path)
        self.assertEqual(self.path.read_bytes(), b"broken key")

    def test_only_android_web_push_hosts_and_tokens(self):
        self.assertTrue(sender.valid_endpoint(ENDPOINT))
        self.assertTrue(sender.valid_endpoint(ORIGIN + "/fcm/send/" + TOKEN))
        for bad in (
            None,
            {},
            b"",
            "http://fcm.googleapis.com/wp/test",
            "https://user@fcm.googleapis.com/wp/test",
            ORIGIN + ":443/wp/test",
            ORIGIN + ".invalid/wp/test",
            ORIGIN + "@example.test/wp/test",
            ORIGIN + "/wp/",
            ORIGIN + "/v1/projects/test/messages:send",
            ENDPOINT + "/..",
            ENDPOINT + "%2F",
            ENDPOINT + "#token",
            ENDPOINT + "?key=x",
            ENDPOINT + "\r\nTest: injected",
            ENDPOINT + "\n",
            ENDPOINT + "a" * 2048,
        ):
            with self.subTest(endpoint=bad):
                self.assertFalse(sender.valid_endpoint(bad))
                with self.assertRaises(ValueError):
                    sender.send(self.key, bad, 180)
        for invalid in (True, 0, -1, 1.5, "3"):
            with self.assertRaises(ValueError):
                sender.send(self.key, ENDPOINT, invalid)
        self.connect.assert_not_called()

    def test_vapid_post_no_payload(self):
        self.response.status = 201
        with (
            patch("push_sender.time.time", return_value=1_700_000_000),
            patch("push_sender.time.clock_gettime", side_effect=[100, 102.5]),
        ):
            self.assertEqual(sender.send(self.key, ENDPOINT, 45), 201)
        self.assertEqual(self.connect.call_args.args, ("fcm.googleapis.com",))
        kwargs = self.connect.call_args.kwargs
        self.assertTrue(kwargs["context"].check_hostname)
        self.assertEqual(kwargs["context"].verify_mode, ssl.CERT_REQUIRED)
        self.assertLessEqual(kwargs["timeout"], 10)
        self.assertEqual(self.client.request.call_args.args, ("POST", "/wp/" + TOKEN))
        req = self.client.request.call_args.kwargs
        self.assertEqual(req["body"], b"")
        headers = req["headers"]
        self.assertEqual(headers["Content-Length"], "0")
        self.assertEqual(headers["TTL"], "42")
        self.assertEqual(headers["Urgency"], "high")
        self.assertEqual(headers["Topic"], "tide-approval")
        self.assertTrue(headers["Authorization"].startswith("vapid t="))
        token, public = headers["Authorization"].removeprefix("vapid t=").split(", k=")
        header, payload, encoded_sig = token.split(".")
        self.assertEqual(json.loads(decode(header)), {"typ": "JWT", "alg": "ES256"})
        self.assertEqual(
            json.loads(decode(payload)), {"aud": ORIGIN, "exp": 1_700_003_600}
        )
        self.assertEqual(public, sender.public_key(self.key))
        key = ec.EllipticCurvePublicKey.from_encoded_point(
            ec.SECP256R1(), decode(public)
        )
        signature = decode(encoded_sig)
        self.assertEqual(len(signature), 64)
        r = int.from_bytes(signature[:32], "big")
        s = int.from_bytes(signature[32:], "big")
        key.verify(
            utils.encode_dss_signature(r, s),
            (header + "." + payload).encode(),
            ec.ECDSA(hashes.SHA256()),
        )
        self.client.close.assert_called_once()

    def test_late_connection_rejected(self):
        with (
            patch("push_sender.time.clock_gettime", side_effect=[100, 281]),
            self.assertRaises(OSError),
        ):
            sender.send(self.key, ENDPOINT, 3600)
        self.client.request.assert_not_called()
        self.client.close.assert_called_once()

    def test_no_redirect_or_error_detail(self):
        for code in (301, 404, 410, 429, 503):
            self.response.status = code
            self.assertEqual(sender.send(self.key, ENDPOINT, 180), code)
        self.assertEqual(self.client.request.call_count, 5)
        self.client.getresponse.side_effect = http.client.BadStatusLine(ENDPOINT)
        with self.assertRaises(OSError) as failure:
            sender.send(self.key, ENDPOINT, 180)
        self.assertNotIn(TOKEN, str(failure.exception))
        self.assertEqual(self.client.close.call_count, 6)


if __name__ == "__main__":
    unittest.main()
