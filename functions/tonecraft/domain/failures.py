"""Typed failures. Infrastructure maps SDK/exception errors into these at the
adapter boundary; domain and application reason about failures, not exceptions.
"""

from __future__ import annotations

from dataclasses import dataclass


@dataclass(frozen=True)
class Failure:
    """Base failure. `code` is a stable machine string; `message` is surfaceable."""

    message: str
    code: str = "error"
    http_status: int = 500


@dataclass(frozen=True)
class ValidationFailure(Failure):
    code: str = "validation_error"
    http_status: int = 400


@dataclass(frozen=True)
class AuthFailure(Failure):
    code: str = "unauthenticated"
    http_status: int = 401


@dataclass(frozen=True)
class PermissionFailure(Failure):
    code: str = "permission_denied"
    http_status: int = 403


@dataclass(frozen=True)
class NotFoundFailure(Failure):
    code: str = "not_found"
    http_status: int = 404


@dataclass(frozen=True)
class ConflictFailure(Failure):
    """The target is busy / already has the requested state (e.g. a clip for this
    scene is already being generated)."""

    code: str = "in_progress"
    http_status: int = 409


@dataclass(frozen=True)
class BudgetFailure(Failure):
    code: str = "budget_exceeded"
    http_status: int = 402


@dataclass(frozen=True)
class RateLimitFailure(Failure):
    """A configured usage limit would be exceeded, so the call is refused *before*
    reaching the provider (a clean 429 instead of a hard provider quota error).
    `retry_after_seconds` is the time until the breached window resets, so the
    client can degrade gracefully (e.g. "try again in Ns")."""

    code: str = "rate_limited"
    http_status: int = 429
    retry_after_seconds: int = 0


@dataclass(frozen=True)
class ProviderFailure(Failure):
    """An upstream AI/provider error (mapped from the SDK, never leaked raw)."""

    code: str = "provider_error"
    http_status: int = 502


@dataclass(frozen=True)
class UnexpectedFailure(Failure):
    code: str = "unexpected"
    http_status: int = 500
