"""Server-side budget enforcement. Before a billed action runs, the guard reads
the project's optional credit budget and its ledger spend; if the planned charge
would push total spend past the budget it returns a BudgetFailure so the caller
can refuse the action *before* any paid API call is made.

No budget set (None/≤0), or no real project id, means no cap — the guard passes.
Reads are owner-scoped so a user can only pressure their own budgets."""

from __future__ import annotations

from ...domain.failures import BudgetFailure, Failure
from ...domain.ports import LedgerReadPort, ProjectBudgetPort

# Sentinel project ids used when a call is not tied to a real project doc.
_UNSCOPED = {"", "project", "vault"}


class BudgetGuard:
    def __init__(
        self, budgets: ProjectBudgetPort, ledger_read: LedgerReadPort
    ) -> None:
        self._budgets = budgets
        self._ledger_read = ledger_read

    def check(
        self,
        *,
        owner_id: str,
        project_id: str | None,
        planned_credits: int,
    ) -> Failure | None:
        """Return a BudgetFailure if [planned_credits] would exceed the project's
        budget, else None."""
        if not project_id or project_id in _UNSCOPED:
            return None
        budget = self._budgets.budget_for(owner_id, project_id)
        if budget is None or budget <= 0:
            return None

        spent = self._ledger_read.total_credits(owner_id, project_id)
        cap = int(budget)
        if spent + planned_credits > cap:
            remaining = max(0, cap - spent)
            return BudgetFailure(
                f"This action needs {planned_credits} credits but only {remaining} "
                f"of the project's {cap}-credit budget remain ({spent} already "
                "spent). Raise the project budget or free up credits to continue."
            )
        return None
