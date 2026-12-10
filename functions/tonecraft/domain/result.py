"""A tiny Result/Either type used across all server layers.

Mirrors the client's `Result<T>` (packages/tonecraft_core). Use cases return
`Result[T]`; handlers map failures to HTTP. No raw exceptions cross layers.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass
from typing import Generic, TypeVar

from .failures import Failure

T = TypeVar("T")
R = TypeVar("R")


@dataclass(frozen=True)
class Ok(Generic[T]):
    value: T

    @property
    def is_ok(self) -> bool:
        return True


@dataclass(frozen=True)
class Err(Generic[T]):
    failure: Failure

    @property
    def is_ok(self) -> bool:
        return False


Result = Ok[T] | Err[T]


def fold(result: Result[T], on_err: Callable[[Failure], R], on_ok: Callable[[T], R]) -> R:
    """Collapse both branches to a single value."""
    if isinstance(result, Ok):
        return on_ok(result.value)
    return on_err(result.failure)
