"""RateLimitGuard: refuses a Gemini call before it reaches the provider when a
configured usage window is full. Uses the in-memory fixed-window counter (no live
Firestore) and a controllable clock so window rollover is deterministic."""

from __future__ import annotations

from tonecraft.application.frames.generate_frame_use_case import (
    GenerateFrameRequest,
    GenerateFrameUseCase,
)
from tonecraft.application.ratelimit.rate_limit_guard import RateLimitGuard
from tonecraft.domain.entities.authenticated_user import AuthenticatedUser
from tonecraft.domain.failures import RateLimitFailure
from tonecraft.domain.result import Err, Ok
from tonecraft.infrastructure.ai.fakes.image_fake import FakeImageGenerator
from tonecraft.infrastructure.config.env_config import (
    RateLimitConfig,
    rate_limit_config_from_env,
)
from tonecraft.infrastructure.media.fakes import InMemoryMediaFetch
from tonecraft.infrastructure.persistence.fakes import (
    InMemoryLedger,
    InMemoryUsageCounter,
)
from tonecraft.infrastructure.storage.fakes import InMemoryImageStorage
from tonecraft.interface.responses import error_response

USER_A = "uid-a"
USER_B = "uid-b"
MODEL = "gemini-4-hydrogen"


class _Clock:
    """A movable test clock (seconds). `guard` reads it via `now`."""

    def __init__(self, start: float = 1_000_000.0) -> None:
        self.t = start

    def __call__(self) -> float:
        return self.t

    def advance(self, seconds: float) -> None:
        self.t += seconds


def _guard(config: RateLimitConfig, *, clock: _Clock | None = None):
    clock = clock or _Clock()
    counter = InMemoryUsageCounter()
    guard = RateLimitGuard(counter, config, now=clock)
    return guard, counter, clock


def _reserve(guard, *, owner=USER_A, model=MODEL):
    return guard.check_and_reserve(owner_id=owner, model=model)


# --- No caps ------------------------------------------------------------------
def test_no_limits_configured_always_passes():
    guard, counter, _ = _guard(RateLimitConfig())  # all 0 -> disabled
    for _ in range(50):
        assert _reserve(guard) is None
    # Nothing was reserved: a disabled guard touches no counter.
    assert counter.counts == {}


def test_zero_is_disabled_but_other_dimensions_still_enforced():
    guard, _, _ = _guard(RateLimitConfig(global_rpm=0, user_rpm=2, user_rpd=0))
    assert _reserve(guard) is None
    assert _reserve(guard) is None
    assert isinstance(_reserve(guard), RateLimitFailure)


# --- Under / at / over a single limit ----------------------------------------
def test_under_limit_passes_and_increments():
    guard, counter, _ = _guard(RateLimitConfig(user_rpm=3))
    assert _reserve(guard) is None
    assert _reserve(guard) is None
    # Two reservations recorded in the one per-user-per-minute bucket.
    assert sum(counter.counts.values()) == 2


def test_at_and_over_limit_is_refused_with_retry_hint():
    guard, _, _ = _guard(RateLimitConfig(user_rpm=2))
    assert _reserve(guard) is None  # 1
    assert _reserve(guard) is None  # 2 (at the cap, still allowed)
    denied = _reserve(guard)  # 3 -> over
    assert isinstance(denied, RateLimitFailure)
    assert denied.http_status == 429
    assert denied.code == "rate_limited"
    assert denied.retry_after_seconds > 0
    assert str(denied.retry_after_seconds) in denied.message


def test_a_refused_call_does_not_consume_a_slot():
    # limit 1: the 2nd call is refused; a 3rd in the same window is still refused
    # (the refusal did not itself count, but the window stays full).
    guard, counter, _ = _guard(RateLimitConfig(user_rpm=1))
    assert _reserve(guard) is None
    assert isinstance(_reserve(guard), RateLimitFailure)
    assert sum(counter.counts.values()) == 1  # only the successful reserve counted
    assert isinstance(_reserve(guard), RateLimitFailure)
    assert sum(counter.counts.values()) == 1


# --- Window rollover ----------------------------------------------------------
def test_window_rollover_resets_the_counter():
    clock = _Clock()
    guard, _, _ = _guard(RateLimitConfig(user_rpm=1), clock=clock)
    assert _reserve(guard) is None
    assert isinstance(_reserve(guard), RateLimitFailure)
    clock.advance(61)  # past the 60s window
    assert _reserve(guard) is None  # new bucket -> allowed again


def test_daily_window_survives_minute_rollovers():
    clock = _Clock()
    guard, _, _ = _guard(RateLimitConfig(user_rpd=2), clock=clock)
    assert _reserve(guard) is None
    clock.advance(120)  # 2 minutes later, same day
    assert _reserve(guard) is None  # 2nd of the day
    clock.advance(120)
    assert isinstance(_reserve(guard), RateLimitFailure)  # 3rd -> over daily cap


# --- Multi-dimension ----------------------------------------------------------
def test_per_user_limit_isolates_users():
    guard, _, _ = _guard(RateLimitConfig(user_rpm=1))
    assert _reserve(guard, owner=USER_A) is None
    assert isinstance(_reserve(guard, owner=USER_A), RateLimitFailure)
    # A different user has their own bucket and is unaffected.
    assert _reserve(guard, owner=USER_B) is None


def test_global_limit_counts_across_users():
    guard, _, _ = _guard(RateLimitConfig(global_rpm=2))
    assert _reserve(guard, owner=USER_A) is None
    assert _reserve(guard, owner=USER_B) is None
    # Global cap reached regardless of which user makes the 3rd call.
    assert isinstance(_reserve(guard, owner=USER_A), RateLimitFailure)


def test_global_limit_counts_across_models():
    guard, _, _ = _guard(RateLimitConfig(global_rpm=2))
    assert _reserve(guard, model="model-x") is None
    assert _reserve(guard, model="model-y") is None
    assert isinstance(_reserve(guard, model="model-z"), RateLimitFailure)


def test_user_minute_trips_before_global_when_both_set():
    # user_rpm=1 is tighter than global_rpm=5; the per-minute dimension (labelled)
    # is what the message names.
    guard, _, _ = _guard(RateLimitConfig(global_rpm=5, user_rpm=1))
    assert _reserve(guard) is None
    denied = _reserve(guard)
    assert isinstance(denied, RateLimitFailure)
    assert "per-minute" in denied.message


def test_global_breach_reported_as_service_limit():
    guard, _, _ = _guard(RateLimitConfig(global_rpm=1, user_rpm=5))
    assert _reserve(guard) is None
    denied = _reserve(guard, owner=USER_B)  # global full, user B still has room
    assert isinstance(denied, RateLimitFailure)
    assert "service" in denied.message


# --- Counter bucketing --------------------------------------------------------
def test_in_memory_counter_fixed_window_bucketing():
    counter = InMemoryUsageCounter()
    # Bucket index = epoch // 60, so 960..1019 is one 60s bucket. Two reservations
    # in it at limit 2 -> both allowed, a 3rd in the same bucket refused.
    assert counter.try_reserve("s|rpm", 2, 60, 1000).allowed
    assert counter.try_reserve("s|rpm", 2, 60, 1010).allowed  # same bucket (16)
    assert not counter.try_reserve("s|rpm", 2, 60, 1019).allowed
    # Next window (bucket 17 starts at 1020): a fresh bucket, allowed again.
    assert counter.try_reserve("s|rpm", 2, 60, 1020).allowed


def test_in_memory_counter_retry_after_is_time_to_window_end():
    counter = InMemoryUsageCounter()
    counter.try_reserve("s|rpm", 1, 60, 1000)  # bucket covers 960..1020
    blocked = counter.try_reserve("s|rpm", 1, 60, 1000)
    assert not blocked.allowed
    assert blocked.retry_after_seconds == 20  # 1020 - 1000


# --- Config parsing -----------------------------------------------------------
def test_config_from_env_reads_ints(monkeypatch):
    monkeypatch.setenv("GEMINI_RL_GLOBAL_RPM", "120")
    monkeypatch.setenv("GEMINI_RL_USER_RPM", "10")
    monkeypatch.setenv("GEMINI_RL_USER_RPD", "500")
    cfg = rate_limit_config_from_env()
    assert (cfg.global_rpm, cfg.user_rpm, cfg.user_rpd) == (120, 10, 500)
    assert cfg.any_enabled


def test_config_from_env_defaults_off(monkeypatch):
    for key in ("GEMINI_RL_GLOBAL_RPM", "GEMINI_RL_USER_RPM", "GEMINI_RL_USER_RPD"):
        monkeypatch.delenv(key, raising=False)
    cfg = rate_limit_config_from_env()
    assert cfg == RateLimitConfig()
    assert not cfg.any_enabled


def test_config_from_env_treats_invalid_or_negative_as_off(monkeypatch):
    monkeypatch.setenv("GEMINI_RL_GLOBAL_RPM", "not-a-number")
    monkeypatch.setenv("GEMINI_RL_USER_RPM", "-5")
    monkeypatch.setenv("GEMINI_RL_USER_RPD", "  ")
    cfg = rate_limit_config_from_env()
    assert cfg == RateLimitConfig()


# --- HTTP mapping -------------------------------------------------------------
def test_error_response_surfaces_429_and_retry_after():
    failure = RateLimitFailure("slow down", retry_after_seconds=42)
    status, body = error_response(failure)
    assert status == 429
    assert body["code"] == "rate_limited"
    assert body["retryAfterSeconds"] == 42


# --- End-to-end wiring (frame/image use case) --------------------------------
_USER = AuthenticatedUser("uid-1", "creator@example.com", True)


def _frame_use_case(config: RateLimitConfig, clock: _Clock | None = None):
    image = FakeImageGenerator()
    storage = InMemoryImageStorage()
    ledger = InMemoryLedger()
    limiter = RateLimitGuard(
        InMemoryUsageCounter(), config, now=clock or _Clock()
    )
    use_case = GenerateFrameUseCase(
        image,
        storage,
        InMemoryMediaFetch(data=b"i", mime_type="image/png"),
        ledger,
        None,  # no budget guard in this test
        limiter,
    )
    return use_case, image, storage, ledger


def _frame_request() -> GenerateFrameRequest:
    return GenerateFrameRequest(
        scene_id="scene_1",
        scene_index=1,
        scene_title="Opening",
        section_type="Intro",
        visual_prompt="Luna on a hill.",
        tier="draft",
        project_id="proj_abc123",
    )


def test_use_case_refuses_over_limit_before_generation():
    # user_rpm=1: first call generates, second is refused before the image call.
    use_case, image, storage, ledger = _frame_use_case(RateLimitConfig(user_rpm=1))

    first = use_case.execute(_frame_request(), _USER)
    assert isinstance(first, Ok)
    assert image.last_request is not None
    assert len(ledger.entries) == 1

    second = use_case.execute(_frame_request(), _USER)
    assert isinstance(second, Err)
    assert isinstance(second.failure, RateLimitFailure)
    # No second generation, storage write, or ledger charge occurred.
    assert len(storage.saved) == 1
    assert len(ledger.entries) == 1


def test_use_case_without_limiter_is_unrestricted():
    image = FakeImageGenerator()
    storage = InMemoryImageStorage()
    ledger = InMemoryLedger()
    use_case = GenerateFrameUseCase(
        image, storage, InMemoryMediaFetch(data=b"i", mime_type="image/png"), ledger
    )
    for _ in range(5):
        assert isinstance(use_case.execute(_frame_request(), _USER), Ok)
