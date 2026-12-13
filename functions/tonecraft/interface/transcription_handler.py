"""Handler for the song-transcription function. Verifies the ID token +
allowlist, then runs the transcription use case."""

from __future__ import annotations

from typing import Any

from ..application.transcription.transcribe_song_use_case import (
    TranscribeSongRequest,
)
from ..container import Container
from ..domain.result import Err
from .responses import error_response


def handle_transcribe_song(
    container: Container, bearer: str | None, body: dict[str, Any]
) -> tuple[int, dict[str, object]]:
    auth = container.authorize_use_case().authorize(bearer)
    if isinstance(auth, Err):
        return error_response(auth.failure)
    user = auth.value

    audio_raw = body.get("audio")
    audio: dict[str, Any] = audio_raw if isinstance(audio_raw, dict) else {}
    request = TranscribeSongRequest(
        audio_url=str(audio.get("url") or ""),
        mime_type=str(audio.get("mimeType") or "audio/mpeg"),
        duration_sec=_as_float(audio.get("durationSec")),
        title=_opt_str(body.get("title")),
        project_id=_opt_str(body.get("projectId")),
        project_title=_opt_str(audio.get("originalName")),
        project_type=_opt_str(body.get("projectType")),
    )

    result = container.transcribe_song_use_case().execute(request, user)
    if isinstance(result, Err):
        return error_response(result.failure)
    return 200, result.value.to_contract()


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
