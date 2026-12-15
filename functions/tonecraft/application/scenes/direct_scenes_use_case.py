# ruff: noqa: E501
"""Project Director Agent — re-direct an existing scene timeline (agent-direct).

Ported from legacy POST /api/projects/:id/agent-direct. The agent refines either
one scene (scope="single") or the whole timeline (scope="all") against a
persistent Project Memory File, honoring an optional custom instruction. Unlike
recommend-scenes it never re-times the timeline: start/end/duration/lyrics are
preserved and only the direction fields are patched.

The prompt template is kept close to the legacy verbatim (E501 ignored). The
merge/normalization (valid-cast filtering, section/lip-sync/singer resolution,
extend rules) and the memory versioning are pure and unit-tested; the Gemini
call lives behind SceneRedirectorPort.
"""

from __future__ import annotations

import json
from dataclasses import dataclass, replace

from ...domain.entities.authenticated_user import AuthenticatedUser
from ...domain.entities.ledger import LedgerEntry
from ...domain.entities.scene import (
    CastMember,
    LipSyncIntensity,
    ProjectMemory,
    RawDirectorResult,
    RawScenePatch,
    SceneDirectionResult,
    ScenePlan,
    SectionType,
)
from ...domain.failures import ProviderFailure, ValidationFailure
from ...domain.locations import LocationRef, locations_block, resolve_location_tag
from ...domain.narration import NarrationMode, parse_narration_mode
from ...domain.ports import (
    LedgerPort,
    SceneRedirectorPort,
    SceneRedirectRequest,
)
from ...domain.result import Err, Ok, Result
from ...infrastructure.ai.models import (
    agent_credits,
    select_agent_model,
    usd_for_credits,
)
from ..credits.budget_guard import BudgetGuard
from ..ratelimit.rate_limit_guard import RateLimitGuard

_DEFAULT_STYLE = "3D Stop-Motion Felt Storybook"
_SINGING = {LipSyncIntensity.FULL_SINGING, LipSyncIntensity.GENTLE_HUM}


@dataclass(frozen=True)
class DirectScenesRequest:
    scenes: tuple[ScenePlan, ...]
    scope: str = "all"
    target_scene_id: str | None = None
    custom_instruction: str = ""
    cast: tuple[CastMember, ...] = ()
    locations: tuple[LocationRef, ...] = ()
    existing_memory: ProjectMemory | None = None
    title: str = "Nursery Rhyme Project"
    visual_style: str = _DEFAULT_STYLE
    target_age: str = "Toddlers 2–5 yrs"
    concept: str = ""
    vocal_mode: str = "mixed"
    narration_mode: str = "mixed"
    agent_model: str | None = None
    project_id: str | None = None


# --- Pure helpers ------------------------------------------------------------
def default_memory(request: DirectScenesRequest) -> ProjectMemory:
    """The seed memory used when a project has no agentMemory yet (version 0, so
    the first direction pass writes v1)."""
    active_cast = list(request.cast)
    world = f'{request.visual_style or _DEFAULT_STYLE} world for "{request.title or "Nursery Rhyme"}". {request.concept or ""}'
    continuity = " | ".join(
        f"{c.name} ({c.role}): {c.style_dna[:140]}" for c in active_cast
    )
    return ProjectMemory(
        world_bible=world[:1800],
        character_continuity=continuity[:1800],
        story_arc_summary=request.concept or "Joyful rhythmic children nursery rhyme.",
        scene_continuity_log="",
        user_directives="",
        version=0,
    )


def _patch_by_id(
    patches: list[RawScenePatch],
    scenes: tuple[ScenePlan, ...],
    scope: str,
    target_index: int,
) -> dict[str, RawScenePatch]:
    by_id = {p.scene_id.strip(): p for p in patches if p.scene_id.strip()}
    # Single-scope fallback: one patch returned without a matching sceneId.
    if (
        scope == "single"
        and len(patches) == 1
        and scenes[target_index].id not in by_id
    ):
        by_id[scenes[target_index].id] = patches[0]
    return by_id


def merge_scenes(
    scenes: tuple[ScenePlan, ...],
    patches: list[RawScenePatch],
    active_cast: list[CastMember],
    vocal_mode: str,
    scope: str,
    target_index: int,
    locations: tuple[LocationRef, ...] = (),
    narration_mode: NarrationMode = NarrationMode.MIXED,
) -> list[ScenePlan]:
    valid_cast_ids = {c.id for c in active_cast}
    first_cast_id = active_cast[0].id if active_cast else None
    by_id = _patch_by_id(patches, scenes, scope, target_index)
    out: list[ScenePlan] = []

    for idx, sc in enumerate(scenes):
        patch = by_id.get(sc.id)
        if patch is None:
            out.append(sc)
            continue

        # Characters: keep only valid cast ids; never leave a scene castless.
        if patch.character_ids is not None:
            mapped = [cid for cid in patch.character_ids if cid in valid_cast_ids]
        else:
            mapped = list(sc.character_ids)
        if mapped:
            next_chars = mapped
        elif sc.character_ids:
            next_chars = list(sc.character_ids)
        else:
            next_chars = [first_cast_id] if first_cast_id else []

        next_section = _coerce_section(patch.section_type, sc.section_type)
        next_lip = _coerce_lip(patch.lip_sync_intensity, sc.lip_sync_intensity)
        if sc.lip_sync_intensity is LipSyncIntensity.SPEAKING:
            # Story dialogue scenes stay on-camera speech; the director may
            # refine visuals/cast but never turns them into singing.
            next_lip = LipSyncIntensity.SPEAKING
        elif (
            vocal_mode == "offscreen_singer"
            and next_lip != LipSyncIntensity.REACTION_ONLY
        ):
            next_lip = LipSyncIntensity.ACTION_RESPONSE

        if not narration_mode.characters_speak_on_camera:
            # Narrator-only / music-only story: no character talks on camera.
            if next_lip is not LipSyncIntensity.REACTION_ONLY:
                next_lip = LipSyncIntensity.ACTION_RESPONSE

        next_singer: str | None = None
        if next_lip in _SINGING:
            raw_singer = (patch.singing_character_id or "").strip()
            if raw_singer and raw_singer in valid_cast_ids:
                next_singer = raw_singer
                if raw_singer not in next_chars:
                    next_chars = [raw_singer, *next_chars]
            elif sc.singing_character_id and sc.singing_character_id in next_chars:
                next_singer = sc.singing_character_id
            elif vocal_mode == "onscreen_characters":
                next_singer = next_chars[0] if next_chars else None
            else:
                next_lip = LipSyncIntensity.ACTION_RESPONSE
                next_singer = None

        if idx == 0:
            next_extend = False
        elif patch.extend_previous_scene is not None:
            next_extend = patch.extend_previous_scene
        else:
            next_extend = sc.extend_previous_scene

        next_visual = _keep_text(patch.visual_prompt, sc.visual_prompt, 2000)
        # Keep the current location unless the model names a known one; a scene
        # with none yet can pick one up from an @Tag in its refined prompt.
        next_location = (
            resolve_location_tag(patch.location_tag, locations)
            if patch.location_tag and patch.location_tag.strip()
            else None
        ) or sc.location_tag or resolve_location_tag(None, locations, next_visual)

        out.append(
            replace(
                sc,
                location_tag=next_location,
                title=_keep_text(patch.title, sc.title, 200),
                section_type=next_section,
                character_ids=next_chars[:10],
                singing_character_id=next_singer,
                lip_sync_intensity=next_lip,
                extend_previous_scene=next_extend,
                reuse_source_scene_id=None if next_extend else sc.reuse_source_scene_id,
                visual_prompt=next_visual,
                camera_motion=_keep_text(patch.camera_motion, sc.camera_motion, 400),
                short_reason=_keep_text(patch.short_reason, sc.short_reason, 400),
            )
        )
    return out


def _coerce_section(raw: str | None, fallback: SectionType) -> SectionType:
    if raw:
        try:
            return SectionType(raw)
        except ValueError:
            return fallback
    return fallback


def _coerce_lip(raw: str | None, fallback: LipSyncIntensity) -> LipSyncIntensity:
    if raw:
        try:
            return LipSyncIntensity(raw)
        except ValueError:
            return fallback
    return fallback


def _keep_text(patch: str | None, current: str, limit: int) -> str:
    if patch is not None and patch.strip():
        return patch.strip()[:limit]
    return current


def build_next_memory(
    raw: RawDirectorResult,
    existing: ProjectMemory,
    custom_instruction: str,
) -> ProjectMemory:
    directives = existing.user_directives
    instruction = custom_instruction.strip()
    if instruction:
        merged = "\n".join(filter(None, [existing.user_directives, instruction]))
        directives = merged[-1400:]
    return ProjectMemory(
        world_bible=(raw.world_bible or existing.world_bible)[:1950],
        character_continuity=(raw.character_continuity or existing.character_continuity)[:1950],
        story_arc_summary=(raw.story_arc_summary or existing.story_arc_summary)[:1950],
        scene_continuity_log=(raw.scene_continuity_log or existing.scene_continuity_log)[:3900],
        user_directives=directives,
        version=(existing.version or 0) + 1,
    )


def _cast_manifest(active_cast: list[CastMember]) -> str:
    if not active_cast:
        return "(No cast characters selected — describe child-friendly storybook characters clearly)"
    return "\n".join(
        f'- id: "{c.id}", tag: "{c.handle}", name: "{c.name}", role: "{c.role}", visualDna: "{c.style_dna[:180]}"'
        for c in active_cast
    )


def _compact_rows(scenes: tuple[ScenePlan, ...]) -> list[dict[str, object]]:
    return [
        {
            "id": s.id,
            "index": s.index,
            "timeWindow": f"{s.start_sec}s-{s.end_sec}s ({s.duration_sec}s)",
            "title": s.title,
            "sectionType": s.section_type.value,
            "lyrics": s.lyrics,
            "userIdeation": s.ideation_notes,
            "characterIds": s.character_ids,
            "singingCharacterId": s.singing_character_id or "",
            "lipSyncIntensity": s.lip_sync_intensity.value,
            "extendPreviousScene": s.extend_previous_scene,
            "currentVisualPrompt": s.visual_prompt[:260],
            "currentLocationTag": s.location_tag or "",
        }
        for s in scenes
    ]


def build_director_prompt(
    request: DirectScenesRequest,
    memory: ProjectMemory,
    target_index: int,
) -> str:
    scenes = request.scenes
    instruction = request.custom_instruction.strip()
    if request.scope == "single":
        target = scenes[target_index]
        extra = f'User\'s specific request for this scene: "{instruction}"' if instruction else ""
        scope_instruction = f"""SCOPE = SINGLE SCENE UPDATE ONLY.
Update ONLY scene id "{target.id}" (Scene #{target.index}).
Return an array with EXACTLY ONE object in "scenes" matching sceneId "{target.id}".
Use the surrounding scenes and the Project Memory File to guarantee seamless lighting, character continuity, and transitions.
{extra}"""
    else:
        extra = f'User\'s global directive for this pass: "{instruction}"' if instruction else ""
        scope_instruction = f"""SCOPE = FULL PROJECT DIRECTION (ALL {len(scenes)} SCENES).
Return an entry in "scenes" for EVERY scene in the timeline (all {len(scenes)} sceneIds in order).
Honor every user ideation note, lyric line, character selection, and extendPreviousScene preference where provided; enrich scenes where the user left ideation blank.
{extra}"""

    return f"""You are ToneCraft's low-cost Project Director Agent managing a persistent Project Memory File for a children's nursery rhyme video.

PROJECT BRIEF:
- Title: {request.title or "Untitled Nursery Rhyme"}
- Visual Style: {request.visual_style or _DEFAULT_STYLE}
- Target Age: {request.target_age}
- Global Vocal Mode: {request.vocal_mode} (if offscreen_singer, set singingCharacterId="" and lipSyncIntensity="action_response" unless instrumental "reaction_only")
- Story Concept: {request.concept or "Joyful nursery rhyme"}

CAST ROSTER (ONLY use these characterIds; characters may be written as @Tag):
{_cast_manifest(list(request.cast))}

{locations_block(request.locations)}

CURRENT PROJECT MEMORY FILE (v{memory.version}):
- World Bible: {memory.world_bible or "(none yet)"}
- Character Continuity: {memory.character_continuity or "(none yet)"}
- Story Arc Summary: {memory.story_arc_summary or "(none yet)"}
- User Directives: {memory.user_directives or "(none yet)"}
- Scene Continuity Log: {memory.scene_continuity_log or "(none yet)"}

TIMELINE SCENES (with user's optional ideationNotes):
{json.dumps(_compact_rows(scenes), indent=2)}

{scope_instruction}

DIRECTION RULES:
1. Respect each scene's userIdeation, lyrics, and character assignments whenever the user supplied them.
2. Decide who appears (characterIds from Cast Roster), who sings on-screen (singingCharacterId or "" if off-screen singer / instrumental), and lipSyncIntensity ("action_response", "full_singing", "gentle_hum", "reaction_only"; keep "speaking" unchanged for spoken-dialogue story scenes).
3. CONTINUOUS SCENE EXTENSION: Scene 1 MUST have extendPreviousScene=false. Keep an existing true; you may suggest true when a scene naturally continues the same setting from the previous scene and is <= 10s.
4. Write a vivid, production-ready "visualPrompt" (45-95 words) for BOTH the starting keyframe image AND the video clip: foreground characters, poses, expressions, props, lighting, environment, and continuity with the World Bible.
5. Update the compact Project Memory File fields (worldBible, characterContinuity, storyArcSummary, sceneContinuityLog) concisely so future single-scene edits stay cheap and visually locked."""


class DirectScenesUseCase:
    def __init__(
        self,
        director: SceneRedirectorPort,
        ledger: LedgerPort,
        budget: BudgetGuard | None = None,
        rate_limiter: RateLimitGuard | None = None,
    ) -> None:
        self._director = director
        self._ledger = ledger
        self._budget = budget
        self._rate_limiter = rate_limiter

    def execute(
        self, request: DirectScenesRequest, user: AuthenticatedUser
    ) -> Result[SceneDirectionResult]:
        if not request.scenes:
            return Err(
                ValidationFailure(
                    "Build a beat-grid timeline before running the Director Agent."
                )
            )

        scope = "single" if request.scope == "single" else "all"
        target_index = -1
        if scope == "single":
            target_index = next(
                (i for i, s in enumerate(request.scenes) if s.id == request.target_scene_id),
                -1,
            )
            if target_index == -1:
                return Err(
                    ValidationFailure(
                        "Target scene not found for single-scene direction."
                    )
                )

        model = select_agent_model(request.agent_model)
        credits = agent_credits(model, scope)

        if self._budget is not None:
            denied = self._budget.check(
                owner_id=user.uid,
                project_id=request.project_id,
                planned_credits=credits,
            )
            if denied is not None:
                return Err(denied)

        if self._rate_limiter is not None:
            denied = self._rate_limiter.check_and_reserve(
                owner_id=user.uid, model=model
            )
            if denied is not None:
                return Err(denied)

        existing = request.existing_memory or default_memory(request)
        prompt = build_director_prompt(request, existing, target_index)

        try:
            raw = self._director.direct(SceneRedirectRequest(prompt=prompt, model=model))
        except Exception:  # noqa: BLE001 - map provider error to domain failure
            return Err(ProviderFailure("Director Agent failed. Please retry."))

        scenes = merge_scenes(
            request.scenes,
            raw.scenes,
            list(request.cast),
            request.vocal_mode,
            scope,
            target_index,
            request.locations,
            parse_narration_mode(request.narration_mode),
        )
        memory = build_next_memory(raw, existing, request.custom_instruction)

        if scope == "single":
            action = (
                f"Director Agent refined Scene {request.scenes[target_index].index} "
                f"+ Memory v{memory.version}"
            )
            fallback_notes = (
                f"Refined Scene {request.scenes[target_index].index} and "
                f"updated Project Memory v{memory.version}."
            )
        else:
            action = (
                f"Director Agent directed all {len(scenes)} scenes "
                f"+ Memory v{memory.version}"
            )
            fallback_notes = (
                f"Directed all {len(scenes)} scenes with character involvement, "
                f"continuity, and Project Memory v{memory.version}."
            )

        self._ledger.append(
            LedgerEntry(
                owner_id=user.uid,
                project_id=request.project_id or "project",
                project_title=request.title,
                action=action,
                model=model,
                credits=credits,
                estimated_usd=usd_for_credits(credits),
            )
        )

        return Ok(
            SceneDirectionResult(
                scenes=scenes,
                memory=memory,
                agent_notes=raw.agent_notes.strip() or fallback_notes,
                model_used=model,
                credits_used=credits,
            )
        )
