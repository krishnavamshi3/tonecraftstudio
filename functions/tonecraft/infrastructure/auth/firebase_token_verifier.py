"""Verifies Firebase ID tokens via the Firebase Admin SDK (lazy import)."""

from __future__ import annotations

from ...domain.entities.authenticated_user import AuthenticatedUser
from ...domain.ports import TokenVerifierPort


class FirebaseTokenVerifier(TokenVerifierPort):
    def verify(self, id_token: str) -> AuthenticatedUser:
        from firebase_admin import auth as fb_auth  # lazy: SDK not needed for tests

        decoded = fb_auth.verify_id_token(id_token)
        return AuthenticatedUser(
            uid=str(decoded.get("uid") or decoded.get("user_id") or ""),
            email=str(decoded.get("email") or ""),
            email_verified=bool(decoded.get("email_verified", False)),
        )
