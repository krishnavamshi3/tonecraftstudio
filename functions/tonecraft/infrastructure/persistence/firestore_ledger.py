"""Append-only credit ledger in Firestore (lazy Firebase import).
Mirrors firestore.rules `creditLedger` (create-only, server timestamp)."""

from __future__ import annotations

import secrets
from typing import Any

from ...domain.entities.ledger import LedgerEntry
from ...domain.ports import LedgerPort


class FirestoreLedger(LedgerPort):
    def __init__(self, db: Any = None) -> None:
        self._db = db

    def append(self, entry: LedgerEntry) -> None:
        from firebase_admin import firestore  # lazy

        db = self._db or firestore.client()
        entry_id = f"led_{secrets.token_hex(6)}"
        db.collection("creditLedger").document(entry_id).set(
            {
                "id": entry_id,
                "ownerId": entry.owner_id,
                "projectId": entry.project_id,
                "projectTitle": entry.project_title,
                "action": entry.action,
                "model": entry.model,
                "credits": entry.credits,
                "estimatedUsd": entry.estimated_usd,
                "createdAt": firestore.SERVER_TIMESTAMP,
            }
        )
