"""AI model catalog — DATA, not logic. Ported from legacy/web-ts/src/lib/models.ts.

Model ids, tiers, credits, and capabilities live here so business code never
branches on a model id. Legacy/aliased ids are mapped to real provider ids in
each adapter's config (see docs/AI_MODEL_ADAPTERS.md). Expanded per phase.
"""

from __future__ import annotations

from dataclasses import dataclass

from ...domain.entities.studio_status import StudioModels

DEFAULT_IMAGE_SIZE = "1K"

# Defaults mirror legacy DEFAULT_* constants in models.ts.
DEFAULT_AGENT_MODEL = "gemini-3.5-flash-lite"
# Concept ideation is pinned to this model (flash-lite was overloaded with 503s).
IDEATION_MODEL = "gemini-4-hydrogen"
DEFAULT_TRANSCRIPTION_MODEL = "gemini-3.5-flash-lite"
DEFAULT_PLANNER_MODEL = "gemini-3.5-flash-lite"
DEFAULT_DRAFT_IMAGE_MODEL = "gemini-3.1-flash-lite-image"
DEFAULT_IMAGE_MODEL = "gemini-3.1-flash-lite-image"
DEFAULT_VIDEO_MODEL = "gemini-omni-1.2-flash"


def default_models() -> StudioModels:
    return StudioModels(
        agent=DEFAULT_AGENT_MODEL,
        transcription=DEFAULT_TRANSCRIPTION_MODEL,
        planner=DEFAULT_PLANNER_MODEL,
        draft_image=DEFAULT_DRAFT_IMAGE_MODEL,
        image=DEFAULT_IMAGE_MODEL,
        video=DEFAULT_VIDEO_MODEL,
    )


# --- Credit economics (ported from legacy/web-ts/src/lib/credits.ts) ----------
USD_PER_CREDIT = 0.015

# Image credits by model + size (legacy models.ts `creditsBySize`).
_IMAGE_CREDITS: dict[str, dict[str, int]] = {
    "gemini-3.1-flash-lite-image": {"1K": 3, "2K": 3, "4K": 3},
    "gemini-3-pro-image": {"1K": 5, "2K": 7, "4K": 10},
    "gemini-nano-banana-3": {"1K": 6, "2K": 9, "4K": 12},
}
_IMAGE_MODELS = set(_IMAGE_CREDITS.keys())
# Only these models accept a configurable resolution; the lite model is 1K only.
_RESOLUTION_MODELS = {"gemini-3-pro-image", "gemini-nano-banana-3"}
_SIZES = {"1K", "2K", "4K"}


@dataclass(frozen=True)
class ImageModelSelection:
    model_id: str
    image_size: str  # '1K' | '2K' | '4K'
    credits: int


def select_image_model(
    requested_model: str | None,
    requested_size: str | None,
    *,
    quality: str | None = None,
) -> ImageModelSelection:
    """Mirror legacy /characters/generate model + size selection and credit math."""
    if requested_model in _IMAGE_MODELS:
        model = requested_model  # type: ignore[assignment]
    elif quality == "pro":
        model = "gemini-nano-banana-3"
    else:
        model = DEFAULT_IMAGE_MODEL
    assert model is not None

    supports_resolution = model in _RESOLUTION_MODELS
    if supports_resolution and requested_size in _SIZES:
        size = requested_size  # type: ignore[assignment]
    else:
        size = DEFAULT_IMAGE_SIZE
    assert size is not None

    credits = _IMAGE_CREDITS[model].get(size, _IMAGE_CREDITS[model]["1K"])
    return ImageModelSelection(model_id=model, image_size=size, credits=credits)


def usd_for_credits(credits: int) -> float:
    return round(credits * USD_PER_CREDIT, 2)


# Low-res draft starting-frame credits per image model (legacy draftCredits).
_DRAFT_FRAME_CREDITS: dict[str, int] = {
    "gemini-3.1-flash-lite-image": 2,
    "gemini-3-pro-image": 3,
    "gemini-nano-banana-3": 4,
}


def select_frame_model(requested_model: str | None, tier: str) -> str:
    """Pick the image model for a starting frame (draft vs final defaults)."""
    if requested_model in _IMAGE_MODELS:
        return requested_model  # type: ignore[return-value]
    return DEFAULT_DRAFT_IMAGE_MODEL if tier == "draft" else DEFAULT_IMAGE_MODEL


def select_frame_size(model: str, tier: str, requested_size: str | None) -> str:
    """Draft frames are always 1K; final frames honor the requested size only on
    resolution-capable models."""
    if tier == "draft":
        return "1K"
    if model in _RESOLUTION_MODELS and requested_size in _SIZES:
        return requested_size  # type: ignore[return-value]
    return DEFAULT_IMAGE_SIZE


def draft_frame_credits(model: str) -> int:
    return _DRAFT_FRAME_CREDITS.get(model, _DRAFT_FRAME_CREDITS[DEFAULT_DRAFT_IMAGE_MODEL])


def image_credits(model: str, size: str) -> int:
    profile = _IMAGE_CREDITS.get(model, _IMAGE_CREDITS[DEFAULT_IMAGE_MODEL])
    return profile.get(size, profile["1K"])


def frame_credits(model: str, tier: str, size: str) -> int:
    return draft_frame_credits(model) if tier == "draft" else image_credits(model, size)


# Agent (director/LLM) models — credits per batch vs per single scene
# (legacy models.ts `creditsPerBatch` / `creditsPerScene`).
_AGENT_MODELS: dict[str, dict[str, int]] = {
    "gemini-3.5-flash-lite": {"batch": 1, "scene": 1},
    "gemini-4-hydrogen": {"batch": 2, "scene": 1},
    "gemini-4-neon": {"batch": 4, "scene": 2},
}


def is_valid_agent_model(model: str | None) -> bool:
    return model in _AGENT_MODELS


def select_agent_model(requested: str | None) -> str:
    return requested if requested in _AGENT_MODELS else DEFAULT_AGENT_MODEL


def agent_credits(model: str, scope: str = "batch") -> int:
    profile = _AGENT_MODELS.get(model, _AGENT_MODELS[DEFAULT_AGENT_MODEL])
    return profile["scene"] if scope == "single" else profile["batch"]


# --- Song (Lyria) + Voiceover (TTS) selection (ported from server.ts) ---------
# Live-verified (Phase C, 2026-12-11 — see docs/reference/api-verification.md):
#   * Lyria + TTS live on the **Interactions API**, **v1beta** only. Current music
#     model is `lyria-3.5` (`lyria-3-{pro,clip}-preview` are legacy); the TTS ids
#     below (`gemini-3.8-flash{,-lite}-tts`) are real Interactions models.
#   * Single voice → `generation_config.speech_config=[{voice}]`; multi-speaker →
#     `{speakers:[{speaker,voice}×2-10]}` with per-turn speaker annotations; mood/
#     expression via a `speech_metadata` annotation `style`. Audio → `output_audio`.
VALID_TTS_VOICES = ("Kore", "Puck", "Zephyr", "Charon", "Fenrir")
_DEFAULT_VOICE = "Kore"

# Current Lyria music model (Interactions API, v1beta). Up to ~3 min, structure
# tags ([Verse 1]/[Chorus]), custom lyrics. Legacy ids coerce to this family.
LYRIA_MODEL = "lyria-3.5"


@dataclass(frozen=True)
class AudioModelSelection:
    model_id: str
    credits: int


def select_lyria_model(full_track: bool) -> AudioModelSelection:
    # One current model; the clip/full distinction drives credits (and the prompt).
    return AudioModelSelection(LYRIA_MODEL, 12 if full_track else 6)


def select_tts_model(multi_speaker: bool) -> AudioModelSelection:
    return (
        AudioModelSelection("gemini-3.8-flash-tts", 4)
        if multi_speaker
        else AudioModelSelection("gemini-3.8-flash-lite-tts", 2)
    )


def normalize_voice(name: str | None) -> str:
    return name if name in VALID_TTS_VOICES else _DEFAULT_VOICE


# --- Video (Gemini Omni) selection + credits (ported from server.ts) ----------
# creditsPerSec per resolution (legacy models.ts video profiles).
_VIDEO_CREDITS_PER_SEC = {"360p": 2, "720p": 4, "1080p": 7, "4k": 12}
_VIDEO_RESOLUTIONS = set(_VIDEO_CREDITS_PER_SEC.keys())
DEFAULT_VIDEO_RESOLUTION = "720p"
# The only video model: Gemini Omni 1.2 Flash (stable per the Gemini docs). The
# preview id is shut down and intentionally not accepted anywhere.
_VIDEO_MODELS = {DEFAULT_VIDEO_MODEL}


def select_video_model(requested_model: str | None) -> str:
    return requested_model if requested_model in _VIDEO_MODELS else DEFAULT_VIDEO_MODEL


# Clips are generated at 360p (draft) or 720p (final) only. Native 1080p/4k cost
# 75%/200% more per second, and FFmpeg upscales the 720p clip to 1080p on export
# for free — so a request for 1080p/4k is generated (and billed) at 720p.
_GENERATION_RESOLUTIONS = {"360p", "720p"}


def select_video_resolution(requested: str | None) -> str:
    return requested if requested in _GENERATION_RESOLUTIONS else DEFAULT_VIDEO_RESOLUTION


def clamp_video_duration(duration_sec: float, *, is_extension: bool) -> int:
    """Omni Flash: extension turns are 3..10s, fresh shots 3..15s."""
    rounded = round(duration_sec) if duration_sec else 8
    ceiling = 10 if is_extension else 15
    return max(3, min(ceiling, rounded))


def video_credits_per_sec(resolution: str) -> int:
    return _VIDEO_CREDITS_PER_SEC.get(resolution, _VIDEO_CREDITS_PER_SEC[DEFAULT_VIDEO_RESOLUTION])


def video_credits(resolution: str, duration_sec: int) -> int:
    return duration_sec * video_credits_per_sec(resolution)


def is_valid_image_model(model: str | None) -> bool:
    return model in _IMAGE_MODELS


def is_valid_image_resolution(size: str | None) -> bool:
    return size in _SIZES


def is_valid_video_model(model: str | None) -> bool:
    return model in _VIDEO_MODELS


def is_valid_video_resolution(resolution: str | None) -> bool:
    return resolution in _VIDEO_RESOLUTIONS


# =============================================================================
# Descriptive model catalog (ids / tiers / capabilities) — ported from
# legacy/web-ts/src/lib/models.ts (recovered from git history; legacy deleted
# 2026-12-11). This is DATA the UI surfaces when a creator picks a model tier;
# business code still branches only on the credit helpers above, never on these
# strings. Credit fields are DERIVED from the dicts above so the catalog and the
# selection math can never drift (a test asserts the equality).
#
# ids are the live-verified Phase-C ids (see docs/reference/api-verification.md):
# the video model is `gemini-omni-1.2-flash` (stable per the Gemini docs); image/agent
# ids are unchanged. Credits mirror the legacy catalog.
# =============================================================================


@dataclass(frozen=True)
class AgentModelOption:
    """A director/LLM model tier the creator can pick (ported AgentModelOption)."""

    id: str
    name: str
    alias: str
    tier_label: str
    summary: str
    best_for: str
    credits_per_batch: int
    credits_per_scene: int
    speed_label: str  # 'Fastest' | 'Balanced' | 'Deep Direction'
    capabilities: tuple[str, ...]
    requires_paid_key: bool
    recommended: bool = False

    def to_contract(self) -> dict[str, object]:
        return {
            "id": self.id,
            "name": self.name,
            "alias": self.alias,
            "tierLabel": self.tier_label,
            "summary": self.summary,
            "bestFor": self.best_for,
            "creditsPerBatch": self.credits_per_batch,
            "creditsPerScene": self.credits_per_scene,
            "speedLabel": self.speed_label,
            "capabilities": list(self.capabilities),
            "recommended": self.recommended,
            "requiresPaidKey": self.requires_paid_key,
        }


@dataclass(frozen=True)
class ImageModelOption:
    """An image model tier for character sheets + starting frames (ported)."""

    id: str
    name: str
    alias: str
    tier_label: str
    summary: str
    best_for: str
    resolutions: tuple[str, ...]
    default_resolution: str
    aspect_ratios: str
    supports_extended_ratios: bool
    supports_transparent_cutouts: bool
    supports_web_search: bool
    supports_image_search: bool
    credits_by_size: dict[str, int]
    draft_credits: int
    capabilities: tuple[str, ...]
    speed_label: str  # 'Fastest' | 'Balanced' | 'High Detail'
    requires_paid_key: bool

    def to_contract(self) -> dict[str, object]:
        return {
            "id": self.id,
            "name": self.name,
            "alias": self.alias,
            "tierLabel": self.tier_label,
            "summary": self.summary,
            "bestFor": self.best_for,
            "resolutions": list(self.resolutions),
            "defaultResolution": self.default_resolution,
            "aspectRatios": self.aspect_ratios,
            "supportsExtendedRatios": self.supports_extended_ratios,
            "supportsTransparentCutouts": self.supports_transparent_cutouts,
            "supportsWebSearch": self.supports_web_search,
            "supportsImageSearch": self.supports_image_search,
            "creditsBySize": dict(self.credits_by_size),
            "draftCredits": self.draft_credits,
            "capabilities": list(self.capabilities),
            "speedLabel": self.speed_label,
            "requiresPaidKey": self.requires_paid_key,
        }


@dataclass(frozen=True)
class VideoModelProfile:
    """One (model, resolution) video profile the creator can pick (ported)."""

    profile_id: str
    model_id: str
    resolution: str
    name: str
    tier_label: str
    summary: str
    best_for: str
    credits_per_sec: int
    duration_range: str
    aspect_ratios: tuple[str, ...]
    max_reference_images: int
    supports_lip_sync: bool
    supports_video_editing: bool
    supports_video_extension: bool
    capabilities: tuple[str, ...]
    speed_label: str  # 'Fastest' | 'Balanced' | 'High Detail' | 'Ultra HD'
    requires_paid_key: bool
    recommended: bool = False

    def to_contract(self) -> dict[str, object]:
        return {
            "profileId": self.profile_id,
            "modelId": self.model_id,
            "resolution": self.resolution,
            "name": self.name,
            "tierLabel": self.tier_label,
            "summary": self.summary,
            "bestFor": self.best_for,
            "creditsPerSec": self.credits_per_sec,
            "durationRange": self.duration_range,
            "aspectRatios": list(self.aspect_ratios),
            "maxReferenceImages": self.max_reference_images,
            "supportsLipSync": self.supports_lip_sync,
            "supportsVideoEditing": self.supports_video_editing,
            "supportsVideoExtension": self.supports_video_extension,
            "capabilities": list(self.capabilities),
            "speedLabel": self.speed_label,
            "recommended": self.recommended,
            "requiresPaidKey": self.requires_paid_key,
        }


_VIDEO_ASPECT_RATIOS = ("16:9", "9:16")

AGENT_MODELS: tuple[AgentModelOption, ...] = (
    AgentModelOption(
        id="gemini-3.5-flash-lite",
        name="Gemini 3.5 Flash Lite",
        alias="Low-Cost Project Agent",
        tier_label="Lowest Cost · Default",
        summary=(
            "Ultra-efficient director agent optimized for repetitive scene ideation, "
            "character involvement updates, and Project Memory File syncing at minimal "
            "token cost."
        ),
        best_for="Iterative scene prompt engineering, single-scene tweaks, and lowest cost",
        credits_per_batch=_AGENT_MODELS["gemini-3.5-flash-lite"]["batch"],
        credits_per_scene=_AGENT_MODELS["gemini-3.5-flash-lite"]["scene"],
        speed_label="Fastest",
        capabilities=(
            "Reads & updates the compact Project Memory File to avoid re-sending full history",
            "Maps optional user ideation into character involvement, singer roles & visual prompts",
            "Ultra-low latency for rapid single-scene or full-timeline reprompting",
            "Tracks continuous shot handoffs when Extend Previous Scene is enabled",
        ),
        recommended=True,
        requires_paid_key=False,
    ),
    AgentModelOption(
        id="gemini-4-hydrogen",
        name="Gemini 4 Hydrogen",
        alias="Balanced Creative Director",
        tier_label="Balanced Flash",
        summary=(
            "Creative Gemini 4 Flash director agent with richer cinematic staging, camera "
            "choreography, and multi-character continuity awareness."
        ),
        best_for="Richer visual prompts, expressive character blocking, and medium-length songs",
        credits_per_batch=_AGENT_MODELS["gemini-4-hydrogen"]["batch"],
        credits_per_scene=_AGENT_MODELS["gemini-4-hydrogen"]["scene"],
        speed_label="Balanced",
        capabilities=(
            "Higher creative fidelity for visual staging and camera motion direction",
            "Maintains strict character & world bible continuity via Project Memory File",
            "Balances strong scene storytelling with fast turnaround",
            "Smart continuity handoffs across extended continuous scenes",
        ),
        requires_paid_key=False,
    ),
    AgentModelOption(
        id="gemini-4-neon",
        name="Gemini 4 Neon",
        alias="Pro Storyboard Director",
        tier_label="Flagship Pro",
        summary=(
            "High-reasoning Gemini 4 Pro director for complex multi-character story arcs, "
            "intricate continuity chains, and flagship productions."
        ),
        best_for="Complex multi-character choreography and flagship episode planning",
        credits_per_batch=_AGENT_MODELS["gemini-4-neon"]["batch"],
        credits_per_scene=_AGENT_MODELS["gemini-4-neon"]["scene"],
        speed_label="Deep Direction",
        capabilities=(
            "Deep narrative arc & continuity reasoning across the entire timeline",
            "Detailed lighting, lens, and action choreography prompts for starting frames",
            "Comprehensive Project Memory File synthesis and continuity auditing",
            "Requires billing-enabled Gemini API key",
        ),
        requires_paid_key=True,
    ),
)

IMAGE_MODELS: tuple[ImageModelOption, ...] = (
    ImageModelOption(
        id="gemini-3.1-flash-lite-image",
        name="Nano Banana 2 Lite",
        alias="Gemini 3.1 Flash Lite Image",
        tier_label="Fast · Default Drafts",
        summary=(
            "Low-latency image generator built for rapid low-res starting frame drafts, "
            "reprompting iterations, and budget-conscious production."
        ),
        best_for="Low-res draft starting frames, quick reprompting, and lowest credit spend",
        resolutions=("1K",),
        default_resolution="1K",
        aspect_ratios="10 standard ratios (1:1, 16:9, 9:16, 4:3, 3:4, 3:2, 2:3, 4:5, 5:4, 21:9)",
        supports_extended_ratios=False,
        supports_transparent_cutouts=False,
        supports_web_search=False,
        supports_image_search=False,
        credits_by_size=_IMAGE_CREDITS["gemini-3.1-flash-lite-image"],
        draft_credits=_DRAFT_FRAME_CREDITS["gemini-3.1-flash-lite-image"],
        capabilities=(
            "Fast low-res draft & 1K starting frame generation",
            "Supports direct image-to-image reprompting edits on draft frames",
            "Locks uploaded Character Vault references into scene compositions",
            "Fastest turnaround at the lowest studio credit cost",
        ),
        speed_label="Fastest",
        requires_paid_key=True,
    ),
    ImageModelOption(
        id="gemini-3-pro-image",
        name="Nano Banana Pro",
        alias="Gemini 3 Pro Image",
        tier_label="Studio Pro",
        summary=(
            "High-detail production image model with configurable 1K/2K/4K output and "
            "stronger facial, lighting, and wardrobe consistency for final starting frames."
        ),
        best_for="Final high-res starting frames, recurring cast consistency, and crisp textures",
        resolutions=("1K", "2K", "4K"),
        default_resolution="1K",
        aspect_ratios="10 standard ratios (1:1, 16:9, 9:16, 4:3, 3:4, 3:2, 2:3, 4:5, 5:4, 21:9)",
        supports_extended_ratios=False,
        supports_transparent_cutouts=False,
        supports_web_search=True,
        supports_image_search=False,
        credits_by_size=_IMAGE_CREDITS["gemini-3-pro-image"],
        draft_credits=_DRAFT_FRAME_CREDITS["gemini-3-pro-image"],
        capabilities=(
            "Configurable 1K, 2K, and 4K studio resolution output",
            "Enhanced facial, outfit, and material detail fidelity",
            "Multi-character reference locking & image-to-image refinement",
            "Supports Google Web Search visual grounding",
        ),
        speed_label="Balanced",
        requires_paid_key=True,
    ),
    ImageModelOption(
        id="gemini-nano-banana-3",
        name="Nano Banana 3",
        alias="Gemini Nano Banana 3",
        tier_label="Flagship",
        summary=(
            "Flagship image generation and editing model with up to 4K resolution, "
            "transparent cutouts, and maximum starting-frame character consistency."
        ),
        best_for="Hero final starting frames, flagship scenes, and maximum visual consistency",
        resolutions=("1K", "2K", "4K"),
        default_resolution="1K",
        aspect_ratios="All standard ratios + extended panoramic strips (1:4, 4:1, 1:8, 8:1)",
        supports_extended_ratios=True,
        supports_transparent_cutouts=True,
        supports_web_search=True,
        supports_image_search=True,
        credits_by_size=_IMAGE_CREDITS["gemini-nano-banana-3"],
        draft_credits=_DRAFT_FRAME_CREDITS["gemini-nano-banana-3"],
        capabilities=(
            "Flagship 1K, 2K, and 4K visual fidelity & character consistency",
            "Transparent PNGs, cutouts, and layered character assets",
            "Extended panoramic & strip aspect ratios (1:4, 4:1, 1:8, 8:1)",
            "Google Web Search + Image Search grounding & adaptive reasoning",
        ),
        speed_label="High Detail",
        requires_paid_key=True,
    ),
)


def _video_profile(
    resolution: str,
    *,
    name: str,
    tier_label: str,
    summary: str,
    best_for: str,
    capabilities: tuple[str, ...],
    speed_label: str,
    recommended: bool = False,
) -> VideoModelProfile:
    return VideoModelProfile(
        profile_id=f"omni-{resolution}",
        model_id=DEFAULT_VIDEO_MODEL,
        resolution=resolution,
        name=name,
        tier_label=tier_label,
        summary=summary,
        best_for=best_for,
        credits_per_sec=_VIDEO_CREDITS_PER_SEC[resolution],
        duration_range="3s–15s clips (3s–10s extensions)",
        aspect_ratios=_VIDEO_ASPECT_RATIOS,
        max_reference_images=6,
        supports_lip_sync=True,
        supports_video_editing=True,
        supports_video_extension=True,
        capabilities=capabilities,
        speed_label=speed_label,
        recommended=recommended,
        requires_paid_key=True,
    )


VIDEO_MODEL_PROFILES: tuple[VideoModelProfile, ...] = (
    _video_profile(
        "360p",
        name="Gemini Omni Flash · Draft 360p",
        tier_label="Fast Preview",
        summary=(
            "Lowest-cost AI motion preview on Gemini Omni Flash for validating "
            "choreography, staging, and continuous scene extension before HD renders."
        ),
        best_for="Low-cost motion previews and quick continuity tests",
        capabilities=(
            "Native 360p fast motion preview (50% fewer credits than 720p)",
            "Animates directly from your approved starting frame + character refs",
            "Supports seamless Extend Previous Scene continuation up to 30s",
            "Supports 3s–15s scene clips in 16:9 or 9:16",
        ),
        speed_label="Fastest",
    ),
    _video_profile(
        "720p",
        name="Gemini Omni Flash · Balanced 720p",
        tier_label="Recommended",
        summary=(
            "Sweet-spot HD production profile pairing crisp 720p AI animation from your "
            "approved starting frames with free local FFmpeg 1080p upscaling."
        ),
        best_for="Full YouTube 16:9 & 9:16 production with 43% credit savings",
        capabilities=(
            "Smooth 720p HD animation + free FFmpeg 1080p YouTube upscale",
            "Anchors to your scene starting frame + up to 5 character refs",
            "Seamless Extend Previous Scene continuous shot chaining",
            "Saves 43% vs native 1080p with lip-sync & action control",
        ),
        speed_label="Balanced",
        recommended=True,
    ),
    _video_profile(
        "1080p",
        name="Gemini Omni Flash · Studio 1080p",
        tier_label="Native Full HD",
        summary=(
            "Native 1080p Full HD rendering on Gemini Omni Flash for sharper felt/clay "
            "textures, fine facial details, and big-screen TV playback."
        ),
        best_for="High-detail TV & YouTube Long masters without upscaling",
        capabilities=(
            "Native 1920x1080 (16:9) & 1080x1920 (9:16) Full HD synthesis",
            "Anchors to your final starting frame + character reference sheets",
            "Crisp facial lip-sync & micro-textures across 3s–15s clips",
            "Supports multi-turn editing & seamless scene extension up to 30s",
        ),
        speed_label="High Detail",
    ),
    _video_profile(
        "4k",
        name="Gemini Omni Flash · Cinema 4K",
        tier_label="Ultra HD 4K",
        summary=(
            "Flagship native 4K Ultra-HD video generation on Gemini Omni Flash for "
            "maximum storybook detail on 4K smart TVs and flagship releases."
        ),
        best_for="Hero flagship episodes, close-up showcases, and 4K YouTube masters",
        capabilities=(
            "Native 4K Ultra-HD animation synthesis for smart TV playback",
            "Anchors to your 4K starting frame + character sheets",
            "Full 3s–15s scene clip length in native 16:9 or 9:16",
            "Supports multi-turn editing & seamless scene extension up to 30s",
        ),
        speed_label="Ultra HD",
    ),
)


def get_agent_model_option(model: str | None) -> AgentModelOption:
    """Catalog entry for an agent model id; falls back to the default (first)."""
    for option in AGENT_MODELS:
        if option.id == model:
            return option
    return AGENT_MODELS[0]


def get_image_model_option(model: str | None) -> ImageModelOption:
    """Catalog entry for an image model id; falls back to the default (first)."""
    for option in IMAGE_MODELS:
        if option.id == model:
            return option
    return IMAGE_MODELS[0]


def get_video_model_profile(
    resolution: str | None, model: str | None = None
) -> VideoModelProfile:
    """Catalog profile for a (resolution[, model]) pair; falls back to the
    recommended 720p profile, mirroring legacy getVideoModelProfile."""
    valid_res = resolution if is_valid_video_resolution(resolution) else DEFAULT_VIDEO_RESOLUTION
    valid_model = model if is_valid_video_model(model) else DEFAULT_VIDEO_MODEL
    for profile in VIDEO_MODEL_PROFILES:
        if profile.model_id == valid_model and profile.resolution == valid_res:
            return profile
    return VIDEO_MODEL_PROFILES[1]  # recommended 720p
