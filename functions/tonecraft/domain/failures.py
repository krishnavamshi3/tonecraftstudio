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
class BudgetFailure(Failure):
    code: str = "budget_exceeded"
    http_status: int = 402


@dataclass(frozen=True)
class ProviderFailure(Failure):
    """An upstream AI/provider error (mapped from the SDK, never leaked raw)."""

    code: str = "provider_error"
    http_status: int = 502


@dataclass(frozen=True)
class UnexpectedFailure(Failure):
    code: str = "unexpected"
    http_status: int = 500
