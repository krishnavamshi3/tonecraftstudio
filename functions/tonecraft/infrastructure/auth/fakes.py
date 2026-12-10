"""Deterministic fakes for the auth ports (tests; no Firebase)."""

from __future__ import annotations

from ...domain.entities.authenticated_user import (
    AccessGrant,
    AccessStatus,
    AuthenticatedUser,
)
from ...domain.ports import AllowlistPort, TokenVerifierPort


class FakeTokenVerifier(TokenVerifierPort):
    """Maps a token string to a user; raises on an unknown/invalid token."""

    def __init__(self, tokens: dict[str, AuthenticatedUser]) -> None:
        self._tokens = tokens

    def verify(self, id_token: str) -> AuthenticatedUser:
        if id_token not in self._tokens:
            raise ValueError("invalid token")
        return self._tokens[id_token]


class FakeAllowlist(AllowlistPort):
    def __init__(self, grant: AccessGrant) -> None:
        self._grant = grant

    def grant_for(self, user: AuthenticatedUser) -> AccessGrant:
        return self._grant


def approved_grant() -> AccessGrant:
    return AccessGrant(status=AccessStatus.approved, role="creator")


def admin_grant() -> AccessGrant:
    return AccessGrant(status=AccessStatus.admin)


def denied_grant() -> AccessGrant:
    return AccessGrant(status=AccessStatus.not_approved)
