"""Gemini text/LLM adapter (TextGenerationPort). Runs an agent-model prompt and
returns the raw text; no SDK type escapes the adapter."""

from __future__ import annotations

from ....domain.ports import TextGenerationPort
from .client import GeminiClient


class GeminiTextAdapter(TextGenerationPort):
    def __init__(self, client: GeminiClient) -> None:
        self._client = client

    def generate(self, prompt: str, model: str) -> str:
        sdk = self._client.sdk()
        resp = sdk.models.generate_content(model=model, contents=prompt)  # type: ignore[attr-defined]
        return str(getattr(resp, "text", "") or "")
