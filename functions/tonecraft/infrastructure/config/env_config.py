"""Reads configuration from the environment (Secret Manager in prod, .env in the
emulator). Implements StudioConfigPort. Never logs secret values."""

from __future__ import annotations

import os
from dataclasses import dataclass

from ...domain.entities.studio_status import StudioModels
from ...domain.entities.youtube import YoutubeConfig
from ...domain.ports import StudioConfigPort
from ..ai.models import default_models

_MINUTE = 60
_DAY = 86_400


def fake_ai_enabled() -> bool:
    """True when USE_FAKE_AI is set. Honoured ONLY inside the Functions emulator
    (FUNCTIONS_EMULATOR=true); anywhere else it is a hard error so a deployed
    function can never silently serve fake AI output."""
    if os.environ.get("USE_FAKE_AI", "").strip().lower() not in ("1", "true", "yes"):
        return False
    if os.environ.get("FUNCTIONS_EMULATOR", "").strip().lower() != "true":
        raise RuntimeError("USE_FAKE_AI is only allowed in the Functions emulator.")
    return True


class EnvStudioConfig(StudioConfigPort):
    def is_gemini_configured(self) -> bool:
        if fake_ai_enabled():
            return True  # fakes need no key; keep /status green in the emulator
        key = os.environ.get("GEMINI_API_KEY", "").strip()
        # Treat the placeholder from .env.example as "not configured".
        return bool(key) and key != "YOUR_GEMINI_API_KEY"

    def active_models(self) -> StudioModels:
        return default_models()


@dataclass(frozen=True)
class RateLimitConfig:
    """Configured Gemini request-count caps. Each limit is a request count per
    window; `0` (the default) disables that dimension — mirroring BudgetGuard's
    "no cap" semantics, so rate limiting is opt-in per environment.

    - `global_rpm`: requests/minute across all users and models (the primary
      provider-429 shield).
    - `user_rpm` / `user_rpd`: requests/minute and requests/day per user
      (fairness + an abuse/cost cap)."""

    global_rpm: int = 0
    user_rpm: int = 0
    user_rpd: int = 0

    @property
    def any_enabled(self) -> bool:
        return self.global_rpm > 0 or self.user_rpm > 0 or self.user_rpd > 0


def _int_env(name: str) -> int:
    """Reads a non-negative int env var; blank/invalid/negative -> 0 (disabled)."""
    raw = os.environ.get(name, "").strip()
    if not raw:
        return 0
    try:
        value = int(raw)
    except ValueError:
        return 0
    return value if value > 0 else 0


def rate_limit_config_from_env() -> RateLimitConfig:
    return RateLimitConfig(
        global_rpm=_int_env("GEMINI_RL_GLOBAL_RPM"),
        user_rpm=_int_env("GEMINI_RL_USER_RPM"),
        user_rpd=_int_env("GEMINI_RL_USER_RPD"),
    )


def youtube_publishing_enabled() -> bool:
    """Master switch for uploading to YouTube. Off unless YOUTUBE_PUBLISH_ENABLED=true;
    while off, the YouTube functions are not even deployed (see main.py)."""
    return os.environ.get("YOUTUBE_PUBLISH_ENABLED", "").strip().lower() == "true"


def youtube_config_from_env() -> YoutubeConfig:
    """YouTube publishing settings (Secret Manager in prod, .env in the emulator).
    An empty state secret means publishing is not set up: the connect call says so."""
    bucket = os.environ.get("STORAGE_BUCKET", "").strip()
    complete = youtube_publishing_enabled() and all(
        os.environ.get(name, "").strip()
        for name in (
            "YOUTUBE_STATE_SECRET",
            "YOUTUBE_CLIENT_ID",
            "YOUTUBE_CLIENT_SECRET",
            "YOUTUBE_REDIRECT_URI",
        )
    )
    return YoutubeConfig(
        state_secret=os.environ.get("YOUTUBE_STATE_SECRET", "").strip() if complete else "",
        outputs_prefix=f"https://storage.googleapis.com/{bucket}/outputs/" if bucket else "",
    )

