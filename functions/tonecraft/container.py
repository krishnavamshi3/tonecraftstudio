"""Composition root. The ONLY place implementations are bound to ports and
AI providers are named. Everything else depends on abstractions.
"""

from __future__ import annotations

import os

from .application.admin.manage_allowlist_use_case import ManageAllowlistUseCase
from .application.assembly.assemble_video_use_case import AssembleVideoUseCase
from .application.audio.draft_music_prompt_use_case import DraftMusicPromptUseCase
from .application.audio.generate_background_music_use_case import (
    GenerateBackgroundMusicUseCase,
)
from .application.audio.generate_scene_voiceover_use_case import (
    GenerateSceneVoiceoverUseCase,
)
from .application.audio.generate_song_use_case import GenerateSongUseCase
from .application.audio.generate_voiceover_use_case import (
    GenerateVoiceoverUseCase,
)
from .application.audio.probe_audio_use_case import ProbeAudioUseCase
from .application.auth.authorize_request_use_case import AuthorizeRequestUseCase
from .application.cast.suggest_cast_use_case import SuggestCastUseCase
from .application.characters.generate_character_image_use_case import (
    GenerateCharacterImageUseCase,
)
from .application.credits.budget_guard import BudgetGuard
from .application.formats.validate_format_use_case import ValidateFormatUseCase
from .application.frames.generate_frame_use_case import GenerateFrameUseCase
from .application.ideation.ideate_concept_use_case import IdeateConceptUseCase
from .application.jobs.job_coordinator import JobCoordinator
from .application.publishing.draft_youtube_metadata_use_case import (
    DraftYoutubeMetadataUseCase,
)
from .application.publishing.youtube_use_cases import (
    CompleteYoutubeOAuthUseCase,
    ConnectYoutubeUseCase,
    DisconnectYoutubeUseCase,
    GetYoutubeStatusUseCase,
    PublishToYoutubeUseCase,
)
from .application.ratelimit.rate_limit_guard import RateLimitGuard
from .application.scenes.direct_scenes_use_case import DirectScenesUseCase
from .application.scenes.generate_scene_use_case import GenerateSceneUseCase
from .application.scenes.recommend_scenes_use_case import RecommendScenesUseCase
from .application.scripts.generate_script_use_case import GenerateScriptUseCase
from .application.status.get_status_use_case import GetStatusUseCase
from .application.transcription.transcribe_song_use_case import (
    TranscribeSongUseCase,
)
from .domain.ports import (
    ImageGenerationPort,
    MediaAssemblyPort,
    MediaProbePort,
    MusicGenerationPort,
    SceneDirectorPort,
    SceneRedirectorPort,
    TextGenerationPort,
    TranscriptionPort,
    VideoFrameExtractorPort,
    VideoGenerationPort,
    VoiceoverPort,
    YoutubeOAuthPort,
    YoutubeStorePort,
    YoutubeUploadPort,
)
from .infrastructure.ai.fakes.audio_gen_fakes import (
    FakeMusicGeneration,
    FakeVoiceover,
)
from .infrastructure.ai.fakes.image_fake import FakeImageGenerator
from .infrastructure.ai.fakes.scene_director_fake import FakeSceneDirector
from .infrastructure.ai.fakes.scene_redirector_fake import FakeSceneRedirector
from .infrastructure.ai.fakes.text_fake import FakeTextGeneration
from .infrastructure.ai.fakes.transcription_fake import FakeTranscription
from .infrastructure.ai.fakes.video_fake import FakeVideoGenerator
from .infrastructure.ai.gemini.client import GeminiClient
from .infrastructure.ai.gemini.image_adapter import GeminiImageAdapter
from .infrastructure.ai.gemini.lyria_adapter import GeminiLyriaAdapter
from .infrastructure.ai.gemini.scene_director_adapter import (
    GeminiSceneDirectorAdapter,
)
from .infrastructure.ai.gemini.scene_redirector_adapter import (
    GeminiSceneRedirectorAdapter,
)
from .infrastructure.ai.gemini.text_adapter import GeminiTextAdapter
from .infrastructure.ai.gemini.transcription_adapter import (
    GeminiTranscriptionAdapter,
)
from .infrastructure.ai.gemini.tts_adapter import GeminiTtsAdapter
from .infrastructure.ai.gemini.video_adapter import GeminiOmniVideoAdapter
from .infrastructure.ai.registry import AiProviderRegistry
from .infrastructure.auth.firebase_token_verifier import FirebaseTokenVerifier
from .infrastructure.auth.firestore_allowlist import FirestoreAllowlist
from .infrastructure.auth.firestore_allowlist_admin import FirestoreAllowlistAdmin
from .infrastructure.config.env_config import (
    EnvStudioConfig,
    fake_ai_enabled,
    rate_limit_config_from_env,
    youtube_config_from_env,
)
from .infrastructure.media.ffmpeg_assembler import FfmpegMediaAssembler
from .infrastructure.media.ffmpeg_probe import FfmpegMediaProbe
from .infrastructure.media.ffprobe_adapter import FfprobeAudioAdapter
from .infrastructure.media.frame_extractor import (
    FfmpegVideoFrameExtractor,
    RemoteVideoFrameExtractor,
)
from .infrastructure.media.gcs_media_fetch import GcsMediaFetch
from .infrastructure.media.oidc import make_oidc_token_provider
from .infrastructure.media.remote_assembler import RemoteMediaAssembler
from .infrastructure.media.remote_probe import RemoteMediaProbe
from .infrastructure.persistence.firestore_jobs import FirestoreJobStore
from .infrastructure.persistence.firestore_ledger import FirestoreLedger
from .infrastructure.persistence.firestore_ledger_read import FirestoreLedgerRead
from .infrastructure.persistence.firestore_project_budget import (
    FirestoreProjectBudget,
)
from .infrastructure.persistence.firestore_scene_media import FirestoreScenePersistence
from .infrastructure.ratelimit.firestore_usage_counter import FirestoreUsageCounter
from .infrastructure.storage.gcs_audio_storage import GcsAudioStorage
from .infrastructure.storage.gcs_image_storage import GcsImageStorage
from .infrastructure.storage.gcs_video_storage import GcsVideoStorage
from .infrastructure.youtube.fakes import (
    FakeYoutubeOAuth,
    FakeYoutubeUploader,
    InMemoryYoutubeStore,
)
from .infrastructure.youtube.firestore_youtube_store import FirestoreYoutubeStore
from .infrastructure.youtube.google_oauth import GoogleYoutubeOAuth
from .infrastructure.youtube.google_uploader import GoogleYoutubeUploader
from .infrastructure.youtube.http import UrllibTransport


class Container:
    def __init__(self) -> None:
        self._config = EnvStudioConfig()
        self._gemini = GeminiClient()

        # ffmpeg assembly runs on the dedicated Cloud Run render image (ADR-0002);
        # the Functions runtime has no ffmpeg binary. When ASSEMBLY_SERVICE_URL is
        # set we POST the resolved AssemblySpec to that service; otherwise we keep
        # the in-process ffmpeg path (used only where ffmpeg is actually present —
        # local/integration — and otherwise reported unavailable by the probe).
        assembly_service_url = os.environ.get("ASSEMBLY_SERVICE_URL", "").strip()
        self._media: MediaProbePort
        self._assembler: MediaAssemblyPort
        # The scene-extension continuity fallback also needs ffmpeg (last-frame
        # extraction), so it rides the same render service as assembly.
        self._frame_extractor: VideoFrameExtractorPort
        if assembly_service_url:
            self._media = RemoteMediaProbe()
            # The render service is private (--no-allow-unauthenticated): every
            # call carries an OIDC token for the service URL (roles/run.invoker).
            token_provider = make_oidc_token_provider()
            self._assembler = RemoteMediaAssembler(
                assembly_service_url, token_provider=token_provider
            )
            self._frame_extractor = RemoteVideoFrameExtractor(
                assembly_service_url, token_provider=token_provider
            )
        else:
            self._media = FfmpegMediaProbe()
            self._assembler = FfmpegMediaAssembler()
            self._frame_extractor = FfmpegVideoFrameExtractor()

        self._registry = AiProviderRegistry()
        # The one place AI providers are named. Add new providers here only.
        # USE_FAKE_AI=true (emulator only) binds the offline fakes under the same
        # provider names, so no Gemini key is needed and nothing is billed.
        if fake_ai_enabled():
            self._register_fake_ai()
        else:
            self._register_gemini()

        self._admin_email = os.environ.get("STUDIO_ADMIN_EMAIL", "")
        self._verifier = FirebaseTokenVerifier()
        self._allowlist = FirestoreAllowlist(self._admin_email)
        self._allowlist_admin = FirestoreAllowlistAdmin()
        self._storage = GcsImageStorage()
        self._audio_storage = GcsAudioStorage()
        self._video_storage = GcsVideoStorage()
        self._media_fetch = GcsMediaFetch()
        self._audio_probe = FfprobeAudioAdapter()
        self._ledger = FirestoreLedger()
        # Budget enforcement: reads the project's cap + its ledger spend so a
        # billed action can be refused before any paid API call.
        self._budget = BudgetGuard(FirestoreProjectBudget(), FirestoreLedgerRead())
        # Gemini rate-limit guard: refuses a call before it reaches the provider
        # when a configured usage window is full (a clean 429, not a provider
        # quota error). Counters are shared across instances via Firestore so a
        # *global* cap is not multiplied by the instance count. All limits default
        # to 0 (disabled), so this is a no-op until GEMINI_RL_* is set.
        self._rate_limiter = RateLimitGuard(FirestoreUsageCounter(), rate_limit_config_from_env())
        # Async job lifecycle store for long jobs (frames/scenes/assembly).
        self._jobs = FirestoreJobStore()
        self._scene_media = FirestoreScenePersistence()
        self._youtube_config = youtube_config_from_env()
        self._youtube_store: YoutubeStorePort
        self._youtube_oauth: YoutubeOAuthPort
        self._youtube_uploader: YoutubeUploadPort
        if fake_ai_enabled():  # emulator: no Google calls, nothing is uploaded
            self._youtube_store = InMemoryYoutubeStore()
            self._youtube_oauth = FakeYoutubeOAuth()
            self._youtube_uploader = FakeYoutubeUploader()
        else:
            http = UrllibTransport()
            client_id = os.environ.get("YOUTUBE_CLIENT_ID", "").strip()
            client_secret = os.environ.get("YOUTUBE_CLIENT_SECRET", "").strip()
            self._youtube_store = FirestoreYoutubeStore()
            self._youtube_oauth = GoogleYoutubeOAuth(
                client_id, client_secret, os.environ.get("YOUTUBE_REDIRECT_URI", "").strip(), http
            )
            self._youtube_uploader = GoogleYoutubeUploader(client_id, client_secret, http)

    def _register_gemini(self) -> None:
        self._registry.register("image", "gemini", lambda cfg: GeminiImageAdapter(self._gemini))
        self._registry.register(
            "transcription",
            "gemini",
            lambda cfg: GeminiTranscriptionAdapter(self._gemini),
        )
        self._registry.register("text", "gemini", lambda cfg: GeminiTextAdapter(self._gemini))
        self._registry.register("music", "lyria", lambda cfg: GeminiLyriaAdapter(self._gemini))
        self._registry.register(
            "voiceover", "gemini-tts", lambda cfg: GeminiTtsAdapter(self._gemini)
        )
        self._registry.register(
            "director", "gemini", lambda cfg: GeminiSceneDirectorAdapter(self._gemini)
        )
        self._registry.register(
            "redirector",
            "gemini",
            lambda cfg: GeminiSceneRedirectorAdapter(self._gemini),
        )
        self._registry.register("video", "gemini", lambda cfg: GeminiOmniVideoAdapter(self._gemini))

    def _register_fake_ai(self) -> None:
        """Offline fakes under the production provider names (emulator only)."""
        reg = self._registry
        reg.register("image", "gemini", lambda cfg: FakeImageGenerator())
        reg.register("transcription", "gemini", lambda cfg: FakeTranscription(raw_text="la la la"))
        reg.register(
            "text", "gemini", lambda cfg: FakeTextGeneration(text="Once upon a lullaby...")
        )
        reg.register("music", "lyria", lambda cfg: FakeMusicGeneration())
        reg.register("voiceover", "gemini-tts", lambda cfg: FakeVoiceover())
        reg.register("director", "gemini", lambda cfg: FakeSceneDirector())
        reg.register("redirector", "gemini", lambda cfg: FakeSceneRedirector())
        reg.register("video", "gemini", lambda cfg: FakeVideoGenerator())

    @property
    def registry(self) -> AiProviderRegistry:
        return self._registry

    def job_coordinator(self) -> JobCoordinator:
        """Wraps a long job (frame/scene/assembly) in the watchable job
        lifecycle (ARCHITECTURE §6)."""
        return JobCoordinator(self._jobs)

    def get_status_use_case(self) -> GetStatusUseCase:
        return GetStatusUseCase(self._config, self._media)

    def authorize_use_case(self) -> AuthorizeRequestUseCase:
        return AuthorizeRequestUseCase(self._verifier, self._allowlist)

    def generate_character_use_case(self) -> GenerateCharacterImageUseCase:
        image: ImageGenerationPort = self._registry.resolve("image", "gemini")
        return GenerateCharacterImageUseCase(
            image,
            self._storage,
            self._ledger,
            self._budget,
            self._rate_limiter,
            self._media_fetch,
        )

    def manage_allowlist_use_case(self) -> ManageAllowlistUseCase:
        return ManageAllowlistUseCase(self._allowlist_admin, self._admin_email)

    def transcribe_song_use_case(self) -> TranscribeSongUseCase:
        transcription: TranscriptionPort = self._registry.resolve("transcription", "gemini")
        return TranscribeSongUseCase(
            self._media_fetch,
            transcription,
            self._ledger,
            self._budget,
            self._rate_limiter,
        )

    def validate_format_use_case(self) -> ValidateFormatUseCase:
        return ValidateFormatUseCase()

    def generate_script_use_case(self) -> GenerateScriptUseCase:
        text_gen: TextGenerationPort = self._registry.resolve("text", "gemini")
        return GenerateScriptUseCase(text_gen, self._ledger, self._budget, self._rate_limiter)

    def suggest_cast_use_case(self) -> SuggestCastUseCase:
        text_gen: TextGenerationPort = self._registry.resolve("text", "gemini")
        return SuggestCastUseCase(text_gen, self._ledger, self._budget, self._rate_limiter)

    def ideate_concept_use_case(self) -> IdeateConceptUseCase:
        text_gen: TextGenerationPort = self._registry.resolve("text", "gemini")
        return IdeateConceptUseCase(text_gen, self._ledger, self._budget, self._rate_limiter)

    def probe_audio_use_case(self) -> ProbeAudioUseCase:
        return ProbeAudioUseCase(self._media_fetch, self._audio_probe)

    def generate_song_use_case(self) -> GenerateSongUseCase:
        music: MusicGenerationPort = self._registry.resolve("music", "lyria")
        return GenerateSongUseCase(
            music,
            self._audio_storage,
            self._audio_probe,
            self._ledger,
            self._budget,
            self._rate_limiter,
        )

    def draft_music_prompt_use_case(self) -> DraftMusicPromptUseCase:
        text_gen: TextGenerationPort = self._registry.resolve("text", "gemini")
        return DraftMusicPromptUseCase(text_gen, self._ledger, self._budget, self._rate_limiter)

    def connect_youtube_use_case(self) -> ConnectYoutubeUseCase:
        return ConnectYoutubeUseCase(self._youtube_oauth, self._youtube_config)

    def complete_youtube_oauth_use_case(self) -> CompleteYoutubeOAuthUseCase:
        return CompleteYoutubeOAuthUseCase(
            self._youtube_oauth, self._youtube_store, self._youtube_config
        )

    def youtube_status_use_case(self) -> GetYoutubeStatusUseCase:
        return GetYoutubeStatusUseCase(self._youtube_store, self._youtube_config)

    def disconnect_youtube_use_case(self) -> DisconnectYoutubeUseCase:
        return DisconnectYoutubeUseCase(self._youtube_oauth, self._youtube_store)

    def publish_to_youtube_use_case(self) -> PublishToYoutubeUseCase:
        return PublishToYoutubeUseCase(
            self._youtube_uploader, self._youtube_store, self._media_fetch, self._youtube_config
        )

    def draft_youtube_metadata_use_case(self) -> DraftYoutubeMetadataUseCase:
        text_gen: TextGenerationPort = self._registry.resolve("text", "gemini")
        return DraftYoutubeMetadataUseCase(text_gen, self._ledger, self._budget, self._rate_limiter)

    def generate_background_music_use_case(self) -> GenerateBackgroundMusicUseCase:
        music: MusicGenerationPort = self._registry.resolve("music", "lyria")
        return GenerateBackgroundMusicUseCase(
            music,
            self._audio_storage,
            self._audio_probe,
            self._ledger,
            self._scene_media,
            self._budget,
            self._rate_limiter,
        )

    def generate_voiceover_use_case(self) -> GenerateVoiceoverUseCase:
        voiceover: VoiceoverPort = self._registry.resolve("voiceover", "gemini-tts")
        return GenerateVoiceoverUseCase(
            voiceover,
            self._audio_storage,
            self._audio_probe,
            self._ledger,
            self._budget,
            self._rate_limiter,
        )

    def generate_scene_voiceover_use_case(self) -> GenerateSceneVoiceoverUseCase:
        return GenerateSceneVoiceoverUseCase(
            self.generate_voiceover_use_case(), self._scene_media
        )

    def recommend_scenes_use_case(self) -> RecommendScenesUseCase:
        director: SceneDirectorPort = self._registry.resolve("director", "gemini")
        return RecommendScenesUseCase(
            director,
            self._media_fetch,
            self._ledger,
            self._budget,
            self._rate_limiter,
        )

    def direct_scenes_use_case(self) -> DirectScenesUseCase:
        redirector: SceneRedirectorPort = self._registry.resolve("redirector", "gemini")
        return DirectScenesUseCase(redirector, self._ledger, self._budget, self._rate_limiter)

    def generate_scene_use_case(self) -> GenerateSceneUseCase:
        video: VideoGenerationPort = self._registry.resolve("video", "gemini")
        return GenerateSceneUseCase(
            video,
            self._video_storage,
            self._media_fetch,
            self._ledger,
            self._budget,
            self._rate_limiter,
            frame_extractor=self._frame_extractor,
            scenes=self._scene_media,
        )

    def generate_frame_use_case(self) -> GenerateFrameUseCase:
        image: ImageGenerationPort = self._registry.resolve("image", "gemini")
        return GenerateFrameUseCase(
            image,
            self._storage,
            self._media_fetch,
            self._ledger,
            self._budget,
            self._rate_limiter,
            scenes=self._scene_media,
        )

    def assemble_video_use_case(self) -> AssembleVideoUseCase:
        return AssembleVideoUseCase(
            self._media, self._media_fetch, self._assembler, self._video_storage
        )


def build_container() -> Container:
    return Container()
