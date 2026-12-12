"""Server-side Gemini rate-limit enforcement. Before a Gemini call runs, the
guard atomically reserves a slot in each configured usage window (global
requests/minute, per-user requests/minute, per-user requests/day). If any window
is already full it returns a RateLimitFailure so the caller can refuse the action
*before* a provider request is made — a clean 429 instead of a hard provider
quota error.

No limits configured (all 0) means no cap — the guard passes. This mirrors
`BudgetGuard`: an application-layer policy that reads durable state through a port
and returns a typed Failure before any paid call. Counters are reserved through
`UsageCounterPort`; the Firestore adapter makes them shared across function
instances so a *global* cap is not multiplied by the instance count.
"""

from __future__ import annotations

import time
from collections.abc import Callable
from dataclasses import dataclass

from ...domain.failures import Failure, RateLimitFailure
from ...domain.ports import UsageCounterPort
from ...infrastructure.config.env_config import RateLimitConfig

_MINUTE = 60
_DAY = 86_400


@dataclass(frozen=True)
class _Dimension:
    """One window to enforce: a counter scope, its request limit, and its window
    length. `label` names the dimension in the refusal message."""

    scope: str
    limit: int
    window_seconds: int
    label: str


class RateLimitGuard:
    def __init__(
        self,
        counter: UsageCounterPort,
        config: RateLimitConfig,
        *,
        now: Callable[[], float] = time.time,
    ) -> None:
        self._counter = counter
        self._config = config
        self._now = now

    def _dimensions(self, owner_id: str, model: str) -> list[_Dimension]:
        """The enabled windows for this call. `model` is carried in each scope so
        counters are per-model-ready; today's limits aggregate across models by
        using a fixed `*` model segment, so enabling a per-model cap later is a
        config change, not a redesign."""
        cfg = self._config
        owner = owner_id or "anon"
        dims: list[_Dimension] = []
        if cfg.global_rpm > 0:
            dims.append(
                _Dimension(
                    scope="global|*|rpm",
                    limit=cfg.global_rpm,
                    window_seconds=_MINUTE,
                    label="service",
                )
            )
        if cfg.user_rpm > 0:
            dims.append(
                _Dimension(
                    scope=f"user:{owner}|*|rpm",
                    limit=cfg.user_rpm,
                    window_seconds=_MINUTE,
                    label="per-minute",
                )
            )
        if cfg.user_rpd > 0:
            dims.append(
                _Dimension(
                    scope=f"user:{owner}|*|rpd",
                    limit=cfg.user_rpd,
                    window_seconds=_DAY,
                    label="daily",
                )
            )
        return dims

    def check_and_reserve(self, *, owner_id: str, model: str) -> Failure | None:
        """Atomically reserve one request slot in every enabled window. Returns a
        RateLimitFailure on the first breached window (reserving nothing further),
        else None. Reservations already taken for earlier windows in the same call
        are left in place; a fixed window drains them on its own rollover, so a
        burst that trips the last window does not durably over-count the others."""
        dims = self._dimensions(owner_id, model)
        if not dims:
            return None

        now_epoch = int(self._now())
        for dim in dims:
            result = self._counter.try_reserve(
                dim.scope, dim.limit, dim.window_seconds, now_epoch
            )
            if not result.allowed:
                retry = result.retry_after_seconds
                return RateLimitFailure(
                    f"The {dim.label} Gemini usage limit was reached. Please try "
                    f"again in {retry} second{'s' if retry != 1 else ''}.",
                    retry_after_seconds=retry,
                )
        return None
