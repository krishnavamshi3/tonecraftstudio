"""Gemini Omni video generation adapter (VideoGenerationPort). The only video
module that touches the Gemini SDK; maps the `interactions` response to a
domain GeneratedVideo. Multi-turn extension chains via `previous_interaction_id`.
Ported from legacy /api/projects/:id/generate-scene (callOmniVideo).

API shape verified against google-genai 3.9.0 (see docs/reference/api-verification.md):
the Omni video path is `client.interactions.create(...)` — there is no `client.beta`.
Input content items (image/text), the `response_format` video block, and the
`output_video` (VideoContent.data / .mime_type) decode all match the SDK models."""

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
        sdk = self._client.sdk(api_version="v1beta")  # gemini-omni is v1beta-only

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

        interaction = sdk.interactions.create(**payload)  # type: ignore[attr-defined]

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
