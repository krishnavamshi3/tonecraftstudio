"""Handler for the starting-frame generation function. Verifies the ID token +
allowlist, unpacks the scene/characters payload, then runs the use case."""

from __future__ import annotations

from typing import Any

from ..application.frames.generate_frame_use_case import (
    FrameCharacter,
    GenerateFrameRequest,
)
from ..container import Container
from ..domain.entities.job import JobType
from ..domain.result import Err
from .parsing import locations_from
from .responses import error_response


def handle_generate_frame(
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

    request = GenerateFrameRequest(
        scene_id=str(scene.get("id") or ""),
        scene_index=int(_as_num(scene.get("index")) or 0),
        scene_title=str(scene.get("title") or ""),
        section_type=str(scene.get("sectionType") or "Verse"),
        visual_prompt=str(scene.get("visualPrompt") or ""),
        camera_motion=str(scene.get("cameraMotion") or ""),
        ideation_notes=str(scene.get("ideationNotes") or ""),
        character_ids=character_ids,
        singing_character_id=_opt_str(scene.get("singingCharacterId")),
        draft_frame_url=_opt_str(scene.get("draftFrameUrl")),
        final_frame_url=_opt_str(scene.get("finalFrameUrl")),
        tier="final" if body.get("tier") == "final" else "draft",
        aspect_ratio="9:16" if body.get("aspectRatio") == "9:16" else "16:9",
        image_model=_opt_str(body.get("imageModel")),
        image_size=_opt_str(body.get("imageSize")),
        reprompt_instruction=_opt_str(body.get("repromptInstruction")),
        use_current_frame_as_base=body.get("useCurrentFrameAsBase") is True,
        visual_style=str(body.get("visualStyle") or "3D Stop-Motion Felt Storybook"),
        project_title=str(body.get("projectTitle") or "Nursery Rhyme Project"),
        world_bible=world_bible,
        prev_scene_title=_opt_str(prev.get("title")),
        prev_draft_frame_url=_opt_str(prev.get("draftFrameUrl")),
        prev_final_frame_url=_opt_str(prev.get("finalFrameUrl")),
        characters=characters,
        locations=locations_from(body.get("locations")),
        location_tag=_opt_str(scene.get("locationTag")),
        project_id=_opt_str(body.get("projectId")),
    )

    # Long job: write a watchable `jobs/{jobId}` doc around the generation
    # (ARCHITECTURE §6). The response carries the job id plus the frame result,
    # so a client can either read the result inline or watch the job doc.
    use_case = container.generate_frame_use_case()
    outcome = container.job_coordinator().run(
        owner_id=user.uid,
        project_id=request.project_id or "project",
        job_type=JobType.FRAME,
        scene_id=request.scene_id,
        work=lambda: use_case.execute(request, user),
    )
    if isinstance(outcome, Err):
        return error_response(outcome.failure)
    return 200, outcome.value.to_contract()


def _to_character(c: dict[str, Any]) -> FrameCharacter:
    refs = c.get("referenceImages")
    all_refs = (
        tuple(str(r) for r in refs if isinstance(r, str) and r)
        if isinstance(refs, list)
        else ()
    )
    first_ref = all_refs[0] if all_refs else ""
    return FrameCharacter(
        id=str(c.get("id") or ""),
        name=str(c.get("name") or ""),
        role=str(c.get("role") or ""),
        style_dna=str(c.get("styleDna") or ""),
        reference_image_url=first_ref,
        reference_image_urls=all_refs,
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
