"""Firestore-backed admin management of /allowedUsers (lazy Firebase import)."""

from __future__ import annotations

from typing import Any

from ...domain.entities.allowed_user import AllowedUser
from ...domain.ports import AllowlistAdminPort


class FirestoreAllowlistAdmin(AllowlistAdminPort):
    def __init__(self, db: Any = None) -> None:
        self._db = db

    def _collection(self) -> Any:
        db = self._db
        if db is None:
            from firebase_admin import firestore  # lazy

            db = firestore.client()
        return db.collection("allowedUsers")

    def list_allowed(self) -> list[AllowedUser]:
        out: list[AllowedUser] = []
        for doc in self._collection().stream():
            data = doc.to_dict() or {}
            out.append(
                AllowedUser(
                    email=str(data.get("email") or doc.id),
                    role=str(data.get("role") or "viewer"),
                    active=data.get("active") is True,
                    note=data.get("note") if isinstance(data.get("note"), str) else None,
                )
            )
        return out

    def upsert(self, user: AllowedUser) -> None:
        from firebase_admin import firestore  # lazy

        self._collection().document(user.email_lower).set(
            {
                "email": user.email_lower,
                "role": user.role,
                "active": user.active,
                "note": user.note,
                "updatedAt": firestore.SERVER_TIMESTAMP,
            },
            merge=True,
        )

    def remove(self, email_lower: str) -> None:
        self._collection().document(email_lower).delete()
