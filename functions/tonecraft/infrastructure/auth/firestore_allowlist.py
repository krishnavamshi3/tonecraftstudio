"""Resolves the allowlist grant from Firestore `/allowedUsers/{email}`
(admin email short-circuits), mirroring firestore.rules `isApprovedUser`."""

from __future__ import annotations

import os
from typing import Any

from ...domain.entities.authenticated_user import (
    AccessGrant,
    AccessStatus,
    AuthenticatedUser,
)
from ...domain.ports import AllowlistPort


class FirestoreAllowlist(AllowlistPort):
    def __init__(self, admin_email: str | None = None, db: Any = None) -> None:
        self._admin_email = (
            admin_email or os.environ.get("STUDIO_ADMIN_EMAIL", "")
        ).lower()
        self._db = db

    def grant_for(self, user: AuthenticatedUser) -> AccessGrant:
        if not user.email_verified or not user.email:
            return AccessGrant(status=AccessStatus.not_approved)
        if user.email_lower == self._admin_email:
            return AccessGrant(status=AccessStatus.admin)

        db = self._db
        if db is None:
            from firebase_admin import firestore  # lazy

            db = firestore.client()
        snap = db.collection("allowedUsers").document(user.email_lower).get()
        if not snap.exists:
            return AccessGrant(status=AccessStatus.not_approved)
        data = snap.to_dict() or {}
        active = data.get("active") is True
        role = data.get("role")
        return AccessGrant(
            status=AccessStatus.approved if active else AccessStatus.paused,
            role=role if isinstance(role, str) else None,
        )
