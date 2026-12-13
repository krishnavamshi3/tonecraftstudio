# ruff: noqa: E501
"""Recommend an audio-synced scene timeline (the AI director).

Ported from legacy POST /api/projects/:id/recommend-scenes. The prompt templates
are kept verbatim (E501 ignored). The normalization (contiguous non-overlapping
scenes, duration clamping, section/lip-sync/singer resolution, chorus reuse) is
pure and unit-tested; the Gemini call lives behind SceneDirectorPort.
"""

from __future__ import annotations

from dataclasses import dataclass, replace

from ...domain.entities.authenticated_user import AuthenticatedUser
from ...domain.entities.ledger import LedgerEntry
from ...domain.entities.scene import (
    CastMember,
    LipSyncIntensity,
    ProjectMemory,
    RawScene,
    RawSceneRecommendation,
    ScenePlan,
    SceneRecommendationResult,
    SectionType,
)
from ...domain.failures import ProviderFailure, ValidationFailure
from ...domain.locations import LocationRef, locations_block, resolve_location_tag
from ...domain.narration import NarrationMode, parse_narration_mode
from ...domain.ports import (
    LedgerPort,
    MediaFetchPort,
    SceneDirectorPort,
    SceneDirectorRequest,
)
from ...domain.result import Err, Ok, Result
from ...infrastructure.ai.models import agent_credits, usd_for_credits
from ..credits.budget_guard import BudgetGuard
from ..ratelimit.rate_limit_guard import RateLimitGuard

_STORY_FLOW = "story_voiceover"
_PLANNER_NEON = "gemini-4-neon"
_PLANNER_DEFAULT = "gemini-4-hydrogen"
_DEFAULT_STYLE = "3D Stop-Motion Felt Storybook"


@dataclass(frozen=True)
class RecommendScenesRequest:
    audio_url: str
    audio_mime_type: str = "audio/mpeg"
    audio_duration_sec: float = 0.0
    production_flow: str = "song_lyrics"
    script_text: str = ""
    transcript_text: str = ""
    concept: str = ""
    visual_style: str = _DEFAULT_STYLE
    target_age: str = "Toddlers 2–5 yrs"
    vocal_mode: str = "mixed"
    narration_mode: str = "mixed"
    cast: tuple[CastMember, ...] = ()
    locations: tuple[LocationRef, ...] = ()
    title: str = "ToneCraft Video"
    agent_model: str | None = None
    project_id: str | None = None


# --- Pure helpers ------------------------------------------------------------
def resolve_total_duration(duration_sec: float) -> int:
    measured = round(duration_sec) if duration_sec and duration_sec > 0 else 32
    return max(6, measured)


def suggested_scene_count(total_duration: int) -> int:
    return max(2, min(24, round(total_duration / 8)))


def planner_model(agent_model: str | None) -> str:
    return _PLANNER_NEON if agent_model == _PLANNER_NEON else _PLANNER_DEFAULT


def resolve_active_cast(
    all_characters: list[CastMember], cast_character_ids: list[str]
) -> list[CastMember]:
    selected = [c for c in all_characters if c.id in cast_character_ids]
    return selected if selected else all_characters[:4]


def _normalize_section(
    raw: str, is_story: bool, idx: int, is_last: bool
) -> SectionType:
    try:
        return SectionType(raw)
    except ValueError:
        if is_story:
            if idx == 0:
                return SectionType.INTRO
            return SectionType.OUTRO if is_last else SectionType.VERSE
        return SectionType.VERSE


def _normalize_lip(
    raw: str, singing_character_id: str | None, section: SectionType
) -> LipSyncIntensity:
    try:
        return LipSyncIntensity(raw)
    except ValueError:
        if singing_character_id:
            return LipSyncIntensity.FULL_SINGING
        if section == SectionType.OPENING_MUSIC:
            return LipSyncIntensity.REACTION_ONLY
        return LipSyncIntensity.ACTION_RESPONSE


def normalize_scenes(
    raw_scenes: list[RawScene],
    total_duration: int,
    active_cast: list[CastMember],
    is_story: bool,
    vocal_mode: str,
    locations: tuple[LocationRef, ...] = (),
    narration_mode: NarrationMode = NarrationMode.MIXED,
) -> list[ScenePlan]:
    valid_cast_ids = {c.id for c in active_cast}
    first_cast_id = active_cast[0].id if active_cast else None
    cursor = 0
    count = len(raw_scenes)
    scenes: list[ScenePlan] = []

    for idx, item in enumerate(raw_scenes):
        start_sec = 0 if idx == 0 else cursor
        is_last = idx == count - 1
        want_extend = idx > 0 and item.extend_previous_scene
        max_dur = 10 if want_extend else 15

        raw_start = item.start_sec if item.start_sec else start_sec
        raw_end = item.end_sec if item.end_sec else start_sec + 7
        dur = round(raw_end - raw_start)
        if is_last and 3 <= total_duration - start_sec <= max_dur:
            dur = round(total_duration - start_sec)
        dur = max(3, min(max_dur, dur if dur else 7))
        end_sec = start_sec + dur
        cursor = end_sec

        mapped_cast = [cid for cid in item.character_ids if cid in valid_cast_ids]
        final_cast: list[str] = (
            mapped_cast if mapped_cast else ([first_cast_id] if first_cast_id else [])
        )

        section = _normalize_section(item.section_type, is_story, idx, is_last)

        raw_singer = item.singing_character_id.strip()
        singing_character_id: str | None = (
            raw_singer if raw_singer and raw_singer in valid_cast_ids else None
        )
        if not is_story and vocal_mode == "offscreen_singer":
            singing_character_id = None
        if singing_character_id and singing_character_id not in final_cast:
            final_cast = [singing_character_id, *final_cast]

        lip = _normalize_lip(item.lip_sync_intensity, singing_character_id, section)
        if is_story and not narration_mode.characters_speak_on_camera:
            # Narrator-only / music-only story: no character talks on camera.
            singing_character_id = None
            if lip is not LipSyncIntensity.REACTION_ONLY:
                lip = LipSyncIntensity.ACTION_RESPONSE

        reuse_idx = 0 if is_story else item.reuse_source_scene_index
        reuse_source_scene_id = (
            f"scene_{reuse_idx}" if 0 < reuse_idx <= idx else None
        )

        scenes.append(
            ScenePlan(
                id=f"scene_{idx + 1}",
                index=idx + 1,
                title=(item.title or f"Scene {idx + 1}")[:120],
                start_sec=start_sec,
                end_sec=end_sec,
                duration_sec=dur,
                lyrics=item.lyrics[:2000],
                section_type=section,
                character_ids=final_cast,
                singing_character_id=singing_character_id,
                lip_sync_intensity=lip,
                visual_prompt=(
                    item.visual_prompt or f"Warm {section.value} scene."
                )[:2000],
                camera_motion=(
                    item.camera_motion
                    or f"Smooth {dur}s animated camera motion synced to the audio."
                )[:400],
                extend_previous_scene=want_extend and dur <= 10,
                is_recommended_short=item.is_recommended_short,
                short_reason=(item.short_reason or "Engaging highlight scene")[:400],
                include_in_short=item.is_recommended_short,
                reuse_source_scene_id=reuse_source_scene_id,
                location_tag=resolve_location_tag(
                    item.location_tag, locations, item.visual_prompt
                ),
            )
        )

    # Close a small rounding gap so the final scene touches totalDuration.
    if scenes:
        last = scenes[-1]
        if last.end_sec < total_duration and total_duration - last.start_sec <= 15:
            scenes[-1] = replace(
                last,
                end_sec=total_duration,
                duration_sec=max(3, total_duration - last.start_sec),
            )
    return scenes


def build_cast_summary(active_cast: list[CastMember]) -> str:
    if not active_cast:
        return "(No specific cast selected yet — describe warm child-friendly storybook characters)"
    return "\n".join(
        f'- id: "{c.id}", tag: "{c.handle}", name: "{c.name}", role: "{c.role}", visualStyle: "{c.style_dna}"'
        for c in active_cast
    )


def build_flow_prompt(
    is_story: bool, vocal_mode: str, narration_mode: str = "mixed"
) -> str:
    if is_story:
        mode = parse_narration_mode(narration_mode)
        if mode is NarrationMode.MUSIC_ONLY:
            extra = (
                "\n- NARRATION MODE music only: there is NO spoken audio. Time scenes "
                "from the script's scene durations and the background music; every "
                "scene is lipSyncIntensity = \"action_response\" with singingCharacterId = \"\"."
            )
        elif mode is NarrationMode.NARRATOR_ONLY:
            extra = (
                "\n- NARRATION MODE narrator only: characters never speak on camera. "
                "Every scene is lipSyncIntensity = \"action_response\" with singingCharacterId = \"\"."
            )
        elif mode is NarrationMode.CHARACTERS_SPEAK:
            extra = "\n- NARRATION MODE characters speak: there is no narrator; every spoken line is an on-screen character."
        else:
            extra = ""
        return """PRODUCTION FLOW: STORY SCRIPT & VOICE-OVER
- This is a narrated animated story synced to a generated voice-over track (NOT a song).
- Match each spoken narration or character dialogue line from the Story Script to the exact timestamps heard in the voice-over audio.
- For scenes spoken by "Narrator" (off-screen), set singingCharacterId = "" and lipSyncIntensity = "action_response".
- For scenes spoken by a specific on-screen character (e.g. "Speaker: Luna"), set singingCharacterId to that character's id and lipSyncIntensity = "full_singing" (used for on-screen talking lip-sync).
- Always set reuseSourceSceneIndex = 0 (stories do not repeat choruses).
- Use sectionType values: Intro (opening scene), Verse (story beat), Bridge (turning point), Outro (ending).""" + extra
    return f"""PRODUCTION FLOW: SONG & LYRICS
- This is a musical nursery rhyme video synced to song audio.
- Match each sung lyric phrase (from the Lyrics script and/or timestamped Song Transcription) to exact timestamps in the song audio.
- Vocal Mode is "{vocal_mode}":
  * If "offscreen_singer": set singingCharacterId = "" and lipSyncIntensity = "action_response" (or "reaction_only" for pure instrumental).
  * If "onscreen_characters": set singingCharacterId to the singing cast character id and lipSyncIntensity = "full_singing".
  * If "mixed": honor the script's "Singer:" field — "Off-Screen" => singingCharacterId = "", action_response; named cast character => that character's id, full_singing.
- If a later chorus repeats an earlier chorus verbatim, set reuseSourceSceneIndex to the 1-based index of the earlier chorus scene (otherwise 0)."""


def build_director_prompt(request: RecommendScenesRequest, total_duration: int) -> str:
    is_story = request.production_flow == _STORY_FLOW
    cast_summary = build_cast_summary(list(request.cast))
    flow_prompt = build_flow_prompt(
        is_story, request.vocal_mode, request.narration_mode
    )
    suggested = suggested_scene_count(total_duration)
    transcript = request.transcript_text.strip()
    transcript_block = (
        f"TIMESTAMPED TRANSCRIPTION WITH DURATIONS:\n{transcript}" if transcript else ""
    )
    doc_label = "STORY SCRIPT" if is_story else "SONG LYRICS"
    concept = request.concept or "Cozy animated storybook production"
    return f"""You are a senior YouTube children's animation director recommending an exact audio-synced scene timeline for ToneCraft.

PROJECT:
- Title: {request.title}
- Total Audio Duration: {total_duration} seconds (MUST cover 0s to {total_duration}s contiguously with ZERO gaps, targeting roughly {suggested} scenes!)
- Art Style: {request.visual_style}
- Target Age: {request.target_age}
- Story Concept: {concept}

CAST CHARACTERS (a character may be written as @Tag in the script; use its image/description as the visual source of truth):
{cast_summary}

{locations_block(request.locations)}

{flow_prompt}

DURATION-FREE {doc_label} (characters present, who is talking/singing, actions):
{request.script_text.strip() or "(None provided — derive directly from audio & transcript)"}

{transcript_block}

REQUIREMENTS:
1. Partition 0s to {total_duration}s into contiguous, non-overlapping scenes (group short 3–4s transcript lines into natural 6–12s animated scenes where helpful). Each scene duration MUST be an integer between 4 and 14 seconds (or 4..10s if extendPreviousScene is true).
2. Respect every character presence ("Characters:") and speaker/singer ("Singer:" / "Speaker:") requested in the script.
3. For EVERY scene, write concise, production-ready prompts:
   - visualPrompt (1–2 sentences): vivid starting-frame staging in the "{request.visual_style}" art style (environment, lighting, character positions, poses, props, expressions).
   - cameraMotion (1 sentence): specific animation & camera choreography paced explicitly for this scene's exact duration in seconds.
4. Set extendPreviousScene = true ONLY on scenes (index >= 2) that smoothly continue the exact same setting and motion from the previous scene and are <= 10s long.
5. Flag 1–3 strongest highlight scenes with isRecommendedShort = true + shortReason for 9:16 YouTube Shorts.
6. Also return a concise worldBible, characterContinuity, and storyArcSummary to seed the Project Director Memory File."""


def build_project_memory(
    raw: RawSceneRecommendation,
    scenes: list[ScenePlan],
    request: RecommendScenesRequest,
) -> ProjectMemory:
    active_cast = list(request.cast)
    world_bible = (
        raw.world_bible
        or f"Consistent {request.visual_style} world for {request.title}."
    )[:2000]
    character_continuity = (
        raw.character_continuity
        or " | ".join(f"{c.name}: {c.style_dna[:140]}" for c in active_cast)
    )[:2000]
    story_arc = (raw.story_arc_summary or request.concept or request.title)[:2000]
    continuity_log = "\n".join(
        f"S{s.index} ({s.start_sec}-{s.end_sec}s): {s.title}"
        + (" [Extends Prev]" if s.extend_previous_scene else "")
        for s in scenes
    )[:4000]
    return ProjectMemory(
        world_bible=world_bible,
        character_continuity=character_continuity,
        story_arc_summary=story_arc,
        scene_continuity_log=continuity_log,
    )


class RecommendScenesUseCase:
    def __init__(
        self,
        director: SceneDirectorPort,
        media_fetch: MediaFetchPort,
        ledger: LedgerPort,
        budget: BudgetGuard | None = None,
        rate_limiter: RateLimitGuard | None = None,
    ) -> None:
        self._director = director
        self._media = media_fetch
        self._ledger = ledger
        self._budget = budget
        self._rate_limiter = rate_limiter

    def execute(
        self, request: RecommendScenesRequest, user: AuthenticatedUser
    ) -> Result[SceneRecommendationResult]:
        if not request.audio_url.strip():
            is_story = request.production_flow == _STORY_FLOW
            message = (
                "Generate your story voice-over audio first before recommending scenes."
                if is_story
                else "Upload or generate your song audio first before recommending scenes."
            )
            return Err(ValidationFailure(message))

        is_story = request.production_flow == _STORY_FLOW
        total_duration = resolve_total_duration(request.audio_duration_sec)
        model = planner_model(request.agent_model)
        prompt = build_director_prompt(request, total_duration)
        credits = agent_credits(model, "all")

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

        # Attach audio inline only when there is no usable transcript.
        audio = None
        if len(request.transcript_text.strip()) < 30:
            try:
                audio = self._media.fetch(request.audio_url)
            except Exception:  # noqa: BLE001 - audio attach is best-effort
                audio = None

        try:
            raw = self._director.recommend(
                SceneDirectorRequest(prompt=prompt, model=model, audio=audio)
            )
        except Exception:  # noqa: BLE001 - map provider error to domain failure
            return Err(ProviderFailure("AI scene recommender failed. Please retry."))

        if not raw.scenes:
            return Err(
                ProviderFailure("AI scene recommender returned no scenes. Please retry.")
            )

        scenes = normalize_scenes(
            raw.scenes,
            total_duration,
            list(request.cast),
            is_story,
            request.vocal_mode,
            request.locations,
            parse_narration_mode(request.narration_mode),
        )
        memory = build_project_memory(raw, scenes, request)

        self._ledger.append(
            LedgerEntry(
                owner_id=user.uid,
                project_id=request.project_id or "project",
                project_title=request.title,
                action=(
                    f"AI Recommended {len(scenes)} Scenes "
                    f"({'Story & Voice-Over' if is_story else 'Song & Lyrics'})"
                ),
                model=model,
                credits=credits,
                estimated_usd=usd_for_credits(credits),
            )
        )

        return Ok(
            SceneRecommendationResult(
                scenes=scenes,
                memory=memory,
                model_used=model,
                credits_used=credits,
            )
        )
