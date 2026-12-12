"""Generate AI character reference art, store it, and record a ledger entry.
Ported from legacy /api/characters/generate. Depends only on ports."""

from __future__ import annotations

from dataclasses import dataclass

from ...domain.entities.authenticated_user import AuthenticatedUser
from ...domain.entities.ledger import LedgerEntry
from ...domain.entities.media import GeneratedCharacterResult
from ...domain.failures import ProviderFailure, ValidationFailure
from ...domain.ports import (
    ImageGenerationPort,
    ImageGenerationRequest,
    ImageStoragePort,
    LedgerPort,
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


@dataclass(frozen=True)
class GenerateCharacterRequest:
    name: str
    prompt: str
    image_model: str | None = None
    image_size: str | None = None
    quality: str | None = None
    project_id: str | None = None
    project_title: str | None = None


class GenerateCharacterImageUseCase:
    def __init__(
        self,
        image: ImageGenerationPort,
        storage: ImageStoragePort,
        ledger: LedgerPort,
        budget: BudgetGuard | None = None,
        rate_limiter: RateLimitGuard | None = None,
    ) -> None:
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
        if not name or not prompt:
            return Err(
                ValidationFailure("Character name and visual description are required.")
            )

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

        try:
            image = self._image.generate(
                ImageGenerationRequest(
                    prompt=_PROMPT_TEMPLATE.format(prompt=prompt),
                    model=selection.model_id,
                    aspect_ratio="1:1",
                    image_size=selection.image_size,
                )
            )
        except Exception:  # noqa: BLE001 - map any provider error to a domain failure
            return Err(ProviderFailure("The image model did not return an image."))

        url = self._storage.save_image(
            image.data, image.mime_type, prefix="char_ai"
        )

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
                    f'Generated {"project" if scoped else "global"} character '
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
