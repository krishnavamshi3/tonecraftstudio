"""Reads a project's optional credit budget from Firestore (lazy import). The
Admin SDK bypasses rules, so the read is owner-checked here: a budget is only
returned when the project exists and belongs to the caller."""

from __future__ import annotations

from typing import Any

from ...domain.ports import ProjectBudgetPort


class FirestoreProjectBudget(ProjectBudgetPort):
    def __init__(self, db: Any = None) -> None:
        self._db = db

    def budget_for(self, owner_id: str, project_id: str) -> float | None:
        from firebase_admin import firestore  # lazy

        db = self._db or firestore.client()
        snapshot = db.collection("projects").document(project_id).get()
        if not snapshot.exists:
            return None
        data = snapshot.to_dict() or {}
        if data.get("ownerId") != owner_id:
            return None
        budget = data.get("creditBudget")
        if isinstance(budget, (int, float)) and budget > 0:
            return float(budget)
        return None
