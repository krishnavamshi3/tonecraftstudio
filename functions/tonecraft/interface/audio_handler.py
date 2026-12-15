"""Handler for the audio-probe function (metadata for an uploaded asset)."""

from __future__ import annotations

from typing import Any

from ..application.audio.draft_music_prompt_use_case import (
    DraftMusicPromptRequest,
    SceneBrief,
)
from ..application.audio.generate_background_music_use_case import BackgroundMusicRequest
from ..application.audio.generate_scene_voiceover_use_case import SceneVoiceoverRequest
from ..application.audio.generate_song_use_case import GenerateSongRequest
from ..application.audio.generate_voiceover_use_case import (
    GenerateVoiceoverRequest,
    VoiceoverTurnInput,
)
from ..application.audio.probe_audio_use_case import ProbeAudioRequest
from ..application.publishing.draft_youtube_metadata_use_case import (
    DraftYoutubeMetadataRequest,
    SceneSummary,
)
from ..container import Container
from ..domain.result import Err
from .responses import error_response


def handle_audio_probe(
    container: Container, bearer: str | None, body: dict[str, Any]
) -> tuple[int, dict[str, object]]:
    auth = container.authorize_use_case().authorize(bearer)
    if isinstance(auth, Err):
        return error_response(auth.failure)

    request = ProbeAudioRequest(
        audio_url=str(body.get("url") or ""),
        mime_type=str(body.get("mimeType") or "audio/mpeg"),
    )
    result = container.probe_audio_use_case().execute(request)
    if isinstance(result, Err):
        return error_response(result.failure)
    return 200, result.value.to_contract()


def handle_generate_song(
    container: Container, bearer: str | None, body: dict[str, Any]
) -> tuple[int, dict[str, object]]:
    auth = container.authorize_use_case().authorize(bearer)
    if isinstance(auth, Err):
        return error_response(auth.failure)
    user = auth.value

    request = GenerateSongRequest(
        lyrics=str(body.get("lyrics") or ""),
        song_length=str(body.get("songLength") or "clip"),
        style=str(body.get("style") or ""),
        project_id=_opt_str(body.get("projectId")),
        project_title=_opt_str(body.get("title")),
        project_type=_opt_str(body.get("projectType")),
    )
    result = container.generate_song_use_case().execute(request, user)
    if isinstance(result, Err):
        return error_response(result.failure)
    return 200, result.value.to_contract()


def handle_generate_voiceover(
    container: Container, bearer: str | None, body: dict[str, Any]
) -> tuple[int, dict[str, object]]:
    auth = container.authorize_use_case().authorize(bearer)
    if isinstance(auth, Err):
        return error_response(auth.failure)
    user = auth.value

    request = GenerateVoiceoverRequest(
        script_text=str(body.get("scriptText") or ""),
        voice_name=str(body.get("voiceName") or "Kore"),
        multi_speaker=body.get("multiSpeaker", False) is True,
        style=_opt_str(body.get("style")),
        language=_opt_str(body.get("language")),
        mime_type=str(body.get("mimeType") or "audio/mp3"),
        turns=_parse_turns(body.get("turns") or body.get("segments")),
        speaker_voices=_parse_speaker_voices(body.get("speakers")),
        project_id=_opt_str(body.get("projectId")),
        project_title=_opt_str(body.get("title")),
    )
    result = container.generate_voiceover_use_case().execute(request, user)
    if isinstance(result, Err):
        return error_response(result.failure)
    return 200, result.value.to_contract()


def handle_generate_scene_voiceover(
    container: Container, bearer: str | None, body: dict[str, Any]
) -> tuple[int, dict[str, object]]:
    auth = container.authorize_use_case().authorize(bearer)
    if isinstance(auth, Err):
        return error_response(auth.failure)
    user = auth.value

    cast_raw = body.get("cast")
    voices_raw = body.get("voices")
    duration = body.get("sceneDurationSec")
    request = SceneVoiceoverRequest(
        project_id=str(body.get("projectId") or ""),
        scene_id=str(body.get("sceneId") or ""),
        script=str(body.get("script") or ""),
        cast=tuple(str(c) for c in cast_raw if isinstance(c, str))
        if isinstance(cast_raw, list)
        else (),
        voices=tuple(
            (str(k), str(v)) for k, v in voices_raw.items() if isinstance(v, str)
        )
        if isinstance(voices_raw, dict)
        else (),
        scene_duration_sec=int(duration) if isinstance(duration, int | float) else 0,
        mood=_opt_str(body.get("mood")),
        project_title=_opt_str(body.get("title")),
        force=body.get("force") is True,
        narration_mode=str(body.get("narrationMode") or "mixed"),
    )
    result = container.generate_scene_voiceover_use_case().execute(request, user)
    if isinstance(result, Err):
        return error_response(result.failure)
    return 200, result.value.to_contract()


def handle_generate_background_music(
    container: Container, bearer: str | None, body: dict[str, Any]
) -> tuple[int, dict[str, object]]:
    auth = container.authorize_use_case().authorize(bearer)
    if isinstance(auth, Err):
        return error_response(auth.failure)
    user = auth.value

    request = BackgroundMusicRequest(
        project_id=str(body.get("projectId") or ""),
        prompt=str(body.get("prompt") or ""),
        project_title=_opt_str(body.get("title")),
        force=body.get("force") is True,
    )
    result = container.generate_background_music_use_case().execute(request, user)
    if isinstance(result, Err):
        return error_response(result.failure)
    return 200, result.value.to_contract()


def handle_draft_music_prompt(
    container: Container, bearer: str | None, body: dict[str, Any]
) -> tuple[int, dict[str, object]]:
    auth = container.authorize_use_case().authorize(bearer)
    if isinstance(auth, Err):
        return error_response(auth.failure)
    user = auth.value

    project_raw = body.get("project")
    project: dict[str, Any] = project_raw if isinstance(project_raw, dict) else {}
    scenes_raw = body.get("scenes")
    scenes = (
        [_scene_brief(s) for s in scenes_raw if isinstance(s, dict)]
        if isinstance(scenes_raw, list)
        else []
    )
    request = DraftMusicPromptRequest(
        title=str(project.get("title") or ""),
        concept=str(project.get("concept") or ""),
        visual_style=str(project.get("visualStyle") or ""),
        target_age=str(project.get("targetAge") or ""),
        scenes=scenes,
        agent_model=_opt_str(body.get("agentModel")),
        project_id=_opt_str(body.get("projectId")),
    )
    result = container.draft_music_prompt_use_case().execute(request, user)
    if isinstance(result, Err):
        return error_response(result.failure)
    return 200, result.value.to_contract()


def _scene_brief(raw: dict[str, Any]) -> SceneBrief:
    index = raw.get("index")
    duration = raw.get("durationSec")
    return SceneBrief(
        index=int(index) if isinstance(index, int | float) else 0,
        duration_sec=int(duration) if isinstance(duration, int | float) else 8,
        title=str(raw.get("title") or ""),
        mood=str(raw.get("mood") or ""),
        action=str(raw.get("action") or ""),
        voiceover=str(raw.get("voiceover") or ""),
    )


def _opt_str(value: Any) -> str | None:
    if value is None:
        return None
    text = str(value).strip()
    return text or None


def _parse_turns(raw: Any) -> tuple[VoiceoverTurnInput, ...]:
    """Parse the optional multi-speaker dialogue: a list of
    `{text, speaker?, style?}` objects. Turns without text are dropped."""
    if not isinstance(raw, list):
        return ()
    turns: list[VoiceoverTurnInput] = []
    for item in raw:
        if not isinstance(item, dict):
            continue
        text = str(item.get("text") or "").strip()
        if not text:
            continue
        turns.append(
            VoiceoverTurnInput(
                text=text,
                speaker=_opt_str(item.get("speaker")),
                style=_opt_str(item.get("style")),
            )
        )
    return tuple(turns)


def _parse_speaker_voices(raw: Any) -> tuple[tuple[str, str], ...]:
    """Parse the optional speaker->voice map: either a list of
    `{speaker/name/label, voice}` objects or a `{label: voice}` dict."""
    pairs: list[tuple[str, str]] = []
    if isinstance(raw, dict):
        items: Any = raw.items()
    elif isinstance(raw, list):
        items = [
            (
                e.get("speaker") or e.get("name") or e.get("label"),
                e.get("voice"),
            )
            for e in raw
            if isinstance(e, dict)
        ]
    else:
        return ()
    for label, voice in items:
        label_s = _opt_str(label)
        voice_s = _opt_str(voice)
        if label_s and voice_s:
            pairs.append((label_s, voice_s))
    return tuple(pairs)


def handle_draft_youtube_metadata(
    container: Container, bearer: str | None, body: dict[str, Any]
) -> tuple[int, dict[str, object]]:
    auth = container.authorize_use_case().authorize(bearer)
    if isinstance(auth, Err):
        return error_response(auth.failure)
    user = auth.value

    project_raw = body.get("project")
    project: dict[str, Any] = project_raw if isinstance(project_raw, dict) else {}
    scenes_raw = body.get("scenes")
    scenes = (
        [_scene_summary(s) for s in scenes_raw if isinstance(s, dict)]
        if isinstance(scenes_raw, list)
        else []
    )
    characters_raw = project.get("characters")
    total = project.get("totalSeconds")
    request = DraftYoutubeMetadataRequest(
        title=str(project.get("title") or ""),
        concept=str(project.get("concept") or ""),
        target_age=str(project.get("targetAge") or ""),
        visual_style=str(project.get("visualStyle") or ""),
        is_short=project.get("isShort") is True,
        total_seconds=int(total) if isinstance(total, int | float) else 0,
        characters=(
            [str(c) for c in characters_raw if isinstance(c, str)]
            if isinstance(characters_raw, list)
            else []
        ),
        scenes=scenes,
        agent_model=_opt_str(body.get("agentModel")),
        project_id=_opt_str(body.get("projectId")),
    )
    result = container.draft_youtube_metadata_use_case().execute(request, user)
    if isinstance(result, Err):
        return error_response(result.failure)
    return 200, result.value.to_contract()


def _scene_summary(raw: dict[str, Any]) -> SceneSummary:
    index = raw.get("index")
    return SceneSummary(
        index=int(index) if isinstance(index, int | float) else 0,
        title=str(raw.get("title") or ""),
        text=str(raw.get("text") or ""),
    )
