"""Gemini image generation adapter (ImageGenerationPort). The only image module
that touches the Gemini SDK; maps the SDK response to a domain GeneratedImage.
Prompt/params ported from legacy /api/characters/generate."""

from __future__ import annotations

import base64

from ....domain.entities.media import GeneratedImage
from ....domain.ports import ImageGenerationError, ImageGenerationPort, ImageGenerationRequest
from .client import GeminiClient


class GeminiImageAdapter(ImageGenerationPort):
    def __init__(self, client: GeminiClient) -> None:
        self._client = client

    def generate(self, request: ImageGenerationRequest) -> GeneratedImage:
        sdk = self._client.sdk()  # raises if GEMINI_API_KEY missing

        image_config: dict[str, object] = {"aspectRatio": request.aspect_ratio}
        # Only the pro/nano models accept a configurable resolution.
        if request.image_size and request.model in (
            "gemini-3-pro-image",
            "gemini-nano-banana-3",
        ):
            image_config["imageSize"] = request.image_size

        parts: list[dict[str, object]] = [
            {
                "inlineData": {
                    "mimeType": ref.mime_type,
                    "data": base64.b64encode(ref.data).decode("ascii"),
                }
            }
            for ref in request.reference_images
        ]
        parts.append({"text": request.prompt})

        response = sdk.models.generate_content(  # type: ignore[attr-defined]
            model=request.model,
            contents={"parts": parts},
            config={"imageConfig": image_config},
        )

        for candidate in getattr(response, "candidates", None) or []:
            parts = getattr(getattr(candidate, "content", None), "parts", None) or []
            for part in parts:
                if getattr(part, "thought", False):
                    continue
                inline = getattr(part, "inline_data", None) or getattr(part, "inlineData", None)
                if inline and getattr(inline, "data", None):
                    data = inline.data
                    if isinstance(data, str):
                        data = base64.b64decode(data)
                    return GeneratedImage(
                        data=data,
                        mime_type=getattr(inline, "mime_type", None)
                        or getattr(inline, "mimeType", None)
                        or "image/png",
                        model=request.model,
                    )

        raise ImageGenerationError(_no_image_reason(response))


def _no_image_reason(response: object) -> str:
    """Why the model returned no image, phrased for the end user."""
    feedback = getattr(response, "prompt_feedback", None)
    block = str(getattr(feedback, "block_reason", "") or "")
    finish = ""
    said = ""
    for candidate in getattr(response, "candidates", None) or []:
        finish = str(getattr(candidate, "finish_reason", "") or finish)
        for part in getattr(getattr(candidate, "content", None), "parts", None) or []:
            text = getattr(part, "text", None)
            if text and not getattr(part, "thought", False):
                said = str(text).strip()
    marker = f"{block} {finish}".upper()
    if any(k in marker for k in ("SAFETY", "BLOCK", "PROHIBITED", "IMAGE_OTHER", "RECITATION")):
        return "The image model declined this request (safety filter). Try rewording it."
    if said:
        return "The image model replied with text instead of an image: " + said[:160]
    return "The image model did not return an image."
