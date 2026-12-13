"""Generate AI character reference art, store it, and record a ledger entry.
Ported from legacy /api/characters/generate. Depends only on ports."""

from __future__ import annotations

import logging
from dataclasses import dataclass, field
from urllib.parse import urlparse

from ...domain.entities.authenticated_user import AuthenticatedUser
from ...domain.entities.ledger import LedgerEntry
from ...domain.entities.media import FetchedMedia, GeneratedCharacterResult
from ...domain.failures import ProviderFailure, ValidationFailure
from ...domain.ports import (
    ImageGenerationError,
    ImageGenerationPort,
    ImageGenerationRequest,
    ImageStoragePort,
    LedgerPort,
    MediaFetchPort,
)
from ...domain.result import Err, Ok, Result
from ...infrastructure.ai.models import select_image_model, usd_for_credits
from ..credits.budget_guard import BudgetGuard
from ..ratelimit.rate_limit_guard import RateLimitGuard

# Legacy prompt wrapper (server.ts) — kept faithful for visual consistency.
_PROMPT_TEMPLATE = (
    "Children's animation production character reference portrait, front-facing "
    "character sheet pose on a clean neutral light-gray studio backdrop, crisp "
    "consistent details for multi-scene video continuity, no text, no watermark: {prompt}"
)


_LOCATION_TEMPLATE = (
    "Children's animation production LOCATION reference, wide establishing shot with "
    "no characters, clear layout, consistent props and palette for multi-scene video "
    "continuity, no text, no watermark: {prompt}"
)
_PROP_TEMPLATE = (
    "Children's animation production PROP reference: a single object, centered, shown "
    "clearly from a three-quarter view on a clean neutral light-gray studio backdrop, "
    "with consistent shape, colours and materials for multi-scene video continuity, "
    "no characters, no text, no watermark: {prompt}"
)
_GROUP_TEMPLATE = (
    "Children's animation production GROUP character reference: every character "
    "from the attached reference images appears together in ONE image, standing side "
    "by side, full body, facing the camera, on a clean neutral light-gray studio "
    "backdrop. Keep each character's identity, face, colours, outfit and art style "
    "exactly as in its own reference image; do not merge, add or drop characters; "
    "no text, no watermark: {prompt}"
)
_REFERENCE_SUFFIX = (
    " Use the attached reference image(s) only as visual guidance for the look "
    "(shape, colours, outfit, materials, style); do not copy their background or any text."
)
MAX_REFERENCE_IMAGES = 3
MAX_GROUP_MEMBERS = 5
_STORAGE_HOSTS = ("firebasestorage.googleapis.com", "storage.googleapis.com")
_log = logging.getLogger(__name__)


def _is_storage_url(url: str) -> bool:
    """Reference images must live in our own Storage, never an arbitrary host."""
    if url.startswith("gs://"):
        return True
    parsed = urlparse(url)
    return parsed.scheme == "https" and parsed.hostname in _STORAGE_HOSTS


_EDIT_TEMPLATE = (
    "Edit the attached reference image. Apply ONLY this change and keep everything "
    "else (identity, style, pose, framing, background) identical: {instruction}"
)


@dataclass(frozen=True)
class GenerateCharacterRequest:
    name: str
    prompt: str
    image_model: str | None = None
    image_size: str | None = None
    quality: str | None = None
    project_id: str | None = None
    project_title: str | None = None
    kind: str = "character"  # 'character' | 'location' | 'prop' | 'group'
    # Edit mode (Flow-style "What do you want to change?"): the current image +
    # the requested change; `prompt` may then be blank.
    base_image_url: str | None = None
    edit_instruction: str | None = None
    # Up to MAX_REFERENCE_IMAGES uploaded images the user wants the result to
    # resemble (a toy photo, a sketch). Guidance only; never the saved image.
    reference_image_urls: tuple[str, ...] = field(default_factory=tuple)


class GenerateCharacterImageUseCase:
    def __init__(
        self,
        image: ImageGenerationPort,
        storage: ImageStoragePort,
        ledger: LedgerPort,
        budget: BudgetGuard | None = None,
        rate_limiter: RateLimitGuard | None = None,
        media_fetch: MediaFetchPort | None = None,
    ) -> None:
        self._media = media_fetch
        self._image = image
        self._storage = storage
        self._ledger = ledger
        self._budget = budget
        self._rate_limiter = rate_limiter

    def execute(
        self, request: GenerateCharacterRequest, user: AuthenticatedUser
    ) -> Result[GeneratedCharacterResult]:
        name = request.name.strip()
        prompt = request.prompt.strip()
        instruction = (request.edit_instruction or "").strip()
        is_location = request.kind == "location"
        is_prop = request.kind == "prop"
        is_group = request.kind == "group"
        noun = "Location" if is_location else "Prop" if is_prop else "Character"
        editing = bool(instruction)
        if editing and not request.base_image_url:
            return Err(ValidationFailure("Editing needs the current image."))
        if not name or (not prompt and not editing):
            return Err(ValidationFailure(f"{noun} name and visual description are required."))
        base_refs: tuple[FetchedMedia, ...] = ()
        if editing:
            fetched = self._fetch_base(request.base_image_url or "")
            if fetched is None:
                return Err(ValidationFailure("Could not load the current image to edit."))
            base_refs = (fetched,)

        max_refs = MAX_GROUP_MEMBERS if is_group else MAX_REFERENCE_IMAGES
        ref_urls = tuple(u for u in request.reference_image_urls if u)[:max_refs]
        extra_refs: list[FetchedMedia] = []
        for ref_url in ref_urls:
            if not _is_storage_url(ref_url):
                return Err(ValidationFailure("Reference images must be uploaded through the app."))
            fetched_ref = self._fetch_base(ref_url)
            if fetched_ref is None:
                return Err(
                    ValidationFailure("Could not load a reference image. Try uploading it again.")
                )
            extra_refs.append(fetched_ref)
        base_refs = base_refs + tuple(extra_refs)

        selection = select_image_model(
            request.image_model, request.image_size, quality=request.quality
        )

        if self._budget is not None:
            denied = self._budget.check(
                owner_id=user.uid,
                project_id=request.project_id,
                planned_credits=selection.credits,
            )
            if denied is not None:
                return Err(denied)

        if self._rate_limiter is not None:
            denied = self._rate_limiter.check_and_reserve(
                owner_id=user.uid, model=selection.model_id
            )
            if denied is not None:
                return Err(denied)

        suffix = _REFERENCE_SUFFIX if extra_refs and not is_group else ""
        try:
            image = self._image.generate(
                ImageGenerationRequest(
                    prompt=(
                        _EDIT_TEMPLATE.format(instruction=instruction) + suffix
                        if editing
                        else (
                            _LOCATION_TEMPLATE
                            if is_location
                            else _PROP_TEMPLATE
                            if is_prop
                            else _GROUP_TEMPLATE
                            if is_group
                            else _PROMPT_TEMPLATE
                        ).format(prompt=prompt)
                        + suffix
                    ),
                    model=selection.model_id,
                    aspect_ratio="16:9" if is_location else "1:1",
                    image_size=selection.image_size,
                    reference_images=base_refs,
                )
            )
        except ImageGenerationError as exc:
            _log.warning("image model returned no image: %s", exc.reason)
            return Err(ProviderFailure(exc.reason))
        except Exception:  # noqa: BLE001 - map any provider error to a domain failure
            _log.exception("image generation failed")
            return Err(ProviderFailure("The image model did not return an image."))

        url = self._storage.save_image(image.data, image.mime_type, prefix="char_ai")

        scoped = request.project_id
        self._ledger.append(
            LedgerEntry(
                owner_id=user.uid,
                project_id=scoped or "vault",
                project_title=(
                    (request.project_title or "Project Character")
                    if scoped
                    else "Global Character Vault"
                ),
                action=(
                    f"{'Edited' if editing else 'Generated'} "
                    f"{'project' if scoped else 'global'} {noun.lower()} "
                    f'"{name}" ({selection.image_size})'
                ),
                model=selection.model_id,
                credits=selection.credits,
                estimated_usd=usd_for_credits(selection.credits),
            )
        )

        return Ok(
            GeneratedCharacterResult(
                reference_image_url=url,
                model_used=selection.model_id,
                style_dna=prompt,
            )
        )

    def _fetch_base(self, url: str) -> FetchedMedia | None:
        if self._media is None:
            return None
        try:
            return self._media.fetch(url)
        except Exception:  # noqa: BLE001 - surfaced as a validation error
            return None
