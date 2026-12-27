"""WebAuthn ceremonies for one locally paired Tide approval credential.

The caller owns the pending operation and its single-use random challenge.
Only the public credential record returned here belongs in persistent storage.
"""

import json
import re
from functools import wraps
from urllib.parse import urlsplit

from webauthn import (
    base64url_to_bytes,
    generate_authentication_options,
    generate_registration_options,
    verify_authentication_response,
    verify_registration_response,
)
from webauthn.helpers import (
    bytes_to_base64url,
    decode_credential_public_key,
    decoded_public_key_to_cryptography,
    options_to_json_dict,
)
from webauthn.helpers.structs import (
    AuthenticatorSelectionCriteria,
    PublicKeyCredentialDescriptor,
    ResidentKeyRequirement,
    UserVerificationRequirement,
)

_UV = UserVerificationRequirement.REQUIRED
_LABEL = r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?"


def _safe_errors(operation):
    @wraps(operation)
    def wrapped(*args, **kwargs):
        try:
            return operation(*args, **kwargs)
        except Exception:  # noqa: BLE001 - redact all parser and cryptography errors at this boundary.
            # Library errors can include caller-supplied identifiers and origins.
            raise ValueError("Invalid passkey request") from None

    return wrapped


def _challenge(value):
    if not isinstance(value, bytes) or len(value) < 16:
        raise ValueError("Expected a random challenge")
    return value


def _decode(value):
    if not isinstance(value, str) or not value:
        raise ValueError()
    raw = base64url_to_bytes(value)
    if bytes_to_base64url(raw) != value:
        raise ValueError()
    return raw


def _credential(credential):
    if not isinstance(credential, dict) or credential["id"] != credential["rawId"]:
        raise ValueError()
    raw_id = _decode(credential["rawId"])
    if len(raw_id) > 1023:
        raise ValueError()
    # The WebAuthn parser coerces crossOrigin to bool. Require the actual
    # boolean from a top-level browser ceremony, before any type coercion.
    client = json.loads(_decode(credential["response"]["clientDataJSON"]))
    if client.get("crossOrigin") is not False or "topOrigin" in client:
        raise ValueError()
    return raw_id


class Passkeys:
    def __init__(self, origin: str):
        # Configuration is fixed on the PC, never inferred from proxy headers.
        if not isinstance(origin, str):
            raise TypeError("Expected an approval origin")
        site = urlsplit(origin)
        if not (
            (re.fullmatch(r"http://localhost:[1-9][0-9]{0,4}", origin) and site.port)
            or re.fullmatch(rf"https://{_LABEL}\.{_LABEL}\.ts\.net", origin)
        ):
            raise ValueError("Invalid approval origin")
        self.origin = origin
        self.rp_id = site.hostname

    @_safe_errors
    def register_options(self, challenge: bytes) -> dict:
        return options_to_json_dict(
            generate_registration_options(
                rp_id=self.rp_id,
                rp_name="Tide Island",
                user_name="Tide",
                user_display_name="操作の承認",
                challenge=_challenge(challenge),
                authenticator_selection=AuthenticatorSelectionCriteria(
                    user_verification=_UV, resident_key=ResidentKeyRequirement.REQUIRED
                ),
            )
        )

    @_safe_errors
    def register(self, challenge: bytes, credential: dict) -> dict:
        raw_id = _credential(credential)
        result = verify_registration_response(
            credential=credential,
            expected_challenge=_challenge(challenge),
            expected_rp_id=self.rp_id,
            expected_origin=self.origin,
            require_user_verification=True,
        )
        if result.credential_id != raw_id:
            raise ValueError()
        # Also require a key the cryptographic backend can actually load.
        decoded_public_key_to_cryptography(decode_credential_public_key(result.credential_public_key))
        return {
            "origin": self.origin,
            "credential_id": bytes_to_base64url(raw_id),
            "public_key": bytes_to_base64url(result.credential_public_key),
            "sign_count": result.sign_count,
        }

    def _saved_id(self, saved):
        if not isinstance(saved, dict) or saved["origin"] != self.origin:
            raise ValueError()
        counter = saved["sign_count"]
        if type(counter) is not int or not 0 <= counter < 2**32:
            raise ValueError()
        return _decode(saved["credential_id"])

    @_safe_errors
    def options(self, challenge: bytes, saved: dict) -> dict:
        return options_to_json_dict(
            generate_authentication_options(
                rp_id=self.rp_id,
                challenge=_challenge(challenge),
                allow_credentials=[PublicKeyCredentialDescriptor(id=self._saved_id(saved))],
                user_verification=_UV,
            )
        )

    @_safe_errors
    def verify(self, challenge: bytes, saved: dict, credential: dict) -> dict:
        if _credential(credential) != self._saved_id(saved):
            raise ValueError()
        result = verify_authentication_response(
            credential=credential,
            expected_challenge=_challenge(challenge),
            expected_rp_id=self.rp_id,
            expected_origin=self.origin,
            credential_public_key=_decode(saved["public_key"]),
            credential_current_sign_count=saved["sign_count"],
            require_user_verification=True,
        )
        # Synced passkeys can report zero on every use. The library checks
        # monotonicity whenever either the old or the new count is nonzero.
        return {**saved, "sign_count": result.new_sign_count}
