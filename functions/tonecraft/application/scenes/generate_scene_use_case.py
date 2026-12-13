"""Generate a per-scene video clip (gemini-omni), from the approved starting
keyframe, with character references, lip-sync performance direction, and
seamless multi-turn extension of the previous scene.
Ported from legacy POST /api/projects/:id/generate-scene.

Extension continuity is resolved in two tiers, mirroring the legacy pipeline:
1. **Native chaining** (preferred) — ``previous_interaction_id`` extends the
   previous shot inside the model, pixel-for-pixel.
2. **Last-frame fallback** (Phase G) — when no interaction id is available (it is
   aspect-specific and can be absent, e.g. the previous clip was rendered in an
   earlier session) but the previous clip's URL is, a ``VideoFrameExtractorPort``
   pulls that clip's final frame (ffmpeg, on the Cloud Run render image) and
   seeds a fresh image-conditioned shot from it, so the scene still starts on the
   exact ending composition. The legacy Files-API upload path is superseded by
   this ffmpeg route (ADR-0002: ffmpeg already runs on Cloud Run).

Only when neither tier can supply continuity do we fall back to the legacy guard
and ask the creator to render the previous scene first."""

from __future__ import annotations

from dataclasses import dataclass

from ...domain.character_images import usable_reference
from ...domain.entities.authenticated_user import AuthenticatedUser
from ...domain.entities.ledger import LedgerEntry
from ...domain.entities.media import FetchedMedia
from ...domain.failures import ProviderFailure, ValidationFailure
from ...domain.locations import LocationRef, find_location
from ...domain.motion import ANIMATION_RULES, camera_or_default
from ...domain.ports import (
    LedgerPort,
    MediaFetchPort,
    VideoFrameExtractorPort,
    VideoGenerationPort,
    VideoGenerationRequest,
    VideoStoragePort,
)
from ...domain.prominence import VIDEO_PROMINENCE
from ...domain.result import Err, Ok, Result
from ...domain.tags import make_tag
from ...infrastructure.ai.models import (
    clamp_video_duration,
    select_video_model,
    select_video_resolution,
    usd_for_credits,
    video_credits,
)
from ..credits.budget_guard import BudgetGuard
from ..ratelimit.rate_limit_guard import RateLimitGuard

_DEFAULT_STYLE = "3D Stop-Motion Felt Storybook"


@dataclass(frozen=True)
class SceneCharacter:
    id: str
    name: str
    role: str
    style_dna: str = ""
    lip_sync_style: str = ""
    reference_image_url: str = ""
    tag: str = ""

    @property
    def handle(self) -> str:
        return self.tag or make_tag(self.name)


@dataclass(frozen=True)
class GenerateSceneRequest:
    scene_id: str
    scene_index: int
    visual_prompt: str
    lyrics: str = ""
    camera_motion: str = ""
    animation_prompt: str = ""
    ideation_notes: str = ""
    lip_sync_intensity: str = "action_response"
    character_ids: tuple[str, ...] = ()
    singing_character_id: str | None = None
    extend_previous_scene: bool = False
    duration_sec: float = 8
    draft_frame_url: str | None = None
    final_frame_url: str | None = None
    aspect_ratio: str = "16:9"  # '16:9' | '9:16'
    resolution: str | None = None
    video_model: str | None = None
    visual_style: str = _DEFAULT_STYLE
    project_title: str = "Nursery Rhyme Project"
    world_bible: str | None = None
    characters: tuple[SceneCharacter, ...] = ()
    # Previous-scene interaction ids for seamless extension (aspect-specific).
    prev_interaction_id_16x9: str | None = None
    prev_interaction_id_9x16: str | None = None
    # Previous-scene clip URLs (aspect-specific) — the last-frame fallback source
    # when the native interaction id is unavailable.
    prev_clip_url_16x9: str | None = None
    prev_clip_url_9x16: str | None = None
    project_id: str | None = None
    locations: tuple[LocationRef, ...] = ()
    location_tag: str | None = None


@dataclass(frozen=True)
class SceneVideoResult:
    clip_url: str
    interaction_id: str | None
    extended_from_previous: bool
    credits_used: int
    duration_sec: int
    model_used: str
    resolution_used: str

    def to_contract(self) -> dict[str, object]:
        return {
            "clipUrl": self.clip_url,
            "interactionId": self.interaction_id,
            "extendedFromPrevious": self.extended_from_previous,
            "creditsUsed": self.credits_used,
            "durationSec": self.duration_sec,
            "modelUsed": self.model_used,
            "resolutionUsed": self.resolution_used,
        }


def scene_characters(request: GenerateSceneRequest) -> list[SceneCharacter]:
    return [c for c in request.characters if c.id in request.character_ids]


def _singer(request: GenerateSceneRequest) -> SceneCharacter | None:
    if not request.singing_character_id:
        return None
    for c in scene_characters(request):
        if c.id == request.singing_character_id:
            return c
    return None


def performance_instruction(
    request: GenerateSceneRequest, singer: SceneCharacter | None, duration: int
) -> str:
    chars = scene_characters(request)
    names = ", ".join(c.name for c in chars) or "The characters"
    notes = " ".join(
        f"{c.name}: {c.lip_sync_style}" for c in chars if c.lip_sync_style
    )
    lip = request.lip_sync_intensity
    if lip == "speaking":
        return _speaking_instruction(request, names, notes, duration)
    if lip == "reaction_only":
        return (
            f"Instrumental musical segment (no singing on camera). {names} move "
            "playfully, smile, and sway gently to the beat without mouthing words."
        )
    if lip == "action_response" or singer is None:
        return (
            "OFF-SCREEN SINGER — DO NOT lip-sync or move character mouths as if "
            "singing. The song is sung by an off-screen vocalist/narrator. Instead, "
            f"{names} physically act out, gesture, play, and respond expressively to "
            f'the rhyme lyrics over {duration} seconds: "{request.lyrics}". {notes}'
        ).strip()
    if lip == "gentle_hum":
        return (
            f"{singer.name} gently sings/hums along with warm smiles and rhythmic "
            f'sway to the lyrics over {duration} seconds: "{request.lyrics}", while '
            f"other characters perform actions and respond playfully to the rhyme. "
            f"{singer.lip_sync_style}"
        ).strip()
    return (
        f"{singer.name} clearly sings and lip-syncs naturally on-camera to the exact "
        f'nursery rhyme lyrics over {duration} seconds: "{request.lyrics}", while '
        "other characters perform supportive actions and respond expressively to the "
        f"rhyme. {singer.lip_sync_style}"
    ).strip()


def _speaking_instruction(
    request: GenerateSceneRequest, names: str, notes: str, duration: int
) -> str:
    """Story scenes: `lyrics` holds `Speaker: line` dialogue. Character lines are
    spoken on camera with lip sync and generated speech audio; Narrator lines
    are off-screen voice-over (no mouth movement)."""
    on_cam = [
        ln.strip()
        for ln in request.lyrics.splitlines()
        if ln.strip() and not ln.strip().lower().startswith("narrator:")
    ]
    voiceover = [
        ln.strip()
        for ln in request.lyrics.splitlines()
        if ln.strip().lower().startswith("narrator:")
    ]
    parts = [
        f"Dialogue scene over {duration} seconds with {names}. Generate the spoken "
        "audio with the video: each character's voice must match their mouth "
        "movements (natural lip sync), in the order and timing given."
    ]
    if on_cam:
        parts.append("Spoken on camera, in order:\n" + "\n".join(on_cam))
    if voiceover:
        parts.append(
            "Off-screen narrator voice-over (do NOT move any character's mouth for "
            "these lines):\n" + "\n".join(voiceover)
        )
    if notes:
        parts.append(notes)
    return "\n".join(parts)


def _framing(aspect_ratio: str) -> str:
    if aspect_ratio == "9:16":
        return (
            "Vertical 9:16 YouTube Shorts framing: keep the featured character(s) and "
            "main action centered in the middle third with headroom for mobile UI."
        )
    return "Widescreen 16:9 YouTube cinema framing with balanced storybook staging."


def build_scene_prompt(
    request: GenerateSceneRequest,
    *,
    mode: str,  # 'extension' | 'fresh'
    ref_notes: list[str],
    perf: str,
    duration: int,
) -> str:
    style = request.visual_style or _DEFAULT_STYLE
    if mode == "extension":
        head = (
            f"SEAMLESS CONTINUOUS VIDEO EXTENSION ({duration} seconds) continuing "
            "directly from the exact last frame, lighting, character positions, and "
            f"momentum of the previous scene without any jump cut. Art Style: {style}."
        )
    else:
        head = (
            f"Children's nursery rhyme animation clip ({duration} seconds). "
            f"Art Style: {style}."
        )
    lines = [head]
    if request.world_bible:
        lines.append(f"World Bible Continuity: {request.world_bible[:350]}")
    if ref_notes:
        lines.append("Strict Visual References:\n" + "\n".join(ref_notes))
    loc = find_location(request.locations, request.location_tag or "", request.visual_prompt)
    if loc is not None:
        lines.append(
            f"Location ({loc.handle}, {loc.name}): {loc.description[:300]} Keep this "
            "place's layout, palette and props consistent."
        )
    lines.append(VIDEO_PROMINENCE)
    lines.append(f"Scene Action: {request.visual_prompt}")
    if request.ideation_notes.strip():
        lines.append(f"Creator Direction Notes: {request.ideation_notes.strip()}")
    if request.animation_prompt.strip():
        lines.append(
            "Animation (what moves, beat by beat):\n"
            + request.animation_prompt.strip()
            + "\n"
            + ANIMATION_RULES
        )
    lines.append(f"Character Performance & Vocals: {perf}")
    lines.append(
        f"Camera Direction: {camera_or_default(request.camera_motion)}. "
        f"{_framing(request.aspect_ratio)}"
    )
    lines.append(
        "Consistent lighting, smooth 24fps animation, child-friendly joyful "
        "expression, no on-screen text or watermarks."
    )
    return "\n\n".join(lines)


class GenerateSceneUseCase:
    def __init__(
        self,
        video: VideoGenerationPort,
        storage: VideoStoragePort,
        media_fetch: MediaFetchPort,
        ledger: LedgerPort,
        budget: BudgetGuard | None = None,
        rate_limiter: RateLimitGuard | None = None,
        *,
        frame_extractor: VideoFrameExtractorPort | None = None,
    ) -> None:
        self._video = video
        self._storage = storage
        self._media = media_fetch
        self._ledger = ledger
        self._budget = budget
        self._rate_limiter = rate_limiter
        self._frame_extractor = frame_extractor

    def execute(
        self, request: GenerateSceneRequest, user: AuthenticatedUser
    ) -> Result[SceneVideoResult]:
        if not request.scene_id.strip():
            return Err(
                ValidationFailure("Scene payload is required to generate a clip.")
            )

        model = select_video_model(request.video_model)
        resolution = select_video_resolution(request.resolution)
        is_extension = request.extend_previous_scene and request.scene_index > 1
        duration = clamp_video_duration(
            request.duration_sec, is_extension=is_extension
        )

        prev_id = (
            request.prev_interaction_id_9x16
            if request.aspect_ratio == "9:16"
            else request.prev_interaction_id_16x9
        )
        # Tier 2 continuity: no native interaction id, so try the last-frame
        # fallback (extract the previous clip's final frame and seed from it).
        continuation_frame: FetchedMedia | None = None
        if is_extension and not prev_id:
            continuation_frame = self._extension_fallback_frame(request)
            if continuation_frame is None:
                return Err(
                    ValidationFailure(
                        f"Scene {request.scene_index} extends the previous scene — "
                        f"generate Scene {request.scene_index - 1}'s clip first, or turn "
                        "off Extend Previous Scene."
                    )
                )

        credits = video_credits(resolution, duration)
        if self._budget is not None:
            denied = self._budget.check(
                owner_id=user.uid,
                project_id=request.project_id,
                planned_credits=credits,
            )
            if denied is not None:
                return Err(denied)

        if self._rate_limiter is not None:
            denied = self._rate_limiter.check_and_reserve(
                owner_id=user.uid, model=model
            )
            if denied is not None:
                return Err(denied)

        singer = _singer(request)
        perf = performance_instruction(request, singer, duration)

        if is_extension:
            if continuation_frame is not None:
                refs, notes = self._fallback_references(request, continuation_frame)
            else:
                refs, notes = self._references(request, max_parts=4, max_per_char=1)
            prompt = build_scene_prompt(
                request, mode="extension", ref_notes=notes, perf=perf, duration=duration
            )
        else:
            refs, notes = self._fresh_references(request)
            prompt = build_scene_prompt(
                request, mode="fresh", ref_notes=notes, perf=perf, duration=duration
            )

        try:
            video = self._video.generate(
                VideoGenerationRequest(
                    prompt=prompt,
                    model=model,
                    aspect_ratio=request.aspect_ratio,
                    duration_sec=duration,
                    resolution=resolution,
                    reference_media=tuple(refs),
                    previous_interaction_id=prev_id if is_extension else None,
                )
            )
        except Exception:  # noqa: BLE001 - map provider error to domain failure
            return Err(ProviderFailure("Video model did not return a scene clip."))

        ratio_slug = "9x16" if request.aspect_ratio == "9:16" else "16x9"
        url = self._storage.save_video(
            video.data, video.mime_type, prefix=f"scene_{ratio_slug}"
        )

        ext_label = " (Extended from prev)" if is_extension else ""
        self._ledger.append(
            LedgerEntry(
                owner_id=user.uid,
                project_id=request.project_id or "project",
                project_title=request.project_title,
                action=(
                    f"Scene {request.scene_index}{ext_label} "
                    f"({request.aspect_ratio} · {duration}s · {resolution})"
                ),
                model=f"{model} ({resolution})",
                credits=credits,
                estimated_usd=usd_for_credits(credits),
            )
        )

        return Ok(
            SceneVideoResult(
                clip_url=url,
                interaction_id=video.interaction_id,
                extended_from_previous=is_extension,
                credits_used=credits,
                duration_sec=duration,
                model_used=model,
                resolution_used=resolution,
            )
        )

    def _extension_fallback_frame(
        self, request: GenerateSceneRequest
    ) -> FetchedMedia | None:
        """Pull the previous clip's final frame (ffmpeg) to seed a fresh shot
        when native chaining is unavailable. Returns ``None`` when no extractor
        is configured, no previous clip URL is known, or the fetch/extract fails
        — the caller then surfaces the legacy "render the previous scene" guard."""
        if self._frame_extractor is None:
            return None
        prev_clip_url = (
            request.prev_clip_url_9x16
            if request.aspect_ratio == "9:16"
            else request.prev_clip_url_16x9
        )
        if not prev_clip_url:
            return None
        clip = self._fetch(prev_clip_url)
        if clip is None:
            return None
        try:
            frame = self._frame_extractor.extract_last_frame(clip)
        except Exception:  # noqa: BLE001 - fallback is best-effort; degrade to the guard
            return None
        return FetchedMedia(data=frame.data, mime_type=frame.mime_type)

    def _fallback_references(
        self, request: GenerateSceneRequest, continuation_frame: FetchedMedia
    ) -> tuple[list[FetchedMedia], list[str]]:
        """References for the last-frame fallback: the extracted final frame of
        the previous scene leads (as the exact continuation anchor), then the
        character sheets fill the remaining slots."""
        notes = [
            f"Reference image 1 is the EXACT FINAL FRAME of Scene "
            f"{request.scene_index - 1}. Begin frame 1 matching this precise "
            "composition, character positions, outfits, lighting, and background, "
            "then continue the motion forward seamlessly with no jump cut."
        ]
        more, more_notes = self._references(
            request, max_parts=4, max_per_char=1, start_count=1
        )
        return [continuation_frame] + more, notes + more_notes

    def _fresh_references(
        self, request: GenerateSceneRequest
    ) -> tuple[list[FetchedMedia], list[str]]:
        refs: list[FetchedMedia] = []
        notes: list[str] = []
        start = request.final_frame_url or request.draft_frame_url or ""
        if start:
            media = self._fetch(start)
            if media is not None:
                refs.append(media)
                notes.append(
                    f"Reference image {len(refs)} is the APPROVED STARTING KEYFRAME "
                    f"of Scene {request.scene_index}. Begin frame 1 matching this exact "
                    "composition, character positions, outfits, background, and "
                    "lighting, then animate smoothly forward."
                )
        more, more_notes = self._references(
            request, max_parts=6, max_per_char=2, start_count=len(refs)
        )
        return refs + more, notes + more_notes

    def _references(
        self,
        request: GenerateSceneRequest,
        *,
        max_parts: int,
        max_per_char: int,
        start_count: int = 0,
    ) -> tuple[list[FetchedMedia], list[str]]:
        refs: list[FetchedMedia] = []
        notes: list[str] = []
        count = start_count
        for ch in scene_characters(request):
            if not ch.reference_image_url or count >= max_parts:
                continue
            media = self._fetch(ch.reference_image_url)
            if media is not None:
                media = usable_reference(media)
            if media is None:
                continue
            refs.append(media)
            count += 1
            notes.append(
                f"Reference image {count} is {ch.name} ({ch.role}): "
                f"{ch.style_dna[:160]}"
            )
            if max_per_char <= 1:
                continue
        return refs, notes

    def _fetch(self, url: str) -> FetchedMedia | None:
        try:
            return self._media.fetch(url)
        except Exception:  # noqa: BLE001 - references are best-effort
            return None
