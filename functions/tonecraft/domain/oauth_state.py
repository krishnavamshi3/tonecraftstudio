"""Signed, expiring OAuth ``state`` (pure).

The callback is reached from the browser, not by the app, so it can't carry a
login token. The ``state`` the consent URL was built with is how it knows *who*
started the flow and that the request wasn't forged: it is the uid, an expiry and a
nonce, signed with a server secret (HMAC-SHA256). Anything altered or expired fails.
"""

from __future__ import annotations

import base64
import hashlib
import hmac
import secrets
import time

STATE_TTL_SEC = 600


def _sign(secret: str, payload: str) -> str:
    mac = hmac.new(secret.encode(), payload.encode(), hashlib.sha256).digest()
    return base64.urlsafe_b64encode(mac).decode().rstrip("=")


def make_state(secret: str, uid: str, *, now: float | None = None) -> str:
    expires = int((now if now is not None else time.time()) + STATE_TTL_SEC)
    body = base64.urlsafe_b64encode(
        f"{uid}|{expires}|{secrets.token_hex(8)}".encode()
    ).decode().rstrip("=")
    return f"{body}.{_sign(secret, body)}"


def read_state(secret: str, state: str, *, now: float | None = None) -> str | None:
    """The uid the state was issued to, or None when it is forged, damaged or expired."""
    if not secret or "." not in state:
        return None
    body, _, sig = state.partition(".")
    if not hmac.compare_digest(sig, _sign(secret, body)):
        return None
    try:
        padded = body + "=" * (-len(body) % 4)
        uid, expires, _nonce = base64.urlsafe_b64decode(padded).decode().split("|")
        if float(expires) < (now if now is not None else time.time()):
            return None
    except (ValueError, UnicodeDecodeError):
        return None
    return uid or None
