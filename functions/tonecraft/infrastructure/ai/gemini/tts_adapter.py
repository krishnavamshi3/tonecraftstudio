"""Gemini TTS voiceover adapter (VoiceoverPort). Single-speaker synthesis;
maps the inline audio part to domain bytes."""

from __future__ import annotations

import base64

from ....domain.entities.audio import GeneratedAudio
from ....domain.ports import VoiceoverPort, VoiceoverRequest
from .client import GeminiClient


class GeminiTtsAdapter(VoiceoverPort):
    def __init__(self, client: GeminiClient) -> None:
        self._client = client

    def synthesize(self, request: VoiceoverRequest) -> GeneratedAudio:
        sdk = self._client.sdk()
        resp = sdk.models.generate_content(  # type: ignore[attr-defined]
            model=request.model,
            contents=request.text,
            config={
                "responseModalities": ["AUDIO"],
                "speechConfig": {
                    "voiceConfig": {
                        "prebuiltVoiceConfig": {"voiceName": request.voice}
                    }
                },
            },
        )

        for candidate in getattr(resp, "candidates", None) or []:
            parts = getattr(getattr(candidate, "content", None), "parts", None) or []
            for part in parts:
                inline = getattr(part, "inline_data", None) or getattr(
                    part, "inlineData", None
                )
                if inline and getattr(inline, "data", None):
                    data = inline.data
                    if isinstance(data, str):
                        data = base64.b64decode(data)
                    mime = (
                        getattr(inline, "mime_type", None)
                        or getattr(inline, "mimeType", None)
                        or "audio/wav"
                    )
                    return GeneratedAudio(
                        data=data, mime_type=mime, model=request.model
                    )

        raise RuntimeError("TTS model returned no audio output.")
