"""Server-side authenticated identity + allowlist grant."""

from __future__ import annotations

from dataclasses import dataclass
from enum import StrEnum


@dataclass(frozen=True)
class AuthenticatedUser:
    uid: str
    email: str
    email_verified: bool

    @property
    def email_lower(self) -> str:
        return self.email.lower()


class AccessStatus(StrEnum):
    admin = "admin"
    approved = "approved"
    paused = "paused"
    not_approved = "not_approved"


@dataclass(frozen=True)
class AccessGrant:
    status: AccessStatus
    role: str | None = None

    @property
    def is_allowed(self) -> bool:
        return self.status in (AccessStatus.admin, AccessStatus.approved)

    @property
    def is_admin(self) -> bool:
        return self.status == AccessStatus.admin
