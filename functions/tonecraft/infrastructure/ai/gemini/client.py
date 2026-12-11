"""Thin Gemini client wrapper. The API key comes from the environment
(Secret Manager in prod, .env in the emulator) — never hard-coded, never logged.

This is the ONLY module that imports the Gemini SDK. Adapters build on it and map
SDK responses to domain types so no SDK object leaks past the adapter boundary.
The SDK import is lazy so the rest of the backend (and tests) runs without it.
"""

from __future__ import annotations

import os
from typing import Any


class GeminiClient:
    def __init__(self, api_key: str | None = None) -> None:
        self._api_key = api_key or os.environ.get("GEMINI_API_KEY", "")

    @property
    def is_configured(self) -> bool:
        return bool(self._api_key) and self._api_key != "YOUR_GEMINI_API_KEY"

    def sdk(self, api_version: str | None = None) -> object:  # pragma: no cover - needs a live key
        """Lazily construct the google-genai client.

        ``api_version`` selects the API surface. The default (v1) serves the
        generate_content adapters (text/image/transcription/scene-director) and
        the Omni video Interactions path. The **Lyria music** and **TTS** models
        live only on **v1beta** (live-verified Phase C), so those adapters pass
        ``api_version="v1beta"``.
        """
        if not self.is_configured:
            raise RuntimeError("GEMINI_API_KEY is not configured.")
        from google import genai  # type: ignore

        http_options: Any = {"api_version": api_version} if api_version else None
        return genai.Client(api_key=self._api_key, http_options=http_options)
