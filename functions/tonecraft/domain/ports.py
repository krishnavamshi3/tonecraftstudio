"""Ports: abstract interfaces that inner layers depend on. Adapters in the
infrastructure layer implement them. Keeping ports here (inner) preserves the
Dependency Rule — application/domain never import infrastructure.

AI capability ports (transcription, director, image, video, music, voiceover)
are added here as those capabilities are ported; each returns DOMAIN types,
never a provider SDK object. See docs/AI_MODEL_ADAPTERS.md.
"""

from __future__ import annotations

from abc import ABC, abstractmethod

from .entities.studio_status import StudioModels


class StudioConfigPort(ABC):
    """Reports studio configuration (keys present, active model ids)."""

    @abstractmethod
    def is_gemini_configured(self) -> bool: ...

    @abstractmethod
    def active_models(self) -> StudioModels: ...


class MediaProbePort(ABC):
    """Probes media tooling availability (ffmpeg/ffprobe) for assembly."""

    @abstractmethod
    def ffmpeg_available(self) -> bool: ...


# --- AI capability ports (stubs declared now, implemented per phase) ----------
# Signatures stay provider-agnostic and return domain result types.
#
# class TranscriptionPort(ABC): ...
# class LlmDirectorPort(ABC): ...
# class ImageGenerationPort(ABC): ...
# class VideoGenerationPort(ABC): ...
# class MusicPort(ABC): ...
# class VoiceoverPort(ABC): ...
