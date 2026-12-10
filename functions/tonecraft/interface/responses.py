"""Shared HTTP mapping for handlers (failure -> status + body)."""

from __future__ import annotations

from ..domain.failures import Failure


def error_response(failure: Failure) -> tuple[int, dict[str, object]]:
    return failure.http_status, {"error": failure.message, "code": failure.code}
