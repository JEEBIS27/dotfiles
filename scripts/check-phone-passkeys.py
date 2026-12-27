#!/usr/bin/env python3
"""Exercise passkey enrollment and approvals without a browser or user credentials."""

import hashlib
import json
import secrets
import struct
import sys
import unittest
from pathlib import Path

from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.asymmetric import ec
from webauthn.helpers import bytes_to_base64url, encode_cbor

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "packages/phone-approval"))
from passkeys import Passkeys

ORIGIN = "https://host.example.ts.net"
LOCAL = "http://localhost:8043"
UP = 1
UV = 4
AT = 64


class TestAuthenticator:
    """Make ephemeral WebAuthn wire responses with cryptography's ES256 signer."""

    def __init__(self, site):
        self.key = ec.generate_private_key(ec.SECP256R1())
        self.id = secrets.token_bytes(32)
        self.site = site

    def response(
        self,
        challenge,
        *,
        create=False,
        counter=0,
        flags=UP | UV,
        rp=None,
        client=None,
        omit_cross=False,
    ):
        client_data = {
            "type": "webauthn.create" if create else "webauthn.get",
            "challenge": bytes_to_base64url(challenge),
            "origin": self.site.origin,
            "crossOrigin": False,
        }
        if omit_cross:
            del client_data["crossOrigin"]
        client_data.update(client or {})
        raw_client = json.dumps(client_data).encode()
        fields = {"clientDataJSON": bytes_to_base64url(raw_client)}
        raw = hashlib.sha256((rp or self.site.rp_id).encode()).digest()
        raw += struct.pack(">BI", flags | (AT if create else 0), counter)
        if create:
            coordinates = self.key.public_key().public_numbers()
            key = {1: 2, 3: -7, -1: 1, -2: coordinates.x.to_bytes(32), -3: coordinates.y.to_bytes(32)}
            raw += bytes(16) + struct.pack(">H", len(self.id)) + self.id + encode_cbor(key)
            fields["attestationObject"] = bytes_to_base64url(
                encode_cbor({"fmt": "none", "attStmt": {}, "authData": raw})
            )
        else:
            signed = raw + hashlib.sha256(raw_client).digest()
            fields["authenticatorData"] = bytes_to_base64url(raw)
            fields["signature"] = bytes_to_base64url(self.key.sign(signed, ec.ECDSA(hashes.SHA256())))
        encoded = bytes_to_base64url(self.id)
        return {"type": "public-key", "id": encoded, "rawId": encoded, "response": fields}


class PasskeyChecks(unittest.TestCase):
    def setUp(self):
        self.site = Passkeys(ORIGIN)
        self.device = TestAuthenticator(self.site)
        self.challenge = secrets.token_bytes(32)
        self.approval = secrets.token_bytes(32)
        self.saved = self.site.register(
            self.challenge, self.device.response(self.challenge, create=True)
        )

    def test_origins_and_options(self):
        for origin in (LOCAL, ORIGIN):
            site = Passkeys(origin)
            device = TestAuthenticator(site)
            registration = site.register_options(self.challenge)
            self.assertEqual(registration["authenticatorSelection"]["userVerification"], "required")
            self.assertEqual(registration["rp"]["id"], site.rp_id)
            self.assertTrue(registration["challenge"] == bytes_to_base64url(self.challenge))
            stored = site.register(
                self.challenge, device.response(self.challenge, create=True, counter=7)
            )
            self.assertEqual(set(stored), {"origin", "credential_id", "public_key", "sign_count"})
            self.assertEqual(stored["sign_count"], 7)
            saved = json.loads(json.dumps(stored))
            settings = site.options(self.approval, saved)
            self.assertEqual(settings["userVerification"], "required")
            self.assertEqual(settings["rpId"], site.rp_id)
            self.assertTrue(settings["challenge"] == bytes_to_base64url(self.approval))
            self.assertTrue(
                [d["id"] for d in settings["allowCredentials"]] == [bytes_to_base64url(device.id)]
            )
            updated = site.verify(self.approval, saved, device.response(self.approval, counter=8))
            self.assertEqual(updated["sign_count"], 8)
            self.assertEqual(saved["sign_count"], 7)

    def test_invalid_origin_configuration(self):
        for bad in (
            "http://host.example.ts.net",
            "https://host.example.ts.net/",
            "https://host.example.ts.net:443",
            "https://host.example.ts.net.evil.test",
            "https://user@host.example.ts.net",
            "https://host.example.ts.net?query",
            "https://host.example.ts.net#fragment",
            "https://ts.net",
            "http://localhost:0",
            "http://localhost:65536",
            "http://localhost:8043/path",
            "http://localhost",
        ):
            with self.assertRaises(ValueError):
                Passkeys(bad)
        with self.assertRaises(ValueError):
            Passkeys(LOCAL).options(self.approval, self.saved)

    def test_client_context_and_presence_required(self):
        for create in (False, True):

            def check(response, create=create):
                if create:
                    return self.site.register(self.approval, response)
                return self.site.verify(self.approval, self.saved, response)

            for variant in (
                {"client": {"origin": LOCAL}},
                {"client": {"type": "other"}},
                {"client": {"crossOrigin": True}},
                {"client": {"crossOrigin": 0}},
                {"client": {"topOrigin": LOCAL}},
                {"omit_cross": True},
                {"rp": "other.example.ts.net"},
                {"flags": UP},
                {"flags": UV},
            ):
                with self.assertRaises(ValueError):
                    check(self.device.response(self.approval, create=create, **variant))
            with self.assertRaises(ValueError):
                check(self.device.response(self.challenge, create=create))
            with self.assertRaises(ValueError):
                check({})
            other = bytes_to_base64url(secrets.token_bytes(32))
            credential = self.device.response(self.approval, create=create)
            credential["rawId"] = other
            with self.assertRaises(ValueError):
                check(credential)
            credential["id"] = other
            with self.assertRaises(ValueError):
                check(credential)

    def test_signature_key_and_counter(self):
        signed = self.device.response(self.approval)
        counterless = self.site.verify(self.approval, self.saved, signed)
        self.assertEqual(counterless["sign_count"], 0)
        other = TestAuthenticator(self.site)
        other.id = self.device.id
        with self.assertRaises(ValueError):
            self.site.verify(self.approval, self.saved, other.response(self.approval))
        signed["response"]["signature"] = bytes_to_base64url(b"not a signature")
        with self.assertRaises(ValueError):
            self.site.verify(self.approval, self.saved, signed)
        counted = {**self.saved, "sign_count": 2}
        for previous in (0, 1, 2):
            with self.assertRaises(ValueError):
                self.site.verify(
                    self.approval, counted, self.device.response(self.approval, counter=previous)
                )
        for invalid in (False, -1, 2**32, "0"):
            with self.assertRaises(ValueError):
                self.site.options(self.approval, {**self.saved, "sign_count": invalid})
        with self.assertRaises(ValueError):
            self.site.register_options(b"")
        with self.assertRaises(ValueError):
            self.site.options(b"", self.saved)


if __name__ == "__main__":
    unittest.main()
