"""Use case: assemble the studio status. Depends only on ports."""

from __future__ import annotations

from ...domain.entities.studio_status import StudioStatus
from ...domain.ports import MediaProbePort, StudioConfigPort
from ...domain.result import Ok, Result


class GetStatusUseCase:
    def __init__(self, config: StudioConfigPort, media: MediaProbePort) -> None:
        self._config = config
        self._media = media

    def execute(self) -> Result[StudioStatus]:
        status = StudioStatus(
            gemini_configured=self._config.is_gemini_configured(),
            ffmpeg_available=self._media.ffmpeg_available(),
            models=self._config.active_models(),
        )
        return Ok(status)
