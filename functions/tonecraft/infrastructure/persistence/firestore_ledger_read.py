"""Reads total credits a project has spent from the Firestore ledger (lazy
Firebase import). Admin SDK bypasses rules; the query is still owner-scoped."""

from __future__ import annotations

from typing import Any

from ...domain.ports import LedgerReadPort


class FirestoreLedgerRead(LedgerReadPort):
    def __init__(self, db: Any = None) -> None:
        self._db = db

    def total_credits(self, owner_id: str, project_id: str) -> int:
        from firebase_admin import firestore  # lazy

        db = self._db or firestore.client()
        query = (
            db.collection("creditLedger")
            .where("ownerId", "==", owner_id)
            .where("projectId", "==", project_id)
        )
        total = 0
        for doc in query.stream():
            data = doc.to_dict() or {}
            credits = data.get("credits", 0)
            if isinstance(credits, (int, float)):
                total += int(credits)
        return total
