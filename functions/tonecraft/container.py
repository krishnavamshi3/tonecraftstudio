"""Composition root. The ONLY place implementations are bound to ports and
AI providers are named. Everything else depends on abstractions.
"""

from __future__ import annotations

import os

from .application.admin.manage_allowlist_use_case import ManageAllowlistUseCase
from .application.auth.authorize_request_use_case import AuthorizeRequestUseCase
from .application.characters.generate_character_image_use_case import (
    GenerateCharacterImageUseCase,
)
from .application.scripts.generate_script_use_case import GenerateScriptUseCase
from .application.status.get_status_use_case import GetStatusUseCase
from .application.transcription.transcribe_song_use_case import (
    TranscribeSongUseCase,
)
from .domain.ports import (
    ImageGenerationPort,
    TextGenerationPort,
    TranscriptionPort,
)
from .infrastructure.ai.gemini.client import GeminiClient
from .infrastructure.ai.gemini.image_adapter import GeminiImageAdapter
from .infrastructure.ai.gemini.text_adapter import GeminiTextAdapter
from .infrastructure.ai.gemini.transcription_adapter import (
    GeminiTranscriptionAdapter,
)
from .infrastructure.ai.registry import AiProviderRegistry
from .infrastructure.auth.firebase_token_verifier import FirebaseTokenVerifier
from .infrastructure.auth.firestore_allowlist import FirestoreAllowlist
from .infrastructure.auth.firestore_allowlist_admin import FirestoreAllowlistAdmin
from .infrastructure.config.env_config import EnvStudioConfig
from .infrastructure.media.ffmpeg_probe import FfmpegMediaProbe
from .infrastructure.media.gcs_media_fetch import GcsMediaFetch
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
        self._registry.register(
            "transcription",
            "gemini",
            lambda cfg: GeminiTranscriptionAdapter(self._gemini),
        )
        self._registry.register(
            "text", "gemini", lambda cfg: GeminiTextAdapter(self._gemini)
        )

        self._admin_email = os.environ.get("STUDIO_ADMIN_EMAIL", "")
        self._verifier = FirebaseTokenVerifier()
        self._allowlist = FirestoreAllowlist(self._admin_email)
        self._allowlist_admin = FirestoreAllowlistAdmin()
        self._storage = GcsImageStorage()
        self._media_fetch = GcsMediaFetch()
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

    def manage_allowlist_use_case(self) -> ManageAllowlistUseCase:
        return ManageAllowlistUseCase(self._allowlist_admin, self._admin_email)

    def transcribe_song_use_case(self) -> TranscribeSongUseCase:
        transcription: TranscriptionPort = self._registry.resolve(
            "transcription", "gemini"
        )
        return TranscribeSongUseCase(
            self._media_fetch, transcription, self._ledger
        )

    def generate_script_use_case(self) -> GenerateScriptUseCase:
        text_gen: TextGenerationPort = self._registry.resolve("text", "gemini")
        return GenerateScriptUseCase(text_gen, self._ledger)


def build_container() -> Container:
    return Container()
