"""Async job coordinator (ARCHITECTURE §6).

Wraps a long-running use case in the job lifecycle so the three long jobs
(frames / scenes / assembly) write a watchable `jobs/{jobId}` doc without the
use cases themselves knowing anything about jobs:

1. write a `generating` job doc and mint its id,
2. run the work (a use case call returning `Result[T]`),
3. flip the doc to `ready` (with the result contract) or `error`.

The handler returns the job id alongside the (still synchronous) result so the
existing clients keep working while a Firestore watcher can track progress.
Pure orchestration — no Firebase/SDK imports; tested with a fake store.
"""

from __future__ import annotations

import secrets
from collections.abc import Callable
from dataclasses import dataclass
from typing import Protocol, TypeVar

from ...domain.entities.job import Job, JobType
from ...domain.ports import JobStorePort
from ...domain.result import Err, Ok, Result


class HasContract(Protocol):
    def to_contract(self) -> dict[str, object]: ...


T = TypeVar("T", bound=HasContract)


@dataclass(frozen=True)
class JobOutcome:
    """A finished job: its id plus the capability's own result contract. The
    handler serializes this, so the response carries both `jobId` and every
    original result key (back-compatible with the pre-job synchronous contract)."""

    job_id: str
    result: dict[str, object]

    def to_contract(self) -> dict[str, object]:
        return {"jobId": self.job_id, **self.result}


class JobCoordinator:
    def __init__(
        self, store: JobStorePort, *, id_factory: Callable[[], str] | None = None
    ) -> None:
        self._store = store
        self._new_id = id_factory or (lambda: f"job_{secrets.token_hex(8)}")

    def run(
        self,
        *,
        owner_id: str,
        project_id: str,
        job_type: JobType,
        scene_id: str | None = None,
        work: Callable[[], Result[T]],
    ) -> Result[JobOutcome]:
        job_id = self._new_id()
        self._store.create(
            Job(
                id=job_id,
                owner_id=owner_id,
                project_id=project_id,
                type=job_type,
                scene_id=scene_id,
            )
        )
        result = work()
        if isinstance(result, Err):
            self._store.mark_error(job_id, owner_id, result.failure.message)
            return Err(result.failure)
        contract = result.value.to_contract()
        self._store.mark_ready(job_id, owner_id, contract)
        return Ok(JobOutcome(job_id=job_id, result=contract))
