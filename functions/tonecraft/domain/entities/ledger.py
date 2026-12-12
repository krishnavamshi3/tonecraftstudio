"""Append-only credit ledger entry (mirrors firestore.rules creditLedger)."""

from __future__ import annotations

from dataclasses import dataclass


@dataclass(frozen=True)
class LedgerEntry:
    owner_id: str
    project_id: str
    project_title: str
    action: str
    model: str
    credits: int
    estimated_usd: float
