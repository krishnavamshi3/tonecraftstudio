"""Gemini Omni video generation adapter (VideoGenerationPort). The only video
module that touches the Gemini SDK; maps the v1beta `interactions` response to a
domain GeneratedVideo. Multi-turn extension chains via `previous_interaction_id`.
Ported from legacy /api/projects/:id/generate-scene (callOmniVideo)."""

from __future__ import annotations

import base64

from ....domain.entities.media import GeneratedVideo
from ....domain.ports import VideoGenerationPort, VideoGenerationRequest
from .client import GeminiClient


class GeminiOmniVideoAdapter(VideoGenerationPort):
    def __init__(self, client: GeminiClient) -> None:
        self._client = client

    def generate(
        self, request: VideoGenerationRequest
    ) -> GeneratedVideo:  # pragma: no cover - needs a live key; covered via fakes
        sdk = self._client.sdk()  # raises if GEMINI_API_KEY missing

        parts: list[dict[str, object]] = [
            {
                "type": "image",
                "mime_type": ref.mime_type,
                "data": base64.b64encode(ref.data).decode("ascii"),
            }
            for ref in request.reference_media
        ]
        parts.append({"type": "text", "text": request.prompt})

        payload: dict[str, object] = {
            "model": request.model,
            "input": parts,
            "background": False,
            "store": True,
            "stream": False,
            "response_format": {
                "type": "video",
                "aspect_ratio": request.aspect_ratio,
                "duration": f"{request.duration_sec}s",
                "resolution": request.resolution,
            },
        }
        if request.previous_interaction_id:
            payload["previous_interaction_id"] = request.previous_interaction_id

        interaction = sdk.beta.interactions.create(**payload)  # type: ignore[attr-defined]

        output = getattr(interaction, "output_video", None)
        data = getattr(output, "data", None) if output else None
        if not data:
            raise RuntimeError("Omni video returned no inline video bytes.")
        if isinstance(data, str):
            data = base64.b64decode(data)

        return GeneratedVideo(
            data=data,
            mime_type=getattr(output, "mime_type", None) or "video/mp4",
            model=request.model,
            interaction_id=getattr(interaction, "id", None),
        )
