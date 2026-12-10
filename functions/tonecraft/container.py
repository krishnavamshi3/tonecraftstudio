"""Composition root. The ONLY place implementations are bound to ports and
AI providers are named. Everything else depends on abstractions.
"""

from __future__ import annotations

from .application.status.get_status_use_case import GetStatusUseCase
from .infrastructure.ai.registry import AiProviderRegistry
from .infrastructure.config.env_config import EnvStudioConfig
from .infrastructure.media.ffmpeg_probe import FfmpegMediaProbe


class Container:
    def __init__(self) -> None:
        self._config = EnvStudioConfig()
        self._media = FfmpegMediaProbe()
        self._registry = AiProviderRegistry()
        # Phase 1+: register AI provider adapters here, e.g.
        #   from .infrastructure.ai.gemini.image_adapter import GeminiImageAdapter
        #   self._registry.register("image", "gemini",
        #       lambda cfg: GeminiImageAdapter(GeminiClient(), cfg))

    @property
    def registry(self) -> AiProviderRegistry:
        return self._registry

    def get_status_use_case(self) -> GetStatusUseCase:
        return GetStatusUseCase(self._config, self._media)


def build_container() -> Container:
    return Container()
