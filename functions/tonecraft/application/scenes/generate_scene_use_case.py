"""Generate a per-scene video clip (gemini-omni) with lip-sync performance
direction. Ported from legacy POST /api/projects/:id/generate-scene.

**Hard reference policy (at most two images + text, never character sheets):**
* Character sheets are used ONLY to generate the starting frames. They are never
  sent to the video model.
* A clip requires the scene's approved **final starting frame**. Without it the
  request is refused (``ValidationFailure``) before any budget/rate/billing step —
  the creator must build and approve the frame first.
* Image 2 (extending scenes): the previous clip's **last frame** (ffmpeg on the
  Cloud Run render image, via ``VideoFrameExtractorPort``), when obtainable.
* Native chaining: when the previous shot's ``previous_interaction_id`` is known
  it is sent too, so the model extends that shot natively. An extending scene
  needs at least one of the two continuity sources, else it is refused with
  "generate the previous scene first".
* Text: animation prompt + director notes (+ camera, performance); the scene
  action is used when there is no animation prompt.
"""

from __future__ import annotations

import logging
import re
from dataclasses import dataclass

from ...domain.entities.authenticated_user import AuthenticatedUser
from ...domain.entities.ledger import LedgerEntry
from ...domain.entities.media import FetchedMedia
from ...domain.entities.scene_media import ClaimOutcome, safe_slug
from ...domain.failures import (
    ConflictFailure,
    PermissionFailure,
    ProviderFailure,
    ValidationFailure,
)
from ...domain.locations import LocationRef
from ...domain.motion import ANIMATION_RULES, camera_or_default
from ...domain.narration import NarrationMode, parse_narration_mode
from ...domain.ports import (
    LedgerPort,
    MediaFetchPort,
    ScenePersistencePort,
    VideoFrameExtractorPort,
    VideoGenerationPort,
    VideoGenerationRequest,
    VideoStoragePort,
)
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
_log = logging.getLogger(__name__)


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
    narration_mode: str = "mixed"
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
    # Explicit re-render: replace an existing ready clip (costs credits again).
    force: bool = False


@dataclass(frozen=True)
class SceneVideoResult:
    clip_url: str
    interaction_id: str | None
    extended_from_previous: bool
    credits_used: int
    duration_sec: int
    model_used: str
    resolution_used: str
    already_ready: bool = False

    def to_contract(self) -> dict[str, object]:
        return {
            "clipUrl": self.clip_url,
            "interactionId": self.interaction_id,
            "extendedFromPrevious": self.extended_from_previous,
            "creditsUsed": self.credits_used,
            "durationSec": self.duration_sec,
            "modelUsed": self.model_used,
            "resolutionUsed": self.resolution_used,
            "alreadyReady": self.already_ready,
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
    mode = parse_narration_mode(request.narration_mode)
    if lip == "speaking" and not mode.characters_speak_on_camera:
        if mode is NarrationMode.MUSIC_ONLY:
            return (
                f"SILENT SCENE — NO ONE SPEAKS and there is no dialogue. {names} tell "
                "the story purely through expressive physical acting, gestures, "
                "facial expressions and reactions; do NOT move any character's mouth "
                f"as if talking. {notes}"
            ).strip()
        return (
            "NARRATED SCENE — NO CHARACTER SPEAKS ON CAMERA. A narrator's voice-over "
            f"is added later, so do NOT move any character's mouth as if talking. "
            f"{names} act out the moment with expressive gestures, faces and "
            f"reactions. {notes}"
        ).strip()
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


_NARRATOR_ROW = re.compile(r"^narrator\s*(\[[^\]]*\])?\s*:", re.IGNORECASE)


def is_narrator_row(row: str) -> bool:
    """A story row is the narrator's: ``Narrator: …`` or ``Narrator [warm, slow]: …``."""
    return _NARRATOR_ROW.match(row.strip()) is not None


def _speaking_instruction(
    request: GenerateSceneRequest, names: str, notes: str, duration: int
) -> str:
    """Story scenes: `lyrics` holds `Speaker: line` dialogue. Character lines are
    spoken on camera with lip sync and generated speech audio; Narrator lines
    are off-screen voice-over (no mouth movement)."""
    rows = [ln.strip() for ln in request.lyrics.splitlines() if ln.strip()]
    on_cam = [ln for ln in rows if not is_narrator_row(ln)]
    voiceover = [ln for ln in rows if is_narrator_row(ln)]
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


_SINGING = ("full_singing", "gentle_hum")


def main_character(request: GenerateSceneRequest) -> SceneCharacter | None:
    """The shot's focus: the singer, else the first character listed for the scene."""
    singer = _singer(request)
    if singer is not None:
        return singer
    chars = scene_characters(request)
    return chars[0] if chars else None


def subject_block(request: GenerateSceneRequest) -> str:
    """Who the shot is about: one highlighted lead, the rest in support."""
    chars = scene_characters(request)
    lead = main_character(request)
    if lead is None:
        return ""
    text = (
        f"MAIN CHARACTER: {lead.name}. Keep {lead.name} the visual focus of the whole shot: "
        "largest and clearest in frame, well lit, and the one the camera follows."
    )
    support = [c.name for c in chars if c.id != lead.id]
    if support:
        text += (
            f" Supporting characters ({', '.join(support)}) stay secondary and never "
            f"block or upstage {lead.name}."
        )
    return text


def build_scene_prompt(
    request: GenerateSceneRequest,
    *,
    mode: str,  # 'extension' | 'fresh'
    ref_notes: list[str],
    perf: str,
    duration: int,
) -> str:
    """The shot description sent to the video model, in the order a cinematographer
    would brief it: shot + style, references, subject, the action beat by beat
    (which opens and closes on a stated frame), camera, performance and audio, then constraints.
    Lean on purpose — the approved frames carry the look; only a short Look line
    from the project bible is added, no location blocks."""
    style = request.visual_style or _DEFAULT_STYLE
    if mode == "extension":
        head = (
            f"SEAMLESS CONTINUOUS VIDEO EXTENSION ({duration} seconds) continuing "
            "directly from the previous scene without any jump cut. "
            f"Art Style: {style}."
        )
    else:
        head = (
            f"Children's nursery rhyme animation clip ({duration} seconds), one "
            f"continuous take. Art Style: {style}."
        )
    lines = [head]
    if request.world_bible and request.world_bible.strip():
        lines.append(f"Look & Continuity: {request.world_bible.strip()[:600]}")
    if ref_notes:
        lines.append("Reference Images:\n" + "\n".join(ref_notes))
    subject = subject_block(request)
    if subject:
        lines.append(subject)
    anim = request.animation_prompt.strip()
    if anim:
        lines.append("Animation (what moves, beat by beat):\n" + anim + "\n" + ANIMATION_RULES)
    else:
        lines.append(f"Scene Action: {request.visual_prompt}")
    if request.ideation_notes.strip():
        lines.append(f"Director Notes: {request.ideation_notes.strip()}")
    lines.append(f"Character Performance & Vocals: {perf}")
    lines.append(
        f"Camera Direction: {camera_or_default(request.camera_motion)}. "
        f"{_framing(request.aspect_ratio)} One deliberate camera move for the whole "
        "shot, smooth and steady, no whip pans or shake."
    )
    if request.lip_sync_intensity not in _SINGING:
        lines.append(
            "Audio: natural sound effects and ambience only (footsteps, rustle, "
            "room tone). No background music and no singing in this clip's own "
            "audio; the music is added later."
        )
    lines.append(
        "Consistent lighting, smooth 24fps animation, child-friendly joyful "
        "expression. Avoid: jump cuts, scene changes, morphing or melting shapes, "
        "extra limbs, flicker, on-screen text, captions, logos or watermarks."
    )
    return "\n\n".join(lines)


_KEY_LIKE = re.compile(r"(AIza[0-9A-Za-z_\-]{20,}|[A-Za-z0-9_\-]{32,})")


def _reason(exc: BaseException) -> str:
    """Short, secret-free description of a provider error for the UI."""
    text = " ".join(str(exc).split())
    text = _KEY_LIKE.sub("[redacted]", text)[:180]
    return f"{type(exc).__name__}: {text}" if text else type(exc).__name__


class _Claim:
    """Whether this request holds the scene's generation claim."""

    claimed: bool = False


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
        scenes: ScenePersistencePort | None = None,
    ) -> None:
        self._scenes = scenes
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
        """Run the generation and persist the outcome onto the scene server-side
        (so it survives the client going away), releasing the claim on failure."""
        ctx = _Claim()
        try:
            result = self._run(request, user, ctx)
        except BaseException:
            self._release(request, user, ctx, "Clip generation failed.")
            raise
        if isinstance(result, Err):
            self._release(request, user, ctx, result.failure.message)
        elif ctx.claimed and self._scenes is not None and request.project_id:
            try:
                self._scenes.save_clip(
                    user.uid,
                    request.project_id,
                    request.scene_id,
                    request.aspect_ratio,
                    clip_url=result.value.clip_url,
                    interaction_id=result.value.interaction_id,
                )
            except Exception:  # noqa: BLE001 - the client write + job doc still carry it
                _log.exception("could not persist clip onto scene %s", request.scene_id)
        return result

    def _release(
        self,
        request: GenerateSceneRequest,
        user: AuthenticatedUser,
        ctx: _Claim,
        message: str,
    ) -> None:
        if not (ctx.claimed and self._scenes is not None and request.project_id):
            return
        try:
            self._scenes.fail_clip(
                user.uid,
                request.project_id,
                request.scene_id,
                request.aspect_ratio,
                message=message,
            )
        except Exception:  # noqa: BLE001 - best effort; a stale claim expires on its own
            _log.exception("could not release clip claim on scene %s", request.scene_id)

    def _run(
        self, request: GenerateSceneRequest, user: AuthenticatedUser, ctx: _Claim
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

        persist = self._scenes is not None and bool(request.project_id)
        if persist and not request.force:
            assert self._scenes is not None and request.project_id
            existing = self._scenes.get_ready_clip(
                user.uid, request.project_id, request.scene_id, request.aspect_ratio
            )
            if existing is not None:
                return Ok(
                    SceneVideoResult(
                        clip_url=existing.clip_url,
                        interaction_id=existing.interaction_id,
                        extended_from_previous=is_extension,
                        credits_used=0,
                        duration_sec=duration,
                        model_used=model,
                        resolution_used=resolution,
                        already_ready=True,
                    )
                )

        # Hard rule: no approved starting frame, no generation.
        start_frame = self._start_frame(request)
        if start_frame is None:
            return Err(
                ValidationFailure(
                    f"Scene {request.scene_index} has no approved starting frame. "
                    "Generate and approve its final frame first — video uses the "
                    "starting frame, not the character sheets."
                )
            )

        # Extension continuity: native chaining id and/or the previous last frame.
        prev_id = (
            request.prev_interaction_id_9x16
            if request.aspect_ratio == "9:16"
            else request.prev_interaction_id_16x9
        )
        continuation_frame: FetchedMedia | None = None
        if is_extension:
            continuation_frame = self._extension_fallback_frame(request)
            if continuation_frame is None and not prev_id:
                return Err(
                    ValidationFailure(
                        f"Scene {request.scene_index} extends the previous scene — "
                        f"generate Scene {request.scene_index - 1}'s clip first, or turn "
                        "off Extend Previous Scene."
                    )
                )

        if persist:
            assert self._scenes is not None and request.project_id
            claim = self._scenes.claim_clip(
                user.uid,
                request.project_id,
                request.scene_id,
                request.aspect_ratio,
                force=request.force,
            )
            if claim.outcome is ClaimOutcome.FORBIDDEN:
                return Err(PermissionFailure("This scene belongs to another account."))
            if claim.outcome is ClaimOutcome.IN_PROGRESS:
                return Err(
                    ConflictFailure(
                        f"Scene {request.scene_index} is already being generated — "
                        "wait for it to finish."
                    )
                )
            if claim.outcome is ClaimOutcome.ALREADY_READY and claim.existing:
                return Ok(
                    SceneVideoResult(
                        clip_url=claim.existing.clip_url,
                        interaction_id=claim.existing.interaction_id,
                        extended_from_previous=is_extension,
                        credits_used=0,
                        duration_sec=duration,
                        model_used=model,
                        resolution_used=resolution,
                        already_ready=True,
                    )
                )
            ctx.claimed = claim.outcome is ClaimOutcome.CLAIMED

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

        refs: list[FetchedMedia] = []
        notes: list[str] = []
        if continuation_frame is not None:
            refs.append(continuation_frame)
            notes.append(
                f"Reference image 1 is the EXACT FINAL FRAME of Scene "
                f"{request.scene_index - 1}. Begin frame 1 matching this precise "
                "composition, character positions, outfits, lighting, and background, "
                "then continue the motion forward seamlessly with no jump cut."
            )
        refs.append(start_frame)
        notes.append(
            f"Reference image {len(refs)} is the APPROVED STARTING FRAME of Scene "
            f"{request.scene_index}: it fixes the characters, outfits, set and "
            "lighting for this shot. Keep them identical while animating forward."
        )
        prompt = build_scene_prompt(
            request,
            mode="extension" if is_extension else "fresh",
            ref_notes=notes,
            perf=perf,
            duration=duration,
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
        except Exception as exc:  # noqa: BLE001 - map provider error to domain failure
            # Never swallow the cause: log it for us, and give the creator a short,
            # key-free reason instead of an opaque message.
            _log.exception(
                "video model call failed (scene=%s model=%s ratio=%s)",
                request.scene_id,
                model,
                request.aspect_ratio,
            )
            return Err(
                ProviderFailure(
                    f"Video model did not return a scene clip ({_reason(exc)})."
                )
            )

        ratio_slug = "9x16" if request.aspect_ratio == "9:16" else "16x9"
        url = self._storage.save_video(
            video.data,
            video.mime_type,
            prefix=f"scene_{safe_slug(request.scene_id)}_{ratio_slug}",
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

    def _start_frame(self, request: GenerateSceneRequest) -> FetchedMedia | None:
        """The scene's approved final starting frame (never the draft)."""
        url = request.final_frame_url or ""
        return self._fetch(url) if url else None

    def _fetch(self, url: str) -> FetchedMedia | None:
        try:
            return self._media.fetch(url)
        except Exception:  # noqa: BLE001 - references are best-effort
            return None
