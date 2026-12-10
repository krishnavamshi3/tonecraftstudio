"""Reads configuration from the environment (Secret Manager in prod, .env in the
emulator). Implements StudioConfigPort. Never logs secret values."""

from __future__ import annotations

import os

from ...domain.entities.studio_status import StudioModels
from ...domain.ports import StudioConfigPort
from ..ai.models import default_models


class EnvStudioConfig(StudioConfigPort):
    def is_gemini_configured(self) -> bool:
        key = os.environ.get("GEMINI_API_KEY", "").strip()
        # Treat the placeholder from .env.example as "not configured".
        return bool(key) and key != "YOUR_GEMINI_API_KEY"

    def active_models(self) -> StudioModels:
        return default_models()
