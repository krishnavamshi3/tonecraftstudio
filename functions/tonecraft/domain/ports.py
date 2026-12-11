"""Ports: abstract interfaces that inner layers depend on. Adapters in the
infrastructure layer implement them. Keeping ports here (inner) preserves the
Dependency Rule — application/domain never import infrastructure.

Each AI port returns DOMAIN types, never a provider SDK object.
See docs/AI_MODEL_ADAPTERS.md.
"""

from __future__ import annotations

from abc import ABC, abstractmethod
from dataclasses import dataclass

from .entities.allowed_user import AllowedUser
from .entities.authenticated_user import AccessGrant, AuthenticatedUser
from .entities.ledger import LedgerEntry
from .entities.media import FetchedMedia, GeneratedImage
from .entities.studio_status import StudioModels
from .entities.transcript import RawTranscription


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


# --- Auth / access ------------------------------------------------------------
class TokenVerifierPort(ABC):
    """Verifies a Firebase ID token and returns the authenticated identity."""

    @abstractmethod
    def verify(self, id_token: str) -> AuthenticatedUser: ...


class AllowlistPort(ABC):
    """Resolves the invite-only allowlist grant for a user (admin/approved/...)."""

    @abstractmethod
    def grant_for(self, user: AuthenticatedUser) -> AccessGrant: ...


class AllowlistAdminPort(ABC):
    """Admin management of the allowlist (admin-gated at the handler)."""

    @abstractmethod
    def list_allowed(self) -> list[AllowedUser]: ...

    @abstractmethod
    def upsert(self, user: AllowedUser) -> None: ...

    @abstractmethod
    def remove(self, email_lower: str) -> None: ...


# --- Credits ------------------------------------------------------------------
class LedgerPort(ABC):
    """Append-only credit ledger writer."""

    @abstractmethod
    def append(self, entry: LedgerEntry) -> None: ...


# --- AI capabilities ----------------------------------------------------------
@dataclass(frozen=True)
class ImageGenerationRequest:
    prompt: str
    model: str
    aspect_ratio: str = "1:1"
    image_size: str | None = None


class ImageGenerationPort(ABC):
    """Generates a single image. Returns domain bytes, never an SDK response."""

    @abstractmethod
    def generate(self, request: ImageGenerationRequest) -> GeneratedImage: ...


class ImageStoragePort(ABC):
    """Persists generated image bytes and returns a servable URL."""

    @abstractmethod
    def save_image(self, data: bytes, mime_type: str, *, prefix: str) -> str: ...


class MediaFetchPort(ABC):
    """Reads previously-stored media (e.g. an uploaded song) back as bytes."""

    @abstractmethod
    def fetch(self, url: str) -> FetchedMedia: ...


class TranscriptionPort(ABC):
    """Transcribes a song to verbatim text + loosely-timed raw segments."""

    @abstractmethod
    def transcribe(
        self, audio: bytes, mime_type: str, duration_hint_sec: int
    ) -> RawTranscription: ...


class TextGenerationPort(ABC):
    """Runs a text/LLM prompt on an agent model and returns the raw text."""

    @abstractmethod
    def generate(self, prompt: str, model: str) -> str: ...


# --- AI capability ports added per phase --------------------------------------
# class TranscriptionPort(ABC): ...
# class LlmDirectorPort(ABC): ...
# class VideoGenerationPort(ABC): ...
# class MusicPort(ABC): ...
# class VoiceoverPort(ABC): ...
