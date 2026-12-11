"""Handler for the audio-probe function (metadata for an uploaded asset)."""

from __future__ import annotations

from typing import Any

from ..application.audio.generate_song_use_case import GenerateSongRequest
from ..application.audio.generate_voiceover_use_case import (
    GenerateVoiceoverRequest,
)
from ..application.audio.probe_audio_use_case import ProbeAudioRequest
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
        project_id=_opt_str(body.get("projectId")),
        project_title=_opt_str(body.get("title")),
    )
    result = container.generate_voiceover_use_case().execute(request, user)
    if isinstance(result, Err):
        return error_response(result.failure)
    return 200, result.value.to_contract()


def _opt_str(value: Any) -> str | None:
    if value is None:
        return None
    text = str(value).strip()
    return text or None
