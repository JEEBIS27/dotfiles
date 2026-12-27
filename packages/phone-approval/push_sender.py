"""Payload-free Web Push to Android Chrome. The browser supplies all visible text."""

import base64
import http.client
import json
import os
import re
import ssl
import stat
import tempfile
import time
from pathlib import Path

from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec, utils

_HOST = "fcm.googleapis.com"
_ORIGIN = "https://" + _HOST
# Chromium uses /wp/ for new subscriptions and /fcm/send/ for earlier ones.
_ENDPOINT = re.compile(re.escape(_ORIGIN) + r"/(?:wp|fcm/send)/[A-Za-z0-9_:-]{1,2048}")


def valid_endpoint(endpoint: object) -> bool:
    return isinstance(endpoint, str) and _ENDPOINT.fullmatch(endpoint) is not None


def load_key(path: Path) -> ec.EllipticCurvePrivateKey:
    """Install the VAPID key once in the service's private state directory."""
    flags = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK
    try:
        fd = os.open(path, flags)
    except FileNotFoundError:
        key = ec.generate_private_key(ec.SECP256R1())
        with tempfile.NamedTemporaryFile(dir=path.parent) as tmp:
            tmp.write(
                key.private_bytes(
                    serialization.Encoding.DER,
                    serialization.PrivateFormat.PKCS8,
                    serialization.NoEncryption(),
                )
            )
            tmp.flush()
            os.fsync(tmp.fileno())
            try:
                # An interrupted or concurrent startup cannot replace a subscribed key.
                os.link(tmp.name, path)
            except FileExistsError:
                pass
        fd = os.open(path, flags)
    with os.fdopen(fd, "rb") as stream:
        info = os.fstat(stream.fileno())
        if (
            not stat.S_ISREG(info.st_mode)
            or info.st_uid != os.geteuid()
            or info.st_mode & 0o077
            or info.st_size > 4096
        ):
            raise ValueError("Invalid VAPID key file")
        key = serialization.load_der_private_key(stream.read(4096), password=None)
    if not isinstance(key, ec.EllipticCurvePrivateKey) or not isinstance(
        key.curve, ec.SECP256R1
    ):
        raise TypeError("Invalid VAPID key type")
    return key


def _b64(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def public_key(key: ec.EllipticCurvePrivateKey) -> str:
    return _b64(
        key.public_key().public_bytes(
            serialization.Encoding.X962, serialization.PublicFormat.UncompressedPoint
        )
    )


def _authorization(key):
    # RFC 8292 §2 permits omission of the optional contact URI. Keep the
    # user's identity and Tailscale hostname out of the token.
    header = _b64(b'{"typ":"JWT","alg":"ES256"}')
    claims = _b64(json.dumps({"aud": _ORIGIN, "exp": int(time.time()) + 3600}).encode())
    token = header + "." + claims
    der = key.sign(token.encode("ascii"), ec.ECDSA(hashes.SHA256()))
    # JWS uses fixed-width R || S, while the library returns ASN.1 DER.
    r, s = utils.decode_dss_signature(der)
    signature = _b64(r.to_bytes(32, "big") + s.to_bytes(32, "big"))
    return f"vapid t={token}.{signature}, k={public_key(key)}"


def send(key: ec.EllipticCurvePrivateKey, endpoint: str, ttl: int) -> int:
    """Wake one browser via FCM. Never follow redirects or include request data."""
    if not valid_endpoint(endpoint) or type(ttl) is not int or ttl <= 0:
        raise ValueError("Invalid Web Push subscription or lifetime")
    deadline = time.clock_gettime(time.CLOCK_BOOTTIME) + min(ttl, 180)
    try:
        connection = http.client.HTTPSConnection(
            _HOST, timeout=5, context=ssl.create_default_context()
        )
        try:
            connection.connect()
            remaining = deadline - time.clock_gettime(time.CLOCK_BOOTTIME)
            if remaining <= 0:
                raise TimeoutError()
            connection.request(
                "POST",
                endpoint[len(_ORIGIN) :],
                body=b"",
                headers={
                    "Authorization": _authorization(key),
                    "Content-Length": "0",
                    "TTL": str(int(remaining)),
                    "Urgency": "high",
                    "Topic": "tide-approval",
                },
            )
            with connection.getresponse() as response:
                return response.status
        finally:
            connection.close()
    except (OSError, http.client.HTTPException, ValueError):
        # Protocol errors can contain a URL or echoed authorization header.
        raise OSError("Web Push delivery failed") from None
