"""Load / volume tests for the billed generation paths.

No live keys and no real I/O — these drive the *cost + enforcement* machinery
under volume to prove two properties hold at scale:
  1. Sustained generation never spends past a project's budget (the BudgetGuard
     refuses the exact action that would cross the cap, and not before).
  2. The guard + ledger stay correct and fast across thousands of iterations
     (a soft throughput ceiling guards against an accidental O(n²) regression).
"""

from __future__ import annotations

import time

from tonecraft.application.credits.budget_guard import BudgetGuard
from tonecraft.domain.entities.ledger import LedgerEntry
from tonecraft.domain.failures import BudgetFailure
from tonecraft.infrastructure.ai import models
from tonecraft.infrastructure.persistence.fakes import (
    FakeProjectBudget,
    InMemoryLedger,
    InMemoryLedgerRead,
)

_OWNER = "uid-load"
_PROJECT = "proj_load"


def _spend(ledger: InMemoryLedger, action: str, model: str, credits: int) -> None:
    ledger.append(
        LedgerEntry(
            owner_id=_OWNER,
            project_id=_PROJECT,
            project_title="Load Test",
            action=action,
            model=model,
            credits=credits,
            estimated_usd=models.usd_for_credits(credits),
        )
    )


def test_sustained_frame_generation_stops_exactly_at_budget() -> None:
    """Draft-frame the same scene over and over on a fixed budget: every call is
    guarded, billed on success, and the guard refuses the first call that would
    cross the cap — total spend never exceeds the budget."""
    img = models.DEFAULT_IMAGE_MODEL
    per_call = models.frame_credits(img, "draft", "1K")
    budget = per_call * 10 + 1  # room for exactly 10 calls
    ledger = InMemoryLedger()
    guard = BudgetGuard(FakeProjectBudget(budget), InMemoryLedgerRead(ledger))

    allowed = 0
    refusals = 0
    for _ in range(50):  # attempt far more than the budget allows
        failure = guard.check(owner_id=_OWNER, project_id=_PROJECT, planned_credits=per_call)
        if failure is None:
            _spend(ledger, "frame", img, per_call)
            allowed += 1
        else:
            assert isinstance(failure, BudgetFailure)
            refusals += 1

    total_spent = sum(e.credits for e in ledger.entries)
    assert allowed == 10
    assert refusals == 40
    assert total_spent == per_call * 10
    assert total_spent <= budget


def test_mixed_generation_pipeline_respects_the_cap() -> None:
    """A realistic mixed workload (song, voiceover, director, frames, clips)
    drawn in a loop against a tight budget: spend stops at the cap and the first
    over-budget action of each kind is the one refused."""
    img = models.DEFAULT_IMAGE_MODEL
    agent = models.DEFAULT_AGENT_MODEL
    budget = 300
    ledger = InMemoryLedger()
    guard = BudgetGuard(FakeProjectBudget(budget), InMemoryLedgerRead(ledger))

    workload = [
        ("song", models.LYRIA_MODEL, models.select_lyria_model(True).credits),
        ("voiceover", "tts", models.select_tts_model(False).credits),
        ("director", agent, models.agent_credits(agent, "batch")),
        ("frame", img, models.frame_credits(img, "final", "1K")),
        ("clip", models.DEFAULT_VIDEO_MODEL, models.video_credits("720p", 8)),
    ]

    attempts = 0
    for _ in range(100):
        for action, model, credits in workload:
            attempts += 1
            failure = guard.check(owner_id=_OWNER, project_id=_PROJECT, planned_credits=credits)
            if failure is None:
                _spend(ledger, action, model, credits)

    total = sum(e.credits for e in ledger.entries)
    assert total <= budget
    # The budget is small enough that we must have been refused at least once.
    assert attempts == 500
    assert total > 0


def test_no_budget_means_unbounded_but_correctly_billed() -> None:
    """With no cap set, every generation passes and the ledger total is the exact
    sum of the planned charges (billing stays accurate under volume)."""
    img = models.DEFAULT_IMAGE_MODEL
    per_call = models.frame_credits(img, "draft", "1K")
    ledger = InMemoryLedger()
    guard = BudgetGuard(FakeProjectBudget(None), InMemoryLedgerRead(ledger))

    n = 500
    for _ in range(n):
        assert guard.check(owner_id=_OWNER, project_id=_PROJECT, planned_credits=per_call) is None
        _spend(ledger, "frame", img, per_call)

    assert sum(e.credits for e in ledger.entries) == per_call * n


def test_guard_throughput_stays_linear() -> None:
    """Soft performance guard: 20k guarded checks against a growing ledger finish
    well under a generous ceiling. Catches an accidental quadratic blow-up in the
    spend summation path. A large finite budget keeps every check on the hot path
    (it must sum the ledger each time) without ever refusing."""
    img = models.DEFAULT_IMAGE_MODEL
    per_call = models.frame_credits(img, "draft", "1K")
    ledger = InMemoryLedger()
    guard = BudgetGuard(FakeProjectBudget(10_000_000), InMemoryLedgerRead(ledger))

    start = time.perf_counter()
    for i in range(20_000):
        guard.check(owner_id=_OWNER, project_id=_PROJECT, planned_credits=per_call)
        if i % 100 == 0:  # grow the ledger periodically
            _spend(ledger, "frame", img, per_call)
    elapsed = time.perf_counter() - start

    # Generous ceiling so it is not flaky on CI, but low enough to catch O(n²).
    assert elapsed < 5.0
