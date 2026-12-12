"""Pure builder + stdout emitter for per-request structured log records.

`build_request_record` is a pure function (no I/O) so the metric shape is
unit-tested without a running function. `emit` writes one JSON line to stdout,
which Cloud Logging ingests as a structured entry; `log_request` composes them.
"""

from __future__ import annotations

import json
import sys
from typing import Any

# Result-payload keys worth promoting to log fields (log-based metrics).
_SIGNAL_KEYS = ("creditsUsed", "modelUsed", "jobId")

# How many of the longer payloads we are willing to scan for signal keys.
_MAX_SIGNAL_SCAN = 32


def outcome_for_status(status: int) -> str:
    """Coarse outcome bucket used for the error-rate SLI."""
    if status < 400:
        return "ok"
    if status < 500:
        return "client_error"
    return "server_error"


def _severity_for_status(status: int) -> str:
    if status < 400:
        return "INFO"
    if status < 500:
        return "WARNING"
    return "ERROR"


def build_request_record(
    *,
    function: str,
    method: str,
    status: int,
    latency_ms: float,
    payload: Any = None,
) -> dict[str, Any]:
    """Build the structured record for one handled request.

    `server_error` (5xx) is the only bucket that spends the availability error
    budget; `client_error` (4xx) is a caller problem, counted separately.
    """
    outcome = outcome_for_status(status)
    record: dict[str, Any] = {
        "severity": _severity_for_status(status),
        "message": f"{function} {method} {status}",
        "logType": "request",
        "function": function,
        "method": method,
        "status": status,
        "latencyMs": round(float(latency_ms), 1),
        "outcome": outcome,
        "ok": outcome == "ok",
    }

    if isinstance(payload, dict):
        # Promote result signals (credits/model/job) so a log-based metric can
        # aggregate spend and model mix without parsing the response body.
        count = 0
        for key in _SIGNAL_KEYS:
            if count >= _MAX_SIGNAL_SCAN:
                break
            value = payload.get(key)
            if value is not None:
                record[key] = value
                count += 1
        # Surface the failure code on 4xx/5xx for the error breakdown metric.
        if status >= 400 and isinstance(payload.get("code"), str):
            record["errorCode"] = payload["code"]

    return record


def emit(record: dict[str, Any]) -> None:
    """Write one structured JSON line to stdout (Cloud Logging ingests it)."""
    # Never let telemetry raise into the request path.
    try:
        sys.stdout.write(json.dumps(record, default=str) + "\n")
        sys.stdout.flush()
    except Exception:  # pragma: no cover - defensive; logging must not fail work
        pass


def log_request(
    *,
    function: str,
    method: str,
    status: int,
    latency_ms: float,
    payload: Any = None,
) -> dict[str, Any]:
    """Build + emit a request record; returns it (handy for tests/callers)."""
    record = build_request_record(
        function=function,
        method=method,
        status=status,
        latency_ms=latency_ms,
        payload=payload,
    )
    emit(record)
    return record
