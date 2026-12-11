"""Unit tests for the structured request-metrics record (pure; no Firebase)."""

from __future__ import annotations

import io
import json

from tonecraft.infrastructure.observability import (
    build_request_record,
    emit,
    log_request,
    outcome_for_status,
)


def test_outcome_buckets() -> None:
    assert outcome_for_status(200) == "ok"
    assert outcome_for_status(201) == "ok"
    assert outcome_for_status(400) == "client_error"
    assert outcome_for_status(403) == "client_error"
    assert outcome_for_status(500) == "server_error"
    assert outcome_for_status(503) == "server_error"


def test_success_record_promotes_billing_signals() -> None:
    record = build_request_record(
        function="generate_frame",
        method="POST",
        status=200,
        latency_ms=123.456,
        payload={
            "creditsUsed": 7,
            "modelUsed": "gemini-3.1-flash-lite-image",
            "jobId": "job_abc",
            "frameUrl": "https://x/y.png",
        },
    )
    assert record["severity"] == "INFO"
    assert record["outcome"] == "ok"
    assert record["ok"] is True
    assert record["status"] == 200
    assert record["latencyMs"] == 123.5  # rounded to 0.1 ms
    assert record["creditsUsed"] == 7
    assert record["modelUsed"] == "gemini-3.1-flash-lite-image"
    assert record["jobId"] == "job_abc"
    assert "errorCode" not in record


def test_client_error_record_carries_error_code_not_budget() -> None:
    record = build_request_record(
        function="admin_allowlist",
        method="POST",
        status=403,
        latency_ms=2.0,
        payload={"error": "Admin access required.", "code": "forbidden"},
    )
    assert record["severity"] == "WARNING"
    assert record["outcome"] == "client_error"
    assert record["ok"] is False
    assert record["errorCode"] == "forbidden"
    # client errors don't promote billing keys they don't have
    assert "creditsUsed" not in record


def test_server_error_is_the_budget_spending_bucket() -> None:
    record = build_request_record(
        function="generate_scene",
        method="POST",
        status=500,
        latency_ms=9000.0,
        payload={"error": "boom", "code": "provider_error"},
    )
    assert record["severity"] == "ERROR"
    assert record["outcome"] == "server_error"
    assert record["errorCode"] == "provider_error"


def test_non_dict_payload_is_tolerated() -> None:
    record = build_request_record(
        function="status",
        method="GET",
        status=200,
        latency_ms=1.0,
        payload=None,
    )
    assert record["outcome"] == "ok"
    assert "creditsUsed" not in record


def test_emit_writes_single_json_line(monkeypatch) -> None:
    buf = io.StringIO()
    monkeypatch.setattr("sys.stdout", buf)
    emit({"severity": "INFO", "message": "x", "status": 200})
    out = buf.getvalue()
    assert out.endswith("\n")
    assert out.count("\n") == 1
    parsed = json.loads(out)
    assert parsed["status"] == 200


def test_log_request_builds_and_emits(monkeypatch) -> None:
    buf = io.StringIO()
    monkeypatch.setattr("sys.stdout", buf)
    record = log_request(
        function="generate_song",
        method="POST",
        status=200,
        latency_ms=50.0,
        payload={"creditsUsed": 6, "modelUsed": "lyria-3.5"},
    )
    assert record["function"] == "generate_song"
    assert record["creditsUsed"] == 6
    emitted = json.loads(buf.getvalue())
    assert emitted["creditsUsed"] == 6
    assert emitted["modelUsed"] == "lyria-3.5"
