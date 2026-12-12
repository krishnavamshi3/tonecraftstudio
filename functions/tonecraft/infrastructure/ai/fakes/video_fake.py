"""Fake video generator (tests; no network, no key)."""

from __future__ import annotations

from ....domain.entities.media import GeneratedVideo
from ....domain.ports import VideoGenerationPort, VideoGenerationRequest


class FakeVideoGenerator(VideoGenerationPort):
    def __init__(self, *, fail: bool = False) -> None:
        self._fail = fail
        self.last_request: VideoGenerationRequest | None = None

    def generate(self, request: VideoGenerationRequest) -> GeneratedVideo:
        self.last_request = request
        if self._fail:
            raise RuntimeError("omni video unavailable")
        chained = request.previous_interaction_id
        return GeneratedVideo(
            data=b"\x00\x00\x00\x18ftypmp42-fake-clip",
            mime_type="video/mp4",
            model=request.model,
            interaction_id=f"int_{chained}_next" if chained else "int_fresh_1",
        )
