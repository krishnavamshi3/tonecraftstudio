"""AI model catalog — DATA, not logic. Ported from legacy/web-ts/src/lib/models.ts.

Model ids, tiers, credits, and capabilities live here so business code never
branches on a model id. Legacy/aliased ids are mapped to real provider ids in
each adapter's config (see docs/AI_MODEL_ADAPTERS.md). Expanded per phase.
"""

from __future__ import annotations

from ...domain.entities.studio_status import StudioModels

# Defaults mirror legacy DEFAULT_* constants in models.ts.
DEFAULT_AGENT_MODEL = "gemini-3.5-flash-lite"
DEFAULT_TRANSCRIPTION_MODEL = "gemini-3.5-flash-lite"
DEFAULT_PLANNER_MODEL = "gemini-3.5-flash-lite"
DEFAULT_DRAFT_IMAGE_MODEL = "gemini-3.1-flash-lite-image"
DEFAULT_IMAGE_MODEL = "gemini-3.1-flash-lite-image"
DEFAULT_VIDEO_MODEL = "gemini-omni-1.2-flash"


def default_models() -> StudioModels:
    return StudioModels(
        agent=DEFAULT_AGENT_MODEL,
        transcription=DEFAULT_TRANSCRIPTION_MODEL,
        planner=DEFAULT_PLANNER_MODEL,
        draft_image=DEFAULT_DRAFT_IMAGE_MODEL,
        image=DEFAULT_IMAGE_MODEL,
        video=DEFAULT_VIDEO_MODEL,
    )
