"""Gemini TTS voiceover adapter (VoiceoverPort).

Live-verified (Phase C): TTS runs on the **Interactions API**, **v1beta** only
(`client.interactions.create(model="gemini-3.8-flash-tts", ...)`), returning audio
in `output_audio`. Fine-grained controls, all mapped from the domain request:
  * **single voice** → `generation_config.speech_config = [{"voice": ...}]`
    (one entry, no `speaker`; a `speaker` would route to the multi-speaker path,
    which requires 2–10 voices);
  * **multi-speaker** → `speech_config = {"speakers": [{"speaker","voice"}×2-10]}`
    with every text turn carrying a `speech_metadata` annotation naming its speaker;
  * **mood / expression** → a `speech_metadata` annotation `style` over the span;
  * **codec / language** → `response_format.mime_type` / `SpeechConfig.language`.
No SDK type escapes the adapter."""

from __future__ import annotations

import base64

from ....domain.entities.audio import GeneratedAudio
from ....domain.ports import VoiceoverPort, VoiceoverRequest
from .client import GeminiClient


def _span_annotation(
    text: str, *, speaker: str | None = None, style: str | None = None
) -> dict[str, object] | None:
    ann: dict[str, object] = {
        "type": "speech_metadata",
        "start_index": 0,
        "end_index": len(text.encode("utf-8")),
    }
    if speaker:
        ann["speaker"] = speaker
    if style:
        ann["style"] = style
    # Only attach if it carries a speaker or style (a bare span is pointless).
    return ann if (speaker or style) else None


class GeminiTtsAdapter(VoiceoverPort):
    def __init__(self, client: GeminiClient) -> None:
        self._client = client

    def synthesize(self, request: VoiceoverRequest) -> GeneratedAudio:
        sdk = self._client.sdk(api_version="v1beta")  # TTS is v1beta-only
        response_format = {"type": "audio", "mime_type": request.mime_type or "audio/mp3"}

        if request.is_multi_speaker:
            input_items: list[dict[str, object]] = []
            for turn in request.turns:
                item: dict[str, object] = {"type": "text", "text": turn.text}
                ann = _span_annotation(turn.text, speaker=turn.speaker, style=turn.style)
                if ann is not None:
                    item["annotations"] = [ann]
                input_items.append(item)
            generation_config: dict[str, object] = {
                "speech_config": {
                    "speakers": [
                        {"speaker": label, "voice": voice}
                        for label, voice in request.speaker_voices
                    ],
                    "text_normalization": "auto",
                }
            }
        else:
            item = {"type": "text", "text": request.text}
            ann = _span_annotation(request.text, style=request.style)
            if ann is not None:
                item["annotations"] = [ann]
            input_items = [item]
            speech: dict[str, object] = {"voice": request.voice}
            if request.language:
                speech["language"] = request.language
            generation_config = {"speech_config": [speech]}

        interaction = sdk.interactions.create(  # type: ignore[attr-defined]
            model=request.model,
            input=input_items,
            generation_config=generation_config,
            response_format=response_format,
            store=True,
            stream=False,
        )

        output = getattr(interaction, "output_audio", None)
        data = getattr(output, "data", None) if output else None
        if not data:
            raise RuntimeError("TTS model returned no audio output.")
        if isinstance(data, str):
            data = base64.b64decode(data)

        mime = (
            getattr(output, "mime_type", None) or request.mime_type or "audio/mp3"
        ).split(";")[0].strip()
        return GeneratedAudio(data=data, mime_type=mime, model=request.model)
