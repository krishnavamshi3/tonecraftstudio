"""Structured logging + basic metrics for the Functions backend.

Cloud Logging turns a single-line JSON record written to stdout into a
structured log entry (the reserved `severity`/`message` keys plus arbitrary
`jsonPayload` fields). Log-based metrics in Cloud Monitoring are then built from
those fields — request count, error rate, p50/p95 latency, credits spent — so
"structured logs" and "basic metrics" are the same emission here. See
docs/reference/observability.md for the metric filters and error budgets.
"""

from __future__ import annotations

from .request_metrics import (
    build_request_record,
    emit,
    log_request,
    outcome_for_status,
)

__all__ = [
    "build_request_record",
    "emit",
    "log_request",
    "outcome_for_status",
]
