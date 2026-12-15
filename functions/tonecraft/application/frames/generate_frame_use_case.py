"""Generate a scene's starting keyframe (cheap draft or final high-res), with
character-sheet + previous-frame references and reprompt support.
Ported from legacy POST /api/projects/:id/generate-frame."""

from __future__ import annotations

import logging
import time
from collections.abc import Callable
from dataclasses import dataclass

from ...domain.character_images import usable_reference
from ...domain.entities.authenticated_user import AuthenticatedUser
from ...domain.entities.ledger import LedgerEntry
from ...domain.entities.media import FetchedMedia, GeneratedImage
from ...domain.entities.scene_media import safe_slug
from ...domain.failures import ProviderFailure, ValidationFailure
from ...domain.locations import LocationRef
from ...domain.ports import (
    ImageGenerationError,
    ImageGenerationPort,
    ImageGenerationRequest,
    ImageStoragePort,
    LedgerPort,
    MediaFetchPort,
    ScenePersistencePort,
)
from ...domain.prominence import FRAME_PROMINENCE
from ...domain.result import Err, Ok, Result
from ...domain.tags import extract_tags, make_tag, normalize_tag
from ...infrastructure.ai.models import (
    frame_credits,
    select_frame_model,
    select_frame_size,
    usd_for_credits,
)
from ..credits.budget_guard import BudgetGuard
from ..ratelimit.rate_limit_guard import RateLimitGuard

_DEFAULT_STYLE = "3D Stop-Motion Felt Storybook"
_MAX_PARTS = 6  # reference-image cap before the text prompt (mirrors legacy)


_log = logging.getLogger(__name__)


@dataclass(frozen=True)
class FrameCharacter:
    id: str
    name: str
    role: str
    style_dna: str = ""
    reference_image_url: str = ""
    # Every gallery view (main first). Falls back to `reference_image_url`.
    reference_image_urls: tuple[str, ...] = ()
    tag: str = ""  # '@Mimi'; derived from the name when absent

    @property
    def handle(self) -> str:
        return self.tag or make_tag(self.name)

    def reference_urls(self) -> tuple[str, ...]:
        if self.reference_image_urls:
            return self.reference_image_urls
        return (self.reference_image_url,) if self.reference_image_url else ()


@dataclass(frozen=True)
class GenerateFrameRequest:
    scene_id: str
    scene_index: int
    scene_title: str
    section_type: str
    visual_prompt: str
    camera_motion: str = ""
    ideation_notes: str = ""
    character_ids: tuple[str, ...] = ()
    singing_character_id: str | None = None
    draft_frame_url: str | None = None
    final_frame_url: str | None = None
    tier: str = "draft"  # 'draft' | 'final'
    aspect_ratio: str = "16:9"  # '16:9' | '9:16'
    image_model: str | None = None
    image_size: str | None = None
    reprompt_instruction: str | None = None
    use_current_frame_as_base: bool = False
    visual_style: str = _DEFAULT_STYLE
    project_title: str = "Nursery Rhyme Project"
    world_bible: str | None = None
    prev_scene_title: str | None = None
    prev_draft_frame_url: str | None = None
    prev_final_frame_url: str | None = None
    characters: tuple[FrameCharacter, ...] = ()
    project_id: str | None = None
    # Library of places; the scene's own location is `location_tag` plus any
    # '@Tag' mentioned in `visual_prompt`.
    locations: tuple[LocationRef, ...] = ()
    location_tag: str | None = None


@dataclass(frozen=True)
class FrameResult:
    frame_url: str
    tier: str
    model_used: str
    image_size: str
    credits_used: int

    def to_contract(self) -> dict[str, object]:
        label = "640px low-res" if self.tier == "draft" else self.image_size
        return {
            "frameUrl": self.frame_url,
            "tier": self.tier,
            "modelUsed": self.model_used,
            "imageSize": label,
            "creditsUsed": self.credits_used,
        }


def scene_characters(request: GenerateFrameRequest) -> list[FrameCharacter]:
    """Characters picked for the scene, plus any referenced as '@Tag' in its prompt."""
    mentioned = {normalize_tag(t) for t in extract_tags(request.visual_prompt)}
    return [
        c
        for c in request.characters
        if c.id in request.character_ids or normalize_tag(c.handle) in mentioned
    ]


def scene_locations(request: GenerateFrameRequest) -> list[LocationRef]:
    """Every library location the scene uses: the explicit tag first, then each
    distinct '@Tag' in the prompt that names a location."""
    wanted = [request.location_tag or "", *extract_tags(request.visual_prompt)]
    out: list[LocationRef] = []
    for tag in wanted:
        if not tag:
            continue
        for loc in request.locations:
            if normalize_tag(loc.handle) == normalize_tag(tag) and loc not in out:
                out.append(loc)
    return out


def scene_location(request: GenerateFrameRequest) -> LocationRef | None:
    """The scene's location: the explicit tag first, else the first '@Tag' in the prompt."""
    wanted = [request.location_tag or "", *extract_tags(request.visual_prompt)]
    for tag in wanted:
        if not tag:
            continue
        for loc in request.locations:
            if normalize_tag(loc.handle) == normalize_tag(tag):
                return loc
    return None


def build_frame_prompt(
    request: GenerateFrameRequest, ref_notes: list[str], singer_name: str | None
) -> str:
    lines = [
        f"Children's nursery rhyme animated film STARTING KEYFRAME ({request.aspect_ratio}).",
        f"Art Style: {request.visual_style or _DEFAULT_STYLE}.",
    ]
    if request.world_bible:
        lines.append(
            f"Look & Continuity Bible (applies to every scene): {request.world_bible[:1200]}"
        )
    if ref_notes:
        lines.append("Visual References:\n" + "\n".join(ref_notes))
    roster = [c for c in scene_characters(request)]
    if roster:
        names = ", ".join(c.name for c in roster)
        lines.append(
            "CHARACTER CONSISTENCY (highest priority): the character reference "
            "images are the ONLY source of truth for how each character looks. "
            "Draw each character EXACTLY as in its reference image - same species, "
            "face, body shape, proportions, colors, markings and outfit. Do NOT "
            "redesign, restyle, swap or invent characters, and ignore any text "
            "description that contradicts a reference image. "
            f"The only characters in this frame are: {names}."
        )
    loc = scene_location(request)
    if loc is not None:
        lines.append(
            f"LOCATION CONSISTENCY: this scene takes place in {loc.name} ({loc.handle}). "
            f"{loc.description[:300]} Keep the same architecture, layout, palette and "
            "props as the location reference image when one is provided."
        )
    lines.append(FRAME_PROMINENCE)
    lines.append(
        f'Scene {request.scene_index}: "{request.scene_title}" ({request.section_type}).'
    )
    lines.append(f"Visual Staging: {request.visual_prompt}")
    if request.ideation_notes.strip():
        lines.append(f"Creator Ideation Notes: {request.ideation_notes.strip()}")
    lines.append(
        f"{singer_name} is framed clearly as the on-screen singer."
        if singer_name
        else "Off-screen singer: characters are mid-action with joyful, expressive "
        "poses (not lip-syncing to camera)."
    )
    if request.camera_motion:
        lines.append(f"Camera Composition: {request.camera_motion}.")
    if request.reprompt_instruction and request.reprompt_instruction.strip():
        lines.append(
            "IMPORTANT REPROMPT / EDIT CHANGE REQUESTED BY CREATOR: "
            f"{request.reprompt_instruction.strip()}"
        )
    lines.append(
        "Single crisp film still frame (first frame of the shot). Light and colour "
        "exactly as the Visual Staging describes (a night scene stays night, with "
        "its lamp and moonlight glow); rich, harmonious, saturated-but-soft colour, "
        "cinematic lighting, delicate material textures, soft shadows. Zero "
        "on-screen text, no subtitles, no UI overlays, no watermarks, no logos, no "
        "extra characters."
    )
    return "\n\n".join(lines)

_RETRY_DELAY_SEC = 2.0


class GenerateFrameUseCase:
    def __init__(
        self,
        image: ImageGenerationPort,
        storage: ImageStoragePort,
        media_fetch: MediaFetchPort,
        ledger: LedgerPort,
        budget: BudgetGuard | None = None,
        rate_limiter: RateLimitGuard | None = None,
        scenes: ScenePersistencePort | None = None,
    ) -> None:
        self._scenes = scenes
        self._image = image
        self._storage = storage
        self._media = media_fetch
        self._ledger = ledger
        self._budget = budget
        self._rate_limiter = rate_limiter

    def _generate_with_retry(self, req: ImageGenerationRequest) -> GeneratedImage:
        """One retry when the model answers without an image — that is usually
        transient. A safety-filter refusal is final, so it is not retried."""
        try:
            return self._image.generate(req)
        except ImageGenerationError as exc:
            # Final: a safety refusal, or a rate limit/quota (an instant retry
            # only burns more of it).
            if "safety filter" in exc.reason or "rate-limited" in exc.reason:
                raise
            _log.info("retrying frame once: %s", exc.reason)
            time.sleep(_RETRY_DELAY_SEC)
            return self._image.generate(req)

    def execute(
        self, request: GenerateFrameRequest, user: AuthenticatedUser
    ) -> Result[FrameResult]:
        """Generate the frame and persist the outcome onto the scene server-side
        (so it survives the client going away)."""
        scenes = self._scenes
        persist = scenes is not None and bool(request.project_id) and bool(request.scene_id)
        if persist:
            assert scenes is not None and request.project_id
            _safely(
                lambda: scenes.begin_frame(
                    user.uid, request.project_id or "", request.scene_id, request.tier
                )
            )
        try:
            result = self._run(request, user)
        except BaseException:
            if persist:
                assert scenes is not None
                _safely(
                    lambda: scenes.fail_frame(
                        user.uid,
                        request.project_id or "",
                        request.scene_id,
                        request.tier,
                        message="Frame generation failed.",
                    )
                )
            raise
        if persist:
            assert scenes is not None
            if isinstance(result, Err):
                msg = result.failure.message
                _safely(
                    lambda: scenes.fail_frame(
                        user.uid,
                        request.project_id or "",
                        request.scene_id,
                        request.tier,
                        message=msg,
                    )
                )
            else:
                ok = result.value
                _safely(
                    lambda: scenes.save_frame(
                        user.uid,
                        request.project_id or "",
                        request.scene_id,
                        request.tier,
                        frame_url=ok.frame_url,
                        image_size=ok.image_size,
                        reprompted=_has_reprompt(request)
                        and bool(request.draft_frame_url),
                    )
                )
        return result

    def _run(
        self, request: GenerateFrameRequest, user: AuthenticatedUser
    ) -> Result[FrameResult]:
        if not request.scene_id.strip():
            return Err(
                ValidationFailure(
                    "Scene payload is required to generate a starting frame."
                )
            )

        model = select_frame_model(request.image_model, request.tier)
        size = select_frame_size(model, request.tier, request.image_size)
        credits = frame_credits(model, request.tier, size)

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

        ref_images, ref_notes = self._collect_references(request)
        singer = _singer_name(request)
        prompt = build_frame_prompt(request, ref_notes, singer)

        image_request = ImageGenerationRequest(
            prompt=prompt,
            model=model,
            aspect_ratio=request.aspect_ratio,
            image_size=size if request.tier == "final" else None,
            reference_images=tuple(ref_images),
        )
        try:
            image = self._generate_with_retry(image_request)
        except ImageGenerationError as exc:
            _log.warning("image model returned no frame: %s", exc.reason)
            return Err(ProviderFailure(exc.reason))
        except Exception:  # noqa: BLE001 - map provider error to domain failure
            _log.exception("frame generation failed")
            return Err(
                ProviderFailure(
                    "Frame generation failed unexpectedly (see the function logs)."
                )
            )

        url = self._storage.save_image(
            image.data,
            image.mime_type,
            prefix=f"{request.tier}_frame_{safe_slug(request.scene_id)}",
        )

        action = (
            f"Scene {request.scene_index} Low-Res Draft Starting Frame"
            + (" (Reprompt)" if _has_reprompt(request) else "")
            if request.tier == "draft"
            else f"Scene {request.scene_index} Final Starting Frame ({size})"
        )
        self._ledger.append(
            LedgerEntry(
                owner_id=user.uid,
                project_id=request.project_id or "project",
                project_title=request.project_title,
                action=action,
                model=model,
                credits=credits,
                estimated_usd=usd_for_credits(credits),
            )
        )

        return Ok(
            FrameResult(
                frame_url=url,
                tier=request.tier,
                model_used=model,
                image_size=size,
                credits_used=credits,
            )
        )

    def _collect_references(
        self, request: GenerateFrameRequest
    ) -> tuple[list[FetchedMedia], list[str]]:
        images: list[FetchedMedia] = []
        notes: list[str] = []

        def add(url: str, note: str, *, character: bool = False) -> None:
            if not url or len(images) >= _MAX_PARTS - 1:
                return
            media = self._fetch(url)
            if character and media is not None:
                # Skip unsupported/oversized character art instead of failing
                # the whole generation (see domain/character_images.py).
                media = usable_reference(media)
            if media is None:
                return
            images.append(media)
            notes.append(f"Reference {len(images)} {note}")

        if request.use_current_frame_as_base:
            base = request.draft_frame_url or request.final_frame_url or ""
            add(
                base,
                "is the CURRENT STARTING FRAME to refine based on the user's "
                "reprompt instructions.",
            )

        has_prev = bool(
            request.prev_final_frame_url or request.prev_draft_frame_url
        )
        # Reserve one slot for the previous keyframe; characters fill the rest.
        budget = max(1, (_MAX_PARTS - 1) - len(images) - (1 if has_prev else 0))
        roster = scene_characters(request)[:4]
        queue: list[tuple[FrameCharacter, str, int]] = []
        # Round-robin so every character gets its main image first, then extra
        # views (back/side) while budget remains.
        depth = 0
        while len(queue) < budget:
            added = False
            for ch in roster:
                urls = ch.reference_urls()
                if depth < len(urls) and len(queue) < budget:
                    queue.append((ch, urls[depth], depth))
                    added = True
            if not added:
                break
            depth += 1
        for ch, url, depth in queue:
            view = "main reference" if depth == 0 else f"alternate view #{depth}"
            add(
                url,
                f"is the {view} of character {ch.name} ({ch.role}): "
                f"{ch.style_dna[:160]} - draw {ch.name} exactly like this image.",
                character=True,
            )

        for loc in scene_locations(request)[:2]:
            if not loc.reference_image_urls:
                continue
            add(
                loc.reference_image_urls[0],
                f"is the LOCATION reference for {loc.name} ({loc.handle}) - match this "
                "place's layout, palette and props.",
            )

        prev = request.prev_final_frame_url or request.prev_draft_frame_url or ""
        add(
            prev,
            f"is the PREVIOUS SCENE ({request.prev_scene_title}) keyframe — use it "
            "ONLY for world palette, lighting and scale continuity; do not copy "
            "its characters if they differ from the character references.",
        )
        return images, notes

    def _fetch(self, url: str) -> FetchedMedia | None:
        try:
            return self._media.fetch(url)
        except Exception:  # noqa: BLE001 - references are best-effort
            return None


def _singer_name(request: GenerateFrameRequest) -> str | None:
    if not request.singing_character_id:
        return None
    for c in scene_characters(request):
        if c.id == request.singing_character_id:
            return c.name
    return None


def _safely(action: Callable[[], None]) -> None:
    """Scene persistence is best effort: the client write + job doc still carry
    the result, so a Firestore hiccup must not fail a generation that succeeded."""
    try:
        action()
    except Exception:  # noqa: BLE001
        _log.exception("scene persistence failed")


def _has_reprompt(request: GenerateFrameRequest) -> bool:
    return bool(request.reprompt_instruction and request.reprompt_instruction.strip())
