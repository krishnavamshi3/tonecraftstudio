"""Handler for the per-scene video generation function. Verifies the ID token +
allowlist, unpacks the scene/previousScene/characters payload, then runs the
use case."""

from __future__ import annotations

from typing import Any

from ..application.scenes.generate_scene_use_case import (
    GenerateSceneRequest,
    SceneCharacter,
)
from ..container import Container
from ..domain.entities.job import JobType
from ..domain.result import Err
from .parsing import locations_from
from .responses import error_response


def handle_generate_scene(
    container: Container, bearer: str | None, body: dict[str, Any]
) -> tuple[int, dict[str, object]]:
    auth = container.authorize_use_case().authorize(bearer)
    if isinstance(auth, Err):
        return error_response(auth.failure)
    user = auth.value

    scene_raw = body.get("scene")
    scene: dict[str, Any] = scene_raw if isinstance(scene_raw, dict) else {}
    prev_raw = body.get("previousScene")
    prev: dict[str, Any] = prev_raw if isinstance(prev_raw, dict) else {}

    characters_raw = body.get("characters")
    characters = (
        tuple(_to_character(c) for c in characters_raw if isinstance(c, dict))
        if isinstance(characters_raw, list)
        else ()
    )
    character_ids_raw = scene.get("characterIds")
    character_ids = (
        tuple(str(c) for c in character_ids_raw)
        if isinstance(character_ids_raw, list)
        else ()
    )
    agent_memory = body.get("agentMemory")
    world_bible = (
        str(agent_memory.get("worldBible") or "")
        if isinstance(agent_memory, dict)
        else None
    )

    request = GenerateSceneRequest(
        scene_id=str(scene.get("id") or ""),
        scene_index=int(_as_num(scene.get("index")) or 0),
        visual_prompt=str(scene.get("visualPrompt") or ""),
        lyrics=str(scene.get("lyrics") or ""),
        camera_motion=str(scene.get("cameraMotion") or ""),
        animation_prompt=str(scene.get("animationPrompt") or ""),
        ideation_notes=str(scene.get("ideationNotes") or ""),
        lip_sync_intensity=str(scene.get("lipSyncIntensity") or "action_response"),
        narration_mode=str(body.get("narrationMode") or "mixed"),
        character_ids=character_ids,
        singing_character_id=_opt_str(scene.get("singingCharacterId")),
        extend_previous_scene=scene.get("extendPreviousScene") is True,
        duration_sec=_as_num(scene.get("durationSec")) or 8,
        draft_frame_url=_opt_str(scene.get("draftFrameUrl")),
        final_frame_url=_opt_str(scene.get("finalFrameUrl")),
        aspect_ratio="9:16" if body.get("aspectRatio") == "9:16" else "16:9",
        resolution=_opt_str(body.get("resolution")),
        video_model=_opt_str(body.get("videoModel")),
        visual_style=str(body.get("visualStyle") or "3D Stop-Motion Felt Storybook"),
        project_title=str(body.get("projectTitle") or "Nursery Rhyme Project"),
        world_bible=world_bible,
        characters=characters,
        locations=locations_from(body.get("locations")),
        location_tag=_opt_str(scene.get("locationTag")),
        prev_interaction_id_16x9=_opt_str(prev.get("videoInteractionId16x9")),
        prev_interaction_id_9x16=_opt_str(prev.get("videoInteractionId9x16")),
        prev_clip_url_16x9=_opt_str(prev.get("clip16x9Url")),
        prev_clip_url_9x16=_opt_str(prev.get("clip9x16Url")),
        project_id=_opt_str(body.get("projectId")),
        force=body.get("force") is True,
    )

    # Long job: wrap scene-video generation in the watchable job lifecycle
    # (ARCHITECTURE §6) — response carries the job id plus the clip result.
    use_case = container.generate_scene_use_case()
    outcome = container.job_coordinator().run(
        owner_id=user.uid,
        project_id=request.project_id or "project",
        job_type=JobType.SCENE,
        scene_id=request.scene_id,
        work=lambda: use_case.execute(request, user),
    )
    if isinstance(outcome, Err):
        return error_response(outcome.failure)
    return 200, outcome.value.to_contract()


def _to_character(c: dict[str, Any]) -> SceneCharacter:
    refs = c.get("referenceImages")
    first_ref = str(refs[0]) if isinstance(refs, list) and refs else ""
    return SceneCharacter(
        id=str(c.get("id") or ""),
        name=str(c.get("name") or ""),
        role=str(c.get("role") or ""),
        style_dna=str(c.get("styleDna") or ""),
        lip_sync_style=str(c.get("lipSyncStyle") or ""),
        reference_image_url=first_ref,
        tag=str(c.get("tag") or ""),
    )


def _as_num(value: Any) -> float:
    try:
        return float(value)
    except (TypeError, ValueError):
        return 0.0


def _opt_str(value: Any) -> str | None:
    if value is None:
        return None
    text = str(value).strip()
    return text or None
