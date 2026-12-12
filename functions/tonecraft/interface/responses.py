"""Shared HTTP mapping for handlers (failure -> status + body)."""

from __future__ import annotations

from ..domain.failures import Failure, RateLimitFailure


def error_response(failure: Failure) -> tuple[int, dict[str, object]]:
    body: dict[str, object] = {"error": failure.message, "code": failure.code}
    # Surface the retry hint on rate-limit refusals so the client can degrade
    # gracefully ("try again in Ns") instead of showing an opaque error.
    if isinstance(failure, RateLimitFailure):
        body["retryAfterSeconds"] = failure.retry_after_seconds
    return failure.http_status, body
