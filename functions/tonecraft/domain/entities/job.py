"""Async job lifecycle entity (ARCHITECTURE §6).

Long AI work (frames, scenes, assembly) is tracked in a `jobs` Firestore
collection: the server writes a `generating` doc up front and flips it to
`ready` (with the result contract) or `error`; the client watches the doc for
live progress instead of blocking on the HTTP call. Pure domain type — no
Firebase/SDK imports.
"""

from __future__ import annotations

from dataclasses import dataclass
from enum import StrEnum


class JobStatus(StrEnum):
    GENERATING = "generating"
    READY = "ready"
    ERROR = "error"


class JobType(StrEnum):
    FRAME = "frame"
    SCENE = "scene"
    ASSEMBLY = "assembly"


@dataclass(frozen=True)
class Job:
    """One long-running job. `result` holds the finished capability's contract
    payload (only when `status == READY`); `error` holds a surfaceable message
    (only when `status == ERROR`)."""

    id: str
    owner_id: str
    project_id: str
    type: JobType
    status: JobStatus = JobStatus.GENERATING
    result: dict[str, object] | None = None
    error: str | None = None
    scene_id: str | None = None  # lets an orphaned result be re-attached

    def to_contract(self) -> dict[str, object]:
        # Keys match the client-watched `jobs/{jobId}` doc (camelCase on the wire).
        return {
            "id": self.id,
            "ownerId": self.owner_id,
            "projectId": self.project_id,
            "type": self.type.value,
            "status": self.status.value,
            "result": self.result,
            "error": self.error,
        }
