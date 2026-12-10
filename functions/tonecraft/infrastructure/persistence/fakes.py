"""In-memory ledger (tests)."""

from __future__ import annotations

from ...domain.entities.ledger import LedgerEntry
from ...domain.ports import LedgerPort


class InMemoryLedger(LedgerPort):
    def __init__(self) -> None:
        self.entries: list[LedgerEntry] = []

    def append(self, entry: LedgerEntry) -> None:
        self.entries.append(entry)
