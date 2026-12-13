"""Handler for the scene-recommendation function (the AI director). Verifies the
ID token + allowlist, resolves the active cast, then runs the use case."""

from __future__ import annotations

from typing import Any

from ..application.scenes.recommend_scenes_use_case import (
    RecommendScenesRequest,
    resolve_active_cast,
)
from ..container import Container
from ..domain.entities.scene import CastMember
from ..domain.result import Err
from .parsing import locations_from
from .responses import error_response


def handle_recommend_scenes(
    container: Container, bearer: str | None, body: dict[str, Any]
) -> tuple[int, dict[str, object]]:
    auth = container.authorize_use_case().authorize(bearer)
    if isinstance(auth, Err):
        return error_response(auth.failure)
    user = auth.value

    audio_raw = body.get("audio")
    audio: dict[str, Any] = audio_raw if isinstance(audio_raw, dict) else {}

    characters_raw = body.get("characters")
    all_characters = (
        [_to_cast(c) for c in characters_raw if isinstance(c, dict)]
        if isinstance(characters_raw, list)
        else []
    )
    cast_ids_raw = body.get("castCharacterIds")
    cast_ids = (
        [str(c) for c in cast_ids_raw] if isinstance(cast_ids_raw, list) else []
    )
    active_cast = resolve_active_cast(all_characters, cast_ids)

    request = RecommendScenesRequest(
        audio_url=str(audio.get("url") or ""),
        audio_mime_type=str(audio.get("mimeType") or "audio/mpeg"),
        audio_duration_sec=_as_float(audio.get("durationSec")),
        production_flow=str(body.get("productionFlow") or "song_lyrics"),
        script_text=str(body.get("scriptText") or ""),
        transcript_text=str(body.get("transcriptText") or ""),
        concept=str(body.get("concept") or ""),
        visual_style=str(body.get("visualStyle") or "3D Stop-Motion Felt Storybook"),
        target_age=str(body.get("targetAge") or "Toddlers 2–5 yrs"),
        vocal_mode=str(body.get("vocalMode") or "mixed"),
        narration_mode=str(body.get("narrationMode") or "mixed"),
        cast=tuple(active_cast),
        locations=locations_from(body.get("locations")),
        title=str(body.get("title") or "ToneCraft Video"),
        agent_model=_opt_str(body.get("agentModel")),
        project_id=_opt_str(body.get("projectId")),
    )

    result = container.recommend_scenes_use_case().execute(request, user)
    if isinstance(result, Err):
        return error_response(result.failure)
    return 200, result.value.to_contract()


def _to_cast(c: dict[str, Any]) -> CastMember:
    return CastMember(
        id=str(c.get("id") or ""),
        name=str(c.get("name") or ""),
        role=str(c.get("role") or ""),
        style_dna=str(c.get("styleDna") or ""),
        tag=str(c.get("tag") or ""),
    )


def _as_float(value: Any) -> float:
    try:
        return float(value)
    except (TypeError, ValueError):
        return 0.0


def _opt_str(value: Any) -> str | None:
    if value is None:
        return None
    text = str(value).strip()
    return text or None
