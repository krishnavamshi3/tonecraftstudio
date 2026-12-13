"""Async job store in Firestore (lazy Firebase import).

Writes the `jobs/{jobId}` lifecycle doc the client watches (ARCHITECTURE §6).
Server-only writer (Admin SDK bypasses rules); firestore.rules makes the doc
owner-readable but denies all client writes.
"""

from __future__ import annotations

from typing import Any

from ...domain.entities.job import Job
from ...domain.ports import JobStorePort


class FirestoreJobStore(JobStorePort):
    def __init__(self, db: Any = None) -> None:
        self._db = db

    def _doc(self, job_id: str) -> Any:
        from firebase_admin import firestore  # lazy

        db = self._db or firestore.client()
        return db.collection("jobs").document(job_id)

    def create(self, job: Job) -> None:
        from firebase_admin import firestore  # lazy

        self._doc(job.id).set(
            {
                "id": job.id,
                "ownerId": job.owner_id,
                "projectId": job.project_id,
                "type": job.type.value,
                "sceneId": job.scene_id,
                "status": job.status.value,
                "result": None,
                "error": None,
                "createdAt": firestore.SERVER_TIMESTAMP,
                "updatedAt": firestore.SERVER_TIMESTAMP,
            }
        )

    def mark_ready(
        self, job_id: str, owner_id: str, result: dict[str, object]
    ) -> None:
        from firebase_admin import firestore  # lazy

        self._doc(job_id).update(
            {
                "status": "ready",
                "result": result,
                "error": None,
                "updatedAt": firestore.SERVER_TIMESTAMP,
            }
        )

    def mark_error(self, job_id: str, owner_id: str, message: str) -> None:
        from firebase_admin import firestore  # lazy

        self._doc(job_id).update(
            {
                "status": "error",
                "error": message,
                "updatedAt": firestore.SERVER_TIMESTAMP,
            }
        )
