"""An entry in the invite-only allowlist (/allowedUsers/{email})."""

from __future__ import annotations

from dataclasses import dataclass


@dataclass(frozen=True)
class AllowedUser:
    email: str
    role: str  # 'creator' | 'viewer'
    active: bool = True
    note: str | None = None

    @property
    def email_lower(self) -> str:
        return self.email.lower()

    def to_contract(self) -> dict[str, object]:
        return {
            "email": self.email_lower,
            "role": self.role,
            "active": self.active,
            "note": self.note,
        }
