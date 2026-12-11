"""Gemini/Lyria music generation adapter (MusicGenerationPort). Streams the
model and concatenates inline audio data into domain bytes."""

from __future__ import annotations

import base64

from ....domain.entities.audio import GeneratedAudio
from ....domain.ports import MusicGenerationPort, MusicGenerationRequest
from .client import GeminiClient


class GeminiLyriaAdapter(MusicGenerationPort):
    def __init__(self, client: GeminiClient) -> None:
        self._client = client

    def generate(self, request: MusicGenerationRequest) -> GeneratedAudio:
        sdk = self._client.sdk()
        chunks: list[bytes] = []
        mime = "audio/mpeg"

        stream = sdk.models.generate_content_stream(  # type: ignore[attr-defined]
            model=request.model,
            contents=request.lyrics,
        )
        for event in stream:
            for candidate in getattr(event, "candidates", None) or []:
                parts = (
                    getattr(getattr(candidate, "content", None), "parts", None) or []
                )
                for part in parts:
                    inline = getattr(part, "inline_data", None) or getattr(
                        part, "inlineData", None
                    )
                    if inline and getattr(inline, "data", None):
                        data = inline.data
                        if isinstance(data, str):
                            data = base64.b64decode(data)
                        chunks.append(data)
                        mime = (
                            getattr(inline, "mime_type", None)
                            or getattr(inline, "mimeType", None)
                            or mime
                        )

        if not chunks:
            raise RuntimeError("Lyria returned no audio stream.")
        return GeneratedAudio(
            data=b"".join(chunks), mime_type=mime, model=request.model
        )
