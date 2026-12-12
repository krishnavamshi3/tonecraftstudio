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
    ReserveResult,
    UsageCounterPort,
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


class InMemoryUsageCounter(UsageCounterPort):
    """Deterministic fixed-window counter for tests: same bucketing as the
    Firestore adapter, held in a dict keyed by (scope, window-bucket). No wall
    clock — the window bucket comes from the `now_epoch` the guard passes in, so a
    test advances time simply by passing a later epoch (window rollover)."""

    def __init__(self) -> None:
        self.counts: dict[tuple[str, int], int] = {}

    def try_reserve(
        self, scope: str, limit: int, window_seconds: int, now_epoch: int
    ) -> ReserveResult:
        bucket = now_epoch // window_seconds
        key = (f"{scope}|w{window_seconds}", bucket)
        current = self.counts.get(key, 0)
        window_end = (bucket + 1) * window_seconds
        retry_after = max(1, window_end - now_epoch)
        if current + 1 > limit:
            return ReserveResult(allowed=False, retry_after_seconds=retry_after)
        self.counts[key] = current + 1
        return ReserveResult(allowed=True)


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
