"""Deterministic fakes for the auth ports (tests; no Firebase)."""

from __future__ import annotations

from ...domain.entities.allowed_user import AllowedUser
from ...domain.entities.authenticated_user import (
    AccessGrant,
    AccessStatus,
    AuthenticatedUser,
)
from ...domain.ports import AllowlistAdminPort, AllowlistPort, TokenVerifierPort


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


class FakeAllowlistAdmin(AllowlistAdminPort):
    def __init__(self) -> None:
        self.store: dict[str, AllowedUser] = {}

    def list_allowed(self) -> list[AllowedUser]:
        return sorted(self.store.values(), key=lambda u: u.email_lower)

    def upsert(self, user: AllowedUser) -> None:
        self.store[user.email_lower] = user

    def remove(self, email_lower: str) -> None:
        self.store.pop(email_lower, None)


def approved_grant() -> AccessGrant:
    return AccessGrant(status=AccessStatus.approved, role="creator")


def admin_grant() -> AccessGrant:
    return AccessGrant(status=AccessStatus.admin)


def denied_grant() -> AccessGrant:
    return AccessGrant(status=AccessStatus.not_approved)
