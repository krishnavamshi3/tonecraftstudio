"""Probe an uploaded audio asset for duration/sample-rate/channels.
The client uploads straight to Cloud Storage; this reads it back and ffprobes it.
Ported from the ffprobe step of legacy POST /api/audio."""

from __future__ import annotations

from dataclasses import dataclass

from ...domain.entities.audio import AudioMetadata
from ...domain.failures import NotFoundFailure, ProviderFailure, ValidationFailure
from ...domain.ports import AudioProbePort, MediaFetchPort
from ...domain.result import Err, Ok, Result


@dataclass(frozen=True)
class ProbeAudioRequest:
    audio_url: str
    mime_type: str = "audio/mpeg"


class ProbeAudioUseCase:
    def __init__(self, media: MediaFetchPort, probe: AudioProbePort) -> None:
        self._media = media
        self._probe = probe

    def execute(self, request: ProbeAudioRequest) -> Result[AudioMetadata]:
        if not request.audio_url.strip():
            return Err(ValidationFailure("An uploaded audio URL is required."))

        try:
            media = self._media.fetch(request.audio_url)
        except Exception:  # noqa: BLE001 - missing/unreadable asset
            return Err(NotFoundFailure("Uploaded audio could not be located."))

        mime = media.mime_type if media.mime_type.startswith("audio/") else request.mime_type
        try:
            metadata = self._probe.probe(media.data, mime)
        except Exception:  # noqa: BLE001 - ffprobe unavailable / unreadable
            return Err(ProviderFailure("Could not read the audio file's metadata."))

        return Ok(metadata)
