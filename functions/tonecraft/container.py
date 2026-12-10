"""Composition root. The ONLY place implementations are bound to ports and
AI providers are named. Everything else depends on abstractions.
"""

from __future__ import annotations

from .application.auth.authorize_request_use_case import AuthorizeRequestUseCase
from .application.characters.generate_character_image_use_case import (
    GenerateCharacterImageUseCase,
)
from .application.status.get_status_use_case import GetStatusUseCase
from .domain.ports import ImageGenerationPort
from .infrastructure.ai.gemini.client import GeminiClient
from .infrastructure.ai.gemini.image_adapter import GeminiImageAdapter
from .infrastructure.ai.registry import AiProviderRegistry
from .infrastructure.auth.firebase_token_verifier import FirebaseTokenVerifier
from .infrastructure.auth.firestore_allowlist import FirestoreAllowlist
from .infrastructure.config.env_config import EnvStudioConfig
from .infrastructure.media.ffmpeg_probe import FfmpegMediaProbe
from .infrastructure.persistence.firestore_ledger import FirestoreLedger
from .infrastructure.storage.gcs_image_storage import GcsImageStorage


class Container:
    def __init__(self) -> None:
        self._config = EnvStudioConfig()
        self._media = FfmpegMediaProbe()
        self._gemini = GeminiClient()

        self._registry = AiProviderRegistry()
        # The one place AI providers are named. Add new providers here only.
        self._registry.register(
            "image", "gemini", lambda cfg: GeminiImageAdapter(self._gemini)
        )

        self._verifier = FirebaseTokenVerifier()
        self._allowlist = FirestoreAllowlist()
        self._storage = GcsImageStorage()
        self._ledger = FirestoreLedger()

    @property
    def registry(self) -> AiProviderRegistry:
        return self._registry

    def get_status_use_case(self) -> GetStatusUseCase:
        return GetStatusUseCase(self._config, self._media)

    def authorize_use_case(self) -> AuthorizeRequestUseCase:
        return AuthorizeRequestUseCase(self._verifier, self._allowlist)

    def generate_character_use_case(self) -> GenerateCharacterImageUseCase:
        image: ImageGenerationPort = self._registry.resolve("image", "gemini")
        return GenerateCharacterImageUseCase(image, self._storage, self._ledger)


def build_container() -> Container:
    return Container()
