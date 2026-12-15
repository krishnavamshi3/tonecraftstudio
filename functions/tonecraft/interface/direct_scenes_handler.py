"""Handler for the Project Director Agent (agent-direct). Verifies the ID token
+ allowlist, rebuilds the existing timeline + cast + memory from the request,
then runs the use case."""

from __future__ import annotations

from typing import Any

from ..application.scenes.direct_scenes_use_case import DirectScenesRequest
from ..application.scenes.recommend_scenes_use_case import resolve_active_cast
from ..container import Container
from ..domain.entities.scene import (
    CastMember,
    LipSyncIntensity,
    ProjectMemory,
    ScenePlan,
    SectionType,
)
from ..domain.result import Err
from .parsing import locations_from
from .responses import error_response


def handle_direct_scenes(
    container: Container, bearer: str | None, body: dict[str, Any]
) -> tuple[int, dict[str, object]]:
    auth = container.authorize_use_case().authorize(bearer)
    if isinstance(auth, Err):
        return error_response(auth.failure)
    user = auth.value

    scenes_raw = body.get("scenes")
    scenes = tuple(
        _to_scene_plan(s)
        for s in (scenes_raw if isinstance(scenes_raw, list) else [])
        if isinstance(s, dict)
    )

    project_raw = body.get("project")
    project: dict[str, Any] = project_raw if isinstance(project_raw, dict) else {}

    characters_raw = body.get("characters")
    all_characters = (
        [_to_cast(c) for c in characters_raw if isinstance(c, dict)]
        if isinstance(characters_raw, list)
        else []
    )
    cast_ids_raw = project.get("castCharacterIds")
    cast_ids = [str(c) for c in cast_ids_raw] if isinstance(cast_ids_raw, list) else []
    active_cast = resolve_active_cast(all_characters, cast_ids)

    request = DirectScenesRequest(
        scenes=scenes,
        scope="single" if str(body.get("scope") or "all") == "single" else "all",
        target_scene_id=_opt_str(body.get("targetSceneId")),
        custom_instruction=str(body.get("customInstruction") or ""),
        cast=tuple(active_cast),
        locations=locations_from(body.get("locations")),
        existing_memory=_to_memory(project.get("agentMemory")),
        title=str(project.get("title") or "Nursery Rhyme Project"),
        visual_style=str(project.get("visualStyle") or "3D Stop-Motion Felt Storybook"),
        target_age=str(project.get("targetAge") or "Toddlers 2–5 yrs"),
        concept=str(project.get("concept") or ""),
        vocal_mode=str(project.get("vocalMode") or "mixed"),
        narration_mode=str(project.get("narrationMode") or "mixed"),
        agent_model=_opt_str(body.get("agentModel")),
        project_id=_opt_str(body.get("projectId")),
    )

    result = container.direct_scenes_use_case().execute(request, user)
    if isinstance(result, Err):
        return error_response(result.failure)
    return 200, result.value.to_contract()


def _to_scene_plan(s: dict[str, Any]) -> ScenePlan:
    char_ids = s.get("characterIds")
    singer = s.get("singingCharacterId")
    reuse = s.get("reuseSourceSceneId")
    return ScenePlan(
        id=str(s.get("id") or ""),
        index=_as_int(s.get("index")),
        title=str(s.get("title") or ""),
        start_sec=_as_int(s.get("startSec")),
        end_sec=_as_int(s.get("endSec")),
        duration_sec=_as_int(s.get("durationSec")),
        lyrics=str(s.get("lyrics") or ""),
        section_type=_as_section(s.get("sectionType")),
        character_ids=[str(c) for c in char_ids] if isinstance(char_ids, list) else [],
        singing_character_id=str(singer) if isinstance(singer, str) and singer else None,
        lip_sync_intensity=_as_lip(s.get("lipSyncIntensity")),
        visual_prompt=str(s.get("visualPrompt") or ""),
        camera_motion=str(s.get("cameraMotion") or ""),
        extend_previous_scene=bool(s.get("extendPreviousScene") or False),
        is_recommended_short=bool(s.get("isRecommendedShort") or False),
        short_reason=str(s.get("shortReason") or ""),
        include_in_short=bool(s.get("includeInShort") or False),
        reuse_source_scene_id=str(reuse) if isinstance(reuse, str) and reuse else None,
        ideation_notes=str(s.get("ideationNotes") or ""),
        location_tag=str(s.get("locationTag") or "") or None,
    )


def _to_cast(c: dict[str, Any]) -> CastMember:
    return CastMember(
        id=str(c.get("id") or ""),
        name=str(c.get("name") or ""),
        role=str(c.get("role") or ""),
        style_dna=str(c.get("styleDna") or ""),
        tag=str(c.get("tag") or ""),
    )


def _to_memory(raw: Any) -> ProjectMemory | None:
    if not isinstance(raw, dict):
        return None
    return ProjectMemory(
        world_bible=str(raw.get("worldBible") or ""),
        character_continuity=str(raw.get("characterContinuity") or ""),
        story_arc_summary=str(raw.get("storyArcSummary") or ""),
        scene_continuity_log=str(raw.get("sceneContinuityLog") or ""),
        user_directives=str(raw.get("userDirectives") or ""),
        version=_as_int(raw.get("version")),
    )


def _as_section(value: Any) -> SectionType:
    try:
        return SectionType(str(value))
    except ValueError:
        return SectionType.VERSE


def _as_lip(value: Any) -> LipSyncIntensity:
    try:
        return LipSyncIntensity(str(value))
    except ValueError:
        return LipSyncIntensity.ACTION_RESPONSE


def _as_int(value: Any) -> int:
    try:
        return int(value)
    except (TypeError, ValueError):
        return 0


def _opt_str(value: Any) -> str | None:
    if value is None:
        return None
    text = str(value).strip()
    return text or None
