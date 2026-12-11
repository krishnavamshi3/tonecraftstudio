"""Gemini/Lyria music generation adapter (MusicGenerationPort).

Live-verified (Phase C): Lyria runs on the **Interactions API**, **v1beta** only
(`client.interactions.create(model="lyria-3.5", ...)`), returning the track in
`output_audio`. It accepts custom lyrics with structure tags ([Verse 1]/[Chorus])
and a style preamble, and can run up to ~3 minutes. No SDK type escapes the
adapter — the response is mapped to a domain `GeneratedAudio`."""

from __future__ import annotations

import base64

from ....domain.entities.audio import GeneratedAudio
from ....domain.ports import MusicGenerationPort, MusicGenerationRequest
from .client import GeminiClient

_OUTPUT_MIME = "audio/mp3"


class GeminiLyriaAdapter(MusicGenerationPort):
    def __init__(self, client: GeminiClient) -> None:
        self._client = client

    def generate(self, request: MusicGenerationRequest) -> GeneratedAudio:
        sdk = self._client.sdk(api_version="v1beta")  # Lyria is v1beta-only

        interaction = sdk.interactions.create(  # type: ignore[attr-defined]
            model=request.model,
            input=[{"type": "text", "text": request.lyrics}],
            response_format={"type": "audio", "mime_type": _OUTPUT_MIME},
            store=True,
            stream=False,
        )

        output = getattr(interaction, "output_audio", None)
        data = getattr(output, "data", None) if output else None
        if not data:
            raise RuntimeError("Lyria returned no audio.")
        if isinstance(data, str):
            data = base64.b64decode(data)

        mime = (getattr(output, "mime_type", None) or "audio/mpeg").split(";")[0].strip()
        return GeneratedAudio(data=data, mime_type=mime, model=request.model)
