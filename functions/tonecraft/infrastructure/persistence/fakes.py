"""In-memory ledger + budget reads + job store (tests)."""

from __future__ import annotations

from dataclasses import replace

from ...domain.entities.job import Job, JobStatus
from ...domain.entities.ledger import LedgerEntry
from ...domain.ports import (
    JobStorePort,
    LedgerPort,
    LedgerReadPort,
    ProjectBudgetPort,
)


class InMemoryLedger(LedgerPort):
    def __init__(self) -> None:
        self.entries: list[LedgerEntry] = []

    def append(self, entry: LedgerEntry) -> None:
        self.entries.append(entry)


class InMemoryLedgerRead(LedgerReadPort):
    """Sums credits from a shared [InMemoryLedger], or a fixed total if given."""

    def __init__(
        self, ledger: InMemoryLedger | None = None, *, total: int | None = None
    ) -> None:
        self._ledger = ledger
        self._total = total

    def total_credits(self, owner_id: str, project_id: str) -> int:
        if self._total is not None:
            return self._total
        if self._ledger is None:
            return 0
        return sum(
            e.credits
            for e in self._ledger.entries
            if e.owner_id == owner_id and e.project_id == project_id
        )


class FakeProjectBudget(ProjectBudgetPort):
    def __init__(self, budget: float | None = None) -> None:
        self._budget = budget

    def budget_for(self, owner_id: str, project_id: str) -> float | None:
        return self._budget


class InMemoryJobStore(JobStorePort):
    """Records job lifecycle transitions so tests can assert the generating ->
    ready/error progression and the stored result/error payloads."""

    def __init__(self) -> None:
        self.jobs: dict[str, Job] = {}

    def create(self, job: Job) -> None:
        self.jobs[job.id] = job

    def mark_ready(
        self, job_id: str, owner_id: str, result: dict[str, object]
    ) -> None:
        self.jobs[job_id] = replace(
            self.jobs[job_id], status=JobStatus.READY, result=result, error=None
        )

    def mark_error(self, job_id: str, owner_id: str, message: str) -> None:
        self.jobs[job_id] = replace(
            self.jobs[job_id], status=JobStatus.ERROR, error=message
        )
