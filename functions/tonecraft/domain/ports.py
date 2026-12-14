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
from .entities.audio import AudioMetadata, GeneratedAudio
from .entities.authenticated_user import AccessGrant, AuthenticatedUser
from .entities.job import Job
from .entities.ledger import LedgerEntry
from .entities.media import FetchedMedia, GeneratedImage, GeneratedVideo
from .entities.scene import RawDirectorResult, RawSceneRecommendation
from .entities.scene_media import ClipClaim, ClipSnapshot, VoiceoverClaim
from .entities.studio_status import StudioModels
from .entities.transcript import RawTranscription
from .entities.youtube import UploadedVideo, YoutubeAccount, YoutubeUpload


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


class LedgerReadPort(ABC):
    """Reads how many credits a project has already spent (ledger sum). Used by
    budget enforcement before a billed action runs."""

    @abstractmethod
    def total_credits(self, owner_id: str, project_id: str) -> int: ...


class ProjectBudgetPort(ABC):
    """Reads a project's optional credit budget cap (None = no cap), scoped to
    its owner so one user cannot probe another's budget."""

    @abstractmethod
    def budget_for(self, owner_id: str, project_id: str) -> float | None: ...


# --- Rate limiting ------------------------------------------------------------
@dataclass(frozen=True)
class ReserveResult:
    """Outcome of one atomic fixed-window reservation. `allowed` is False when the
    window already holds `limit` reservations; `retry_after_seconds` is the time
    until that window resets (so the caller can surface a retry hint)."""

    allowed: bool
    retry_after_seconds: int = 0


class UsageCounterPort(ABC):
    """Durable fixed-window usage counter shared across function instances.

    `try_reserve` atomically increments the counter for `scope`'s current window
    and reports whether the reservation stayed within `limit`. One call == one
    guarded dimension (e.g. a per-user-per-minute bucket). Reserving nothing when
    over the limit keeps a refused call from consuming a slot."""

    @abstractmethod
    def try_reserve(
        self, scope: str, limit: int, window_seconds: int, now_epoch: int
    ) -> ReserveResult: ...


# --- Async jobs ---------------------------------------------------------------
class JobStorePort(ABC):
    """Writes the long-running job lifecycle doc the client watches
    (ARCHITECTURE §6): `create` a `generating` doc, then `mark_ready` with the
    result contract or `mark_error`. Server-only writer; clients read their own
    docs. `owner_id` is passed on every call so an adapter can owner-scope the
    write defensively."""

    @abstractmethod
    def create(self, job: Job) -> None: ...

    @abstractmethod
    def mark_ready(self, job_id: str, owner_id: str, result: dict[str, object]) -> None: ...

    @abstractmethod
    def mark_error(self, job_id: str, owner_id: str, message: str) -> None: ...


class ScenePersistencePort(ABC):
    """Writes generated media onto the scene document (server-side), so a clip or
    frame is attached even if the client that asked for it has gone away. Every
    call is owner-scoped; a missing scene doc is a no-op (`NOT_FOUND`) so callers
    degrade to the client write."""

    @abstractmethod
    def get_ready_clip(
        self, owner_id: str, project_id: str, scene_id: str, aspect_ratio: str
    ) -> ClipSnapshot | None: ...

    @abstractmethod
    def claim_clip(
        self,
        owner_id: str,
        project_id: str,
        scene_id: str,
        aspect_ratio: str,
        *,
        force: bool,
    ) -> ClipClaim:
        """Atomically decide + mark the clip `generating` when CLAIMED."""

    @abstractmethod
    def save_clip(
        self,
        owner_id: str,
        project_id: str,
        scene_id: str,
        aspect_ratio: str,
        *,
        clip_url: str,
        interaction_id: str | None,
    ) -> None: ...

    @abstractmethod
    def fail_clip(
        self,
        owner_id: str,
        project_id: str,
        scene_id: str,
        aspect_ratio: str,
        *,
        message: str,
    ) -> None:
        """Release a claim: back to `ready` if a clip already exists, else `error`."""

    @abstractmethod
    def begin_frame(
        self, owner_id: str, project_id: str, scene_id: str, tier: str
    ) -> None: ...

    @abstractmethod
    def save_frame(
        self,
        owner_id: str,
        project_id: str,
        scene_id: str,
        tier: str,
        *,
        frame_url: str,
        image_size: str,
        reprompted: bool,
    ) -> None: ...

    @abstractmethod
    def fail_frame(
        self,
        owner_id: str,
        project_id: str,
        scene_id: str,
        tier: str,
        *,
        message: str,
    ) -> None: ...

    @abstractmethod
    def claim_voiceover(
        self,
        owner_id: str,
        project_id: str,
        scene_id: str,
        *,
        script: str,
        force: bool,
    ) -> VoiceoverClaim:
        """Atomically decide + mark the voice-over `generating` when CLAIMED."""

    @abstractmethod
    def save_voiceover(
        self,
        owner_id: str,
        project_id: str,
        scene_id: str,
        *,
        url: str,
        duration_sec: float,
        text: str,
    ) -> None: ...

    @abstractmethod
    def fail_voiceover(
        self, owner_id: str, project_id: str, scene_id: str, *, message: str
    ) -> None:
        """Release a claim: back to `ready` if one exists, else `error`."""

    # --- background music (one track per project: `projects/{p}/music/track`) ---
    @abstractmethod
    def claim_music(
        self, owner_id: str, project_id: str, *, prompt: str, force: bool
    ) -> VoiceoverClaim:
        """Atomically decide + mark the project's music `generating` when CLAIMED.
        Same outcomes as a voice-over: a ready track made from this exact prompt is
        reused (0 credits); one already generating is IN_PROGRESS."""

    @abstractmethod
    def save_music(
        self,
        owner_id: str,
        project_id: str,
        *,
        url: str,
        duration_sec: float,
        text: str,
    ) -> None: ...

    @abstractmethod
    def fail_music(self, owner_id: str, project_id: str, *, message: str) -> None:
        """Release a claim: back to `ready` if one exists, else `error`."""


# --- AI capabilities ----------------------------------------------------------
@dataclass(frozen=True)
class ImageGenerationRequest:
    prompt: str
    model: str
    aspect_ratio: str = "1:1"
    image_size: str | None = None
    # Optional multimodal reference images (base frame, character sheets, prior
    # keyframe) attached before the text prompt — used by frame generation.
    reference_images: tuple[FetchedMedia, ...] = ()


class ImageGenerationError(RuntimeError):
    """The image model answered but produced no image. `reason` is a short,
    user-safe explanation (safety block, text-only reply, ...)."""

    def __init__(self, reason: str) -> None:
        super().__init__(reason)
        self.reason = reason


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


@dataclass(frozen=True)
class SceneDirectorRequest:
    """A scene-timeline planning request. `audio` is attached inline for models
    without a timestamped transcript (e.g. a Lyria song or TTS voice-over)."""

    prompt: str
    model: str
    audio: FetchedMedia | None = None


class SceneDirectorPort(ABC):
    """Plans an audio-synced scene timeline (structured JSON) and returns it as
    provider-agnostic domain types."""

    @abstractmethod
    def recommend(self, request: SceneDirectorRequest) -> RawSceneRecommendation: ...


@dataclass(frozen=True)
class SceneRedirectRequest:
    """A per-scene re-direction request for the low-cost Director Agent."""

    prompt: str
    model: str


class SceneRedirectorPort(ABC):
    """Runs the Project Director Agent over an existing timeline: returns scene
    patches + an updated memory file as provider-agnostic domain types."""

    @abstractmethod
    def direct(self, request: SceneRedirectRequest) -> RawDirectorResult: ...


class AudioProbePort(ABC):
    """Probes audio bytes for duration/sample-rate/channels (ffprobe)."""

    @abstractmethod
    def probe(self, data: bytes, mime_type: str) -> AudioMetadata: ...


class AudioStoragePort(ABC):
    """Persists generated audio bytes and returns a servable URL."""

    @abstractmethod
    def save_audio(self, data: bytes, mime_type: str, *, prefix: str) -> str: ...


@dataclass(frozen=True)
class MusicGenerationRequest:
    lyrics: str
    model: str
    style: str = ""
    duration_sec: int | None = None


class MusicGenerationPort(ABC):
    """Generates a song/music track (e.g. Lyria). Returns domain bytes."""

    @abstractmethod
    def generate(self, request: MusicGenerationRequest) -> GeneratedAudio: ...


@dataclass(frozen=True)
class VoiceTurn:
    """One turn in a multi-speaker voiceover. `speaker` must match a label in
    `VoiceoverRequest.speaker_voices`; `style` is a per-turn mood/expression
    direction (e.g. "cheerful", "whispering", "soothing lullaby")."""

    text: str
    speaker: str | None = None
    style: str | None = None


@dataclass(frozen=True)
class VoiceoverRequest:
    """Fine-grained TTS request. **Single-voice** path: `text` + `voice` (+ optional
    `style`/`language`). **Multi-speaker** path: `turns` (2+ labelled lines) +
    `speaker_voices` (2–10 `(label, voice)` pairs), each turn optionally carrying
    its own `style`. Styles map to per-span speech annotations; `mime_type` picks
    the output codec. All new fields default so the single-voice call is unchanged."""

    text: str
    model: str
    voice: str = ""
    style: str | None = None
    language: str | None = None
    mime_type: str = "audio/mp3"
    turns: tuple[VoiceTurn, ...] = ()
    speaker_voices: tuple[tuple[str, str], ...] = ()

    @property
    def is_multi_speaker(self) -> bool:
        return bool(self.turns) and len(self.speaker_voices) >= 2


class VoiceoverPort(ABC):
    """Synthesizes speech/voiceover (TTS). Returns domain bytes."""

    @abstractmethod
    def synthesize(self, request: VoiceoverRequest) -> GeneratedAudio: ...


@dataclass(frozen=True)
class VideoGenerationRequest:
    """A per-scene video clip request. `reference_media` carries the approved
    starting keyframe + character sheets (attached before the text prompt).
    `previous_interaction_id` chains a seamless multi-turn extension."""

    prompt: str
    model: str
    aspect_ratio: str  # '16:9' | '9:16'
    duration_sec: int
    resolution: str  # '360p' | '720p' | '1080p' | '4k'
    reference_media: tuple[FetchedMedia, ...] = ()
    previous_interaction_id: str | None = None


class VideoGenerationPort(ABC):
    """Generates a single scene video clip. Returns domain bytes + the
    interaction id, never an SDK response."""

    @abstractmethod
    def generate(self, request: VideoGenerationRequest) -> GeneratedVideo: ...


class VideoStoragePort(ABC):
    """Persists generated video bytes and returns a servable URL."""

    @abstractmethod
    def save_video(self, data: bytes, mime_type: str, *, prefix: str) -> str: ...


# --- Media assembly (ffmpeg) --------------------------------------------------
@dataclass(frozen=True)
class AssemblySegment:
    """One prepared timeline segment: either an AI video clip (looped/trimmed to
    `duration_sec`) or a still image (held for `duration_sec`, the animatic
    fallback). `audio_start_sec` is where this segment's audio window begins in
    the master track."""

    index: int
    media: FetchedMedia
    is_still: bool
    duration_sec: int
    audio_start_sec: int
    # Seconds of dissolve into this segment from the previous one (0 = hard join).
    # The timeline length is unchanged: see infrastructure/media/video_join.py.
    crossfade_in_sec: float = 0.0


@dataclass(frozen=True)
class AssemblyVoiceover:
    """A scene's voice-over placed on the final timeline: it starts when the scene
    does and is fitted to `slot_sec` (the scene's length). `duration_sec` is the
    generated audio's real length, so the mixer can speed up a slightly long one."""

    media: FetchedMedia
    start_sec: float
    slot_sec: float
    duration_sec: float


@dataclass(frozen=True)
class AssemblySpec:
    """A fully-resolved render job for the ffmpeg assembler: normalized segments
    concatenated over a sliced master-audio timeline, muxed to one MP4, with
    optional burned-in subtitles. All media is attached inline as bytes so the
    adapter never reaches back into storage."""

    segments: tuple[AssemblySegment, ...]
    # None => keep each clip's own (generated speech) audio, e.g. story flow.
    audio: FetchedMedia | None
    target_width: int
    target_height: int
    fps: int = 24
    srt: str | None = None
    subtitle_font_size: int = 22
    subtitle_margin_v: int = 42
    # Optional extras mixed over the finished video's own audio: per-scene
    # voice-overs (the music and the clips' sound duck while they speak) and a
    # background music bed looped to the video's length.
    voiceovers: tuple[AssemblyVoiceover, ...] = ()
    music: FetchedMedia | None = None


class MediaAssemblyPort(ABC):
    """Stitches prepared segments + master audio into one MP4 (ffmpeg). Returns
    domain bytes, never a file path or an SDK object. Runs on a dedicated Cloud
    Run image with ffmpeg (ADR-0002)."""

    @abstractmethod
    def assemble(self, spec: AssemblySpec) -> GeneratedVideo: ...


class VideoFrameExtractorPort(ABC):
    """Extracts the final rendered frame of a video clip as a still image.

    This is the continuity primitive behind the scene-extension *fallback*: when
    the video model cannot chain natively (no `previous_interaction_id`), the
    last frame of the previous clip seeds a fresh image-conditioned shot so the
    next scene still starts from the exact ending composition. Returns domain
    image bytes, never a file path or an SDK object. Like assembly, the real
    implementation needs ffmpeg and runs on the Cloud Run render image
    (ADR-0002); the Functions runtime has no ffmpeg binary."""

    @abstractmethod
    def extract_last_frame(self, video: FetchedMedia) -> GeneratedImage: ...


# --- YouTube publishing ---------------------------------------------------------
class YoutubeOAuthPort(ABC):
    """Google's OAuth for the YouTube upload scope."""

    @abstractmethod
    def authorization_url(self, state: str) -> str: ...

    @abstractmethod
    def exchange_code(self, code: str) -> str:
        """Trade the one-time code for a long-lived refresh token."""

    @abstractmethod
    def revoke(self, refresh_token: str) -> None: ...


class YoutubeUploadPort(ABC):
    """Uploads a video to the channel the refresh token belongs to."""

    @abstractmethod
    def upload(
        self,
        refresh_token: str,
        video: bytes,
        mime_type: str,
        meta: YoutubeUpload,
        thumbnail: bytes | None = None,
    ) -> UploadedVideo: ...


class YoutubeStorePort(ABC):
    """Server-side store for the linked account and the record of each publish."""

    @abstractmethod
    def get_account(self, uid: str) -> YoutubeAccount | None: ...

    @abstractmethod
    def save_account(self, account: YoutubeAccount) -> None: ...

    @abstractmethod
    def delete_account(self, uid: str) -> None: ...

    @abstractmethod
    def project_owner(self, project_id: str) -> str | None: ...

    @abstractmethod
    def save_publication(
        self, uid: str, project_id: str, record: dict[str, object]
    ) -> None: ...

