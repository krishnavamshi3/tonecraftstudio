"""Fake image generator (tests; no network, no key)."""

from __future__ import annotations

from ....domain.entities.media import GeneratedImage
from ....domain.ports import ImageGenerationPort, ImageGenerationRequest


class FakeImageGenerator(ImageGenerationPort):
    def __init__(self, *, fail: bool = False) -> None:
        self._fail = fail
        self.last_request: ImageGenerationRequest | None = None

    def generate(self, request: ImageGenerationRequest) -> GeneratedImage:
        self.last_request = request
        if self._fail:
            raise RuntimeError("model unavailable")
        return GeneratedImage(
            data=b"\x89PNG\r\n\x1a\n-fake-bytes",
            mime_type="image/png",
            model=request.model,
        )
