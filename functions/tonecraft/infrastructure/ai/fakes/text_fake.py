"""Fake text generation (tests; no network, no key)."""

from __future__ import annotations

from ....domain.ports import TextGenerationPort


class FakeTextGeneration(TextGenerationPort):
    def __init__(self, *, text: str = "", fail: bool = False) -> None:
        self._text = text
        self._fail = fail
        self.last_prompt: str | None = None
        self.last_model: str | None = None

    def generate(self, prompt: str, model: str) -> str:
        self.last_prompt = prompt
        self.last_model = model
        if self._fail:
            raise RuntimeError("text model unavailable")
        return self._text
