"""AI model catalog — DATA, not logic. Ported from legacy/web-ts/src/lib/models.ts.

Model ids, tiers, credits, and capabilities live here so business code never
branches on a model id. Legacy/aliased ids are mapped to real provider ids in
each adapter's config (see docs/AI_MODEL_ADAPTERS.md). Expanded per phase.
"""

from __future__ import annotations

from dataclasses import dataclass

from ...domain.entities.studio_status import StudioModels

DEFAULT_IMAGE_SIZE = "1K"

# Defaults mirror legacy DEFAULT_* constants in models.ts.
DEFAULT_AGENT_MODEL = "gemini-3.5-flash-lite"
DEFAULT_TRANSCRIPTION_MODEL = "gemini-3.5-flash-lite"
DEFAULT_PLANNER_MODEL = "gemini-3.5-flash-lite"
DEFAULT_DRAFT_IMAGE_MODEL = "gemini-3.1-flash-lite-image"
DEFAULT_IMAGE_MODEL = "gemini-3.1-flash-lite-image"
DEFAULT_VIDEO_MODEL = "gemini-omni-flash-preview"


def default_models() -> StudioModels:
    return StudioModels(
        agent=DEFAULT_AGENT_MODEL,
        transcription=DEFAULT_TRANSCRIPTION_MODEL,
        planner=DEFAULT_PLANNER_MODEL,
        draft_image=DEFAULT_DRAFT_IMAGE_MODEL,
        image=DEFAULT_IMAGE_MODEL,
        video=DEFAULT_VIDEO_MODEL,
    )


# --- Credit economics (ported from legacy/web-ts/src/lib/credits.ts) ----------
USD_PER_CREDIT = 0.015

# Image credits by model + size (legacy models.ts `creditsBySize`).
_IMAGE_CREDITS: dict[str, dict[str, int]] = {
    "gemini-3.1-flash-lite-image": {"1K": 3, "2K": 3, "4K": 3},
    "gemini-3-pro-image": {"1K": 5, "2K": 7, "4K": 10},
    "gemini-nano-banana-3": {"1K": 6, "2K": 9, "4K": 12},
}
_IMAGE_MODELS = set(_IMAGE_CREDITS.keys())
# Only these models accept a configurable resolution; the lite model is 1K only.
_RESOLUTION_MODELS = {"gemini-3-pro-image", "gemini-nano-banana-3"}
_SIZES = {"1K", "2K", "4K"}


@dataclass(frozen=True)
class ImageModelSelection:
    model_id: str
    image_size: str  # '1K' | '2K' | '4K'
    credits: int


def select_image_model(
    requested_model: str | None,
    requested_size: str | None,
    *,
    quality: str | None = None,
) -> ImageModelSelection:
    """Mirror legacy /characters/generate model + size selection and credit math."""
    if requested_model in _IMAGE_MODELS:
        model = requested_model  # type: ignore[assignment]
    elif quality == "pro":
        model = "gemini-nano-banana-3"
    else:
        model = DEFAULT_IMAGE_MODEL
    assert model is not None

    supports_resolution = model in _RESOLUTION_MODELS
    if supports_resolution and requested_size in _SIZES:
        size = requested_size  # type: ignore[assignment]
    else:
        size = DEFAULT_IMAGE_SIZE
    assert size is not None

    credits = _IMAGE_CREDITS[model].get(size, _IMAGE_CREDITS[model]["1K"])
    return ImageModelSelection(model_id=model, image_size=size, credits=credits)


def usd_for_credits(credits: int) -> float:
    return round(credits * USD_PER_CREDIT, 2)


# Low-res draft starting-frame credits per image model (legacy draftCredits).
_DRAFT_FRAME_CREDITS: dict[str, int] = {
    "gemini-3.1-flash-lite-image": 2,
    "gemini-3-pro-image": 3,
    "gemini-nano-banana-3": 4,
}


def select_frame_model(requested_model: str | None, tier: str) -> str:
    """Pick the image model for a starting frame (draft vs final defaults)."""
    if requested_model in _IMAGE_MODELS:
        return requested_model  # type: ignore[return-value]
    return DEFAULT_DRAFT_IMAGE_MODEL if tier == "draft" else DEFAULT_IMAGE_MODEL


def select_frame_size(model: str, tier: str, requested_size: str | None) -> str:
    """Draft frames are always 1K; final frames honor the requested size only on
    resolution-capable models."""
    if tier == "draft":
        return "1K"
    if model in _RESOLUTION_MODELS and requested_size in _SIZES:
        return requested_size  # type: ignore[return-value]
    return DEFAULT_IMAGE_SIZE


def draft_frame_credits(model: str) -> int:
    return _DRAFT_FRAME_CREDITS.get(model, _DRAFT_FRAME_CREDITS[DEFAULT_DRAFT_IMAGE_MODEL])


def image_credits(model: str, size: str) -> int:
    profile = _IMAGE_CREDITS.get(model, _IMAGE_CREDITS[DEFAULT_IMAGE_MODEL])
    return profile.get(size, profile["1K"])


def frame_credits(model: str, tier: str, size: str) -> int:
    return draft_frame_credits(model) if tier == "draft" else image_credits(model, size)


# Agent (director/LLM) models — credits per batch vs per single scene
# (legacy models.ts `creditsPerBatch` / `creditsPerScene`).
_AGENT_MODELS: dict[str, dict[str, int]] = {
    "gemini-3.5-flash-lite": {"batch": 1, "scene": 1},
    "gemini-4-hydrogen": {"batch": 2, "scene": 1},
    "gemini-4-neon": {"batch": 4, "scene": 2},
}


def is_valid_agent_model(model: str | None) -> bool:
    return model in _AGENT_MODELS


def select_agent_model(requested: str | None) -> str:
    return requested if requested in _AGENT_MODELS else DEFAULT_AGENT_MODEL


def agent_credits(model: str, scope: str = "batch") -> int:
    profile = _AGENT_MODELS.get(model, _AGENT_MODELS[DEFAULT_AGENT_MODEL])
    return profile["scene"] if scope == "single" else profile["batch"]


# --- Song (Lyria) + Voiceover (TTS) selection (ported from server.ts) ---------
# ⚠️ LIVE GAP (Phase C, 2026-12-11 — see docs/reference/api-verification.md):
#   * No `lyria-*` model exists in the live catalog; music is only reachable via
#     the ASYNC realtime websocket `client.aio.live.music` (not generate_content).
#     The GeminiLyriaAdapter's generate_content_stream path is NOT live-usable.
#   * No `*-tts` model exists in the live catalog; `generationConfig.speechConfig`
#     is rejected (400), and the omni Interactions `response_format:{type:audio}`
#     path did not emit audio with any discoverable voice param. TTS shape is
#     doc-blocked. Both ids below are kept for the fakes/unit tests only.
VALID_TTS_VOICES = ("Kore", "Puck", "Zephyr", "Charon", "Fenrir")
_DEFAULT_VOICE = "Kore"


@dataclass(frozen=True)
class AudioModelSelection:
    model_id: str
    credits: int


def select_lyria_model(full_track: bool) -> AudioModelSelection:
    return (
        AudioModelSelection("lyria-3-pro-preview", 12)
        if full_track
        else AudioModelSelection("lyria-3-clip-preview", 6)
    )


def select_tts_model(multi_speaker: bool) -> AudioModelSelection:
    return (
        AudioModelSelection("gemini-3.8-flash-tts", 4)
        if multi_speaker
        else AudioModelSelection("gemini-3.8-flash-lite-tts", 2)
    )


def normalize_voice(name: str | None) -> str:
    return name if name in VALID_TTS_VOICES else _DEFAULT_VOICE


# --- Video (Gemini Omni) selection + credits (ported from server.ts) ----------
# creditsPerSec per resolution (legacy models.ts video profiles).
_VIDEO_CREDITS_PER_SEC = {"360p": 2, "720p": 4, "1080p": 7, "4k": 12}
_VIDEO_RESOLUTIONS = set(_VIDEO_CREDITS_PER_SEC.keys())
DEFAULT_VIDEO_RESOLUTION = "720p"
_VIDEO_MODELS = {DEFAULT_VIDEO_MODEL}


def select_video_model(requested_model: str | None) -> str:
    return requested_model if requested_model in _VIDEO_MODELS else DEFAULT_VIDEO_MODEL


def select_video_resolution(requested: str | None) -> str:
    return requested if requested in _VIDEO_RESOLUTIONS else DEFAULT_VIDEO_RESOLUTION


def clamp_video_duration(duration_sec: float, *, is_extension: bool) -> int:
    """Omni Flash: extension turns are 3..10s, fresh shots 3..15s."""
    rounded = round(duration_sec) if duration_sec else 8
    ceiling = 10 if is_extension else 15
    return max(3, min(ceiling, rounded))


def video_credits_per_sec(resolution: str) -> int:
    return _VIDEO_CREDITS_PER_SEC.get(resolution, _VIDEO_CREDITS_PER_SEC[DEFAULT_VIDEO_RESOLUTION])


def video_credits(resolution: str, duration_sec: int) -> int:
    return duration_sec * video_credits_per_sec(resolution)
