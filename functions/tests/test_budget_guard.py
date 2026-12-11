"""BudgetGuard: refuses a billed action that would exceed the project budget."""

from __future__ import annotations

from tonecraft.application.credits.budget_guard import BudgetGuard
from tonecraft.domain.entities.ledger import LedgerEntry
from tonecraft.domain.failures import BudgetFailure
from tonecraft.infrastructure.persistence.fakes import (
    FakeProjectBudget,
    InMemoryLedger,
    InMemoryLedgerRead,
)

OWNER = "uid-1"
PROJECT = "proj_abc123"


def _guard(*, budget, spent=0):
    ledger = InMemoryLedger()
    for _ in range(spent):
        ledger.append(
            LedgerEntry(
                owner_id=OWNER,
                project_id=PROJECT,
                project_title="Twinkle",
                action="charge",
                model="m",
                credits=1,
                estimated_usd=0.015,
            )
        )
    return BudgetGuard(FakeProjectBudget(budget), InMemoryLedgerRead(ledger))


def _check(guard, planned, *, project_id=PROJECT):
    return guard.check(owner_id=OWNER, project_id=project_id, planned_credits=planned)


def test_no_budget_set_passes():
    assert _check(_guard(budget=None), 9999) is None


def test_zero_or_negative_budget_is_treated_as_no_cap():
    assert _check(_guard(budget=0), 9999) is None
    assert _check(_guard(budget=-5), 9999) is None


def test_under_budget_passes():
    assert _check(_guard(budget=100, spent=40), 30) is None


def test_exactly_at_budget_passes():
    # 40 spent + 60 planned == 100 budget: allowed (not over).
    assert _check(_guard(budget=100, spent=40), 60) is None


def test_over_budget_is_refused():
    denied = _check(_guard(budget=100, spent=90), 20)
    assert isinstance(denied, BudgetFailure)
    # Message surfaces remaining + spent so the client can explain it.
    assert "10" in denied.message  # remaining
    assert "90 already" in denied.message


def test_unscoped_project_ids_bypass_the_cap():
    guard = _guard(budget=1)
    for pid in ("", "project", "vault", None):
        assert _check(guard, 9999, project_id=pid) is None


def test_fractional_budget_floors_to_whole_credits():
    # budget 10.9 -> cap 10; 10 spent + 1 planned == 11 > 10 -> refused.
    denied = _check(_guard(budget=10.9, spent=10), 1)
    assert isinstance(denied, BudgetFailure)
