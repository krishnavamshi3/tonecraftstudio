"""Handler for the video assembly function. Verifies the ID token + allowlist,
unpacks the timeline (scenes + master audio + characters), then runs the use
case. Mirrors legacy POST /api/projects/:id/assemble."""

from __future__ import annotations

from typing import Any

from ..application.assembly.assemble_video_use_case import (
    AssembleRequest,
    AssemblyCharacter,
    AssemblyScene,
    AssemblyVoiceoverInput,
)
from ..container import Container
from ..domain.entities.job import JobType
from ..domain.result import Err
from .responses import error_response


def handle_assemble_video(
    container: Container, bearer: str | None, body: dict[str, Any]
) -> tuple[int, dict[str, object]]:
    auth = container.authorize_use_case().authorize(bearer)
    if isinstance(auth, Err):
        return error_response(auth.failure)
    user = auth.value

    audio_raw = body.get("audio")
    audio: dict[str, Any] = audio_raw if isinstance(audio_raw, dict) else {}

    scenes_raw = body.get("scenes")
    scenes = (
        tuple(_to_scene(s) for s in scenes_raw if isinstance(s, dict))
        if isinstance(scenes_raw, list)
        else ()
    )
    characters_raw = body.get("characters")
    characters = (
        tuple(_to_character(c) for c in characters_raw if isinstance(c, dict))
        if isinstance(characters_raw, list)
        else ()
    )

    music_raw = body.get("music")
    music: dict[str, Any] = music_raw if isinstance(music_raw, dict) else {}
    voiceovers_raw = body.get("voiceovers")
    voiceovers = (
        tuple(_to_voiceover(v) for v in voiceovers_raw if isinstance(v, dict))
        if isinstance(voiceovers_raw, list)
        else ()
    )

    request = AssembleRequest(
        project_id=_opt_str(body.get("projectId")) or "",
        audio_url=_opt_str(audio.get("url")) or "",
        aspect_ratio="9:16" if body.get("format") == "9:16" else "16:9",
        scenes=scenes,
        characters=characters,
        burn_subtitles=body.get("burnSubtitles") is True,
        upscale_1080p=body.get("upscale1080p") is True,
        allow_animatic_fallback=body.get("allowAnimaticFallback") is True,
        shorts_mode=str(body.get("shortsMode") or "reframe_highlights"),
        project_title=str(body.get("projectTitle") or "Nursery Rhyme Project"),
        use_clip_audio=body.get("useClipAudio") is True,
        voiceovers=tuple(v for v in voiceovers if v.scene_id and v.url),
        music_url=_opt_str(music.get("url")) or "",
    )

    # Long job: wrap ffmpeg assembly in the watchable job lifecycle
    # (ARCHITECTURE §6) — response carries the job id plus the export result.
    use_case = container.assemble_video_use_case()
    outcome = container.job_coordinator().run(
        owner_id=user.uid,
        project_id=request.project_id or "project",
        job_type=JobType.ASSEMBLY,
        work=lambda: use_case.execute(request, user),
    )
    if isinstance(outcome, Err):
        return error_response(outcome.failure)
    return 200, outcome.value.to_contract()


def _to_scene(s: dict[str, Any]) -> AssemblyScene:
    character_ids_raw = s.get("characterIds")
    character_ids = (
        tuple(str(c) for c in character_ids_raw)
        if isinstance(character_ids_raw, list)
        else ()
    )
    return AssemblyScene(
        id=str(s.get("id") or ""),
        index=int(_as_num(s.get("index"))),
        start_sec=int(_as_num(s.get("startSec"))),
        end_sec=int(_as_num(s.get("endSec"))),
        duration_sec=int(_as_num(s.get("durationSec"))),
        lyrics=str(s.get("lyrics") or ""),
        title=str(s.get("title") or ""),
        include_in_short=s.get("includeInShort") is True,
        reuse_source_scene_id=_opt_str(s.get("reuseSourceSceneId")),
        clip_16x9_url=_opt_str(s.get("clip16x9Url")),
        clip_9x16_url=_opt_str(s.get("clip9x16Url")),
        final_frame_url=_opt_str(s.get("finalFrameUrl")),
        draft_frame_url=_opt_str(s.get("draftFrameUrl")),
        singing_character_id=_opt_str(s.get("singingCharacterId")),
        character_ids=character_ids,
        extend_previous_scene=s.get("extendPreviousScene") is True,
    )


def _to_character(c: dict[str, Any]) -> AssemblyCharacter:
    refs = c.get("referenceImages")
    first_ref = str(refs[0]) if isinstance(refs, list) and refs else ""
    return AssemblyCharacter(id=str(c.get("id") or ""), reference_image_url=first_ref)


def _as_num(value: Any) -> float:
    try:
        return float(value)
    except (TypeError, ValueError):
        return 0.0


def _to_voiceover(raw: dict[str, Any]) -> AssemblyVoiceoverInput:
    duration = raw.get("durationSec")
    return AssemblyVoiceoverInput(
        scene_id=_opt_str(raw.get("sceneId")) or "",
        url=_opt_str(raw.get("url")) or "",
        duration_sec=float(duration) if isinstance(duration, int | float) else 0.0,
    )


def _opt_str(value: Any) -> str | None:
    if value is None:
        return None
    text = str(value).strip()
    return text or None
