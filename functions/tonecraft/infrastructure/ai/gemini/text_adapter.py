"""Gemini text/LLM adapter (TextGenerationPort). Runs an agent-model prompt and
returns the raw text; no SDK type escapes the adapter.

Gemini sometimes answers 503 "high demand" (or 429/500) for a model. Those are
transient, so the same model is retried a few times before giving up. Any other error is raised immediately.
"""

from __future__ import annotations

import logging
import time

from ....domain.ports import TextGenerationPort
from .client import GeminiClient

_log = logging.getLogger(__name__)

_TRANSIENT_CODES = {429, 500, 503, 504}
_RETRY_DELAY_SEC = 2.0
_ATTEMPTS = 3


def _is_transient(exc: Exception) -> bool:
    return getattr(exc, "code", None) in _TRANSIENT_CODES


class GeminiTextAdapter(TextGenerationPort):
    def __init__(self, client: GeminiClient) -> None:
        self._client = client

    def generate(self, prompt: str, model: str) -> str:
        sdk = self._client.sdk()
        last: Exception | None = None
        for attempt in range(1, _ATTEMPTS + 1):
            try:
                resp = sdk.models.generate_content(model=model, contents=prompt)  # type: ignore[attr-defined]
                return str(getattr(resp, "text", "") or "")
            except Exception as exc:  # noqa: BLE001 - SDK error types stay in the adapter
                if not _is_transient(exc):
                    raise
                last = exc
                _log.warning("Gemini transient error (model=%s attempt=%d): %s", model, attempt, exc)
                if attempt < _ATTEMPTS:
                    time.sleep(_RETRY_DELAY_SEC * attempt)
        assert last is not None
        raise last
