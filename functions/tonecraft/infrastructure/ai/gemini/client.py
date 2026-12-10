"""Thin Gemini client wrapper. The API key comes from the environment
(Secret Manager in prod, .env in the emulator) — never hard-coded, never logged.

This is the ONLY module that imports the Gemini SDK. Adapters build on it and map
SDK responses to domain types so no SDK object leaks past the adapter boundary.
The SDK import is lazy so the rest of the backend (and tests) runs without it.
"""

from __future__ import annotations

import os


class GeminiClient:
    def __init__(self, api_key: str | None = None) -> None:
        self._api_key = api_key or os.environ.get("GEMINI_API_KEY", "")

    @property
    def is_configured(self) -> bool:
        return bool(self._api_key) and self._api_key != "YOUR_GEMINI_API_KEY"

    def _sdk(self) -> object:  # pragma: no cover - exercised once real adapters land
        """Lazily construct the google-genai client."""
        if not self.is_configured:
            raise RuntimeError("GEMINI_API_KEY is not configured.")
        from google import genai  # type: ignore

        return genai.Client(api_key=self._api_key)
