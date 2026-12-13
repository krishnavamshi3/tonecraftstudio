"""Suggest a project's cast from its concept.

Reads the concept, identifies the characters the story needs, matches them against
the creator's Global Characters, and proposes new characters for the gaps. Nothing is
saved - the creator reviews the suggestion and then adds/edits/removes characters.

Prompt building and reply parsing are pure functions (unit tested); the model call
lives behind TextGenerationPort.
"""
# ruff: noqa: E501 - the prompt template and messages read better unwrapped

from __future__ import annotations

import json
import re
from dataclasses import dataclass, field
from typing import Any

from ...domain.entities.authenticated_user import AuthenticatedUser
from ...domain.entities.cast_suggestion import (
    CAST_ROLES,
    DEFAULT_ROLE,
    CastMatch,
    CastSuggestionResult,
    NewCharacterIdea,
)
from ...domain.entities.ledger import LedgerEntry
from ...domain.failures import ProviderFailure, ValidationFailure
from ...domain.ports import LedgerPort, TextGenerationPort
from ...domain.result import Err, Ok, Result
from ...infrastructure.ai.models import (
    agent_credits,
    select_agent_model,
    usd_for_credits,
)
from ..credits.budget_guard import BudgetGuard
from ..ratelimit.rate_limit_guard import RateLimitGuard

MAX_CANDIDATES = 60
MAX_NEW_CHARACTERS = 6
MAX_MATCHES = 12

_FENCE_START = re.compile(r"^```[a-z]*\n?", re.IGNORECASE)
_FENCE_END = re.compile(r"\n?```$", re.IGNORECASE)


@dataclass(frozen=True)
class CandidateCharacter:
    """A global character the creator already owns."""

    id: str
    name: str
    tag: str = ""
    style_dna: str = ""


@dataclass(frozen=True)
class SuggestCastRequest:
    title: str
    concept: str
    target_age: str = ""
    visual_style: str = ""
    candidates: list[CandidateCharacter] = field(default_factory=list)
    agent_model: str | None = None
    project_id: str | None = None


def build_cast_prompt(request: SuggestCastRequest) -> str:
    candidates = request.candidates[:MAX_CANDIDATES]
    if candidates:
        listed = "\n".join(
            f'- id="{c.id}" | {c.name}'
            + (f" ({c.tag})" if c.tag else "")
            + (f": {c.style_dna[:160]}" if c.style_dna else "")
            for c in candidates
        )
    else:
        listed = "(none - the creator has no unused global characters)"
    return f"""You are a casting director for ToneCraft, a children's animated video studio.
Read the project below, decide which characters the story needs, then match them to the creator's existing characters.

PROJECT:
- Title: {request.title or "Untitled"}
- Target Age: {request.target_age or "Toddlers 2-5 yrs"}
- Visual Style: {request.visual_style or "3D Stop-Motion Felt Storybook"}
- Concept: {request.concept}

EXISTING CHARACTERS (the creator's Global Characters, not yet in this project):
{listed}

Return ONLY a JSON object (no markdown, no commentary) with this exact shape:
{{
  "matches": [{{"characterId": "<id from the list above>", "role": "<role>", "reason": "<one short sentence: why they fit>"}}],
  "newCharacters": [{{"name": "<name>", "role": "<role>", "description": "<1-2 sentences: look, personality, signature outfit/colours>"}}]
}}

Rules:
- "role" must be one of: {", ".join(CAST_ROLES)}.
- Only match an existing character when it genuinely fits the concept; use their exact id. Never invent ids.
- Suggest a newCharacter only for a character the story needs that NO existing character fits. At most {MAX_NEW_CHARACTERS}.
- Keep the cast small and focused: usually 1 to 4 characters in total across matches and newCharacters.
- Exactly one character should be the "Lead Character" when the story has a hero."""


def clean_json_text(raw: str) -> str:
    text = raw.strip()
    text = _FENCE_START.sub("", text)
    text = _FENCE_END.sub("", text)
    return text.strip()


def _role(value: Any) -> str:
    text = str(value or "").strip()
    for role in CAST_ROLES:
        if role.lower() == text.lower():
            return role
    return DEFAULT_ROLE


def parse_cast_suggestion(
    raw: str, candidates: list[CandidateCharacter]
) -> tuple[list[CastMatch], list[NewCharacterIdea]] | None:
    """Parse the model reply. None when it is not a JSON object.

    Unknown / duplicate candidate ids are dropped (the model must not invent
    characters), as are nameless new characters.
    """
    try:
        data = json.loads(clean_json_text(raw))
    except (ValueError, TypeError):
        return None
    if not isinstance(data, dict):
        return None

    known = {c.id for c in candidates[:MAX_CANDIDATES]}
    matches: list[CastMatch] = []
    seen: set[str] = set()
    for item in data.get("matches") or []:
        if not isinstance(item, dict):
            continue
        cid = str(item.get("characterId") or "").strip()
        if cid not in known or cid in seen:
            continue
        seen.add(cid)
        matches.append(
            CastMatch(
                character_id=cid,
                role=_role(item.get("role")),
                reason=str(item.get("reason") or "").strip()[:240],
            )
        )

    ideas: list[NewCharacterIdea] = []
    taken = {c.name.strip().lower() for c in candidates}
    for item in data.get("newCharacters") or []:
        if not isinstance(item, dict):
            continue
        name = str(item.get("name") or "").strip()
        # A "new" character that duplicates an existing one's name is just that character.
        if not name or name.lower() in taken:
            continue
        taken.add(name.lower())
        ideas.append(
            NewCharacterIdea(
                name=name[:60],
                role=_role(item.get("role")),
                description=str(item.get("description") or "").strip()[:400],
            )
        )
    return matches[:MAX_MATCHES], ideas[:MAX_NEW_CHARACTERS]


class SuggestCastUseCase:
    def __init__(
        self,
        text_gen: TextGenerationPort,
        ledger: LedgerPort,
        budget: BudgetGuard | None = None,
        rate_limiter: RateLimitGuard | None = None,
    ) -> None:
        self._text_gen = text_gen
        self._ledger = ledger
        self._budget = budget
        self._rate_limiter = rate_limiter

    def execute(
        self, request: SuggestCastRequest, user: AuthenticatedUser
    ) -> Result[CastSuggestionResult]:
        if not request.concept.strip():
            return Err(ValidationFailure("Add a concept to the project first."))

        model = select_agent_model(request.agent_model)
        credits = agent_credits(model, "batch")

        if self._budget is not None:
            denied = self._budget.check(
                owner_id=user.uid,
                project_id=request.project_id,
                planned_credits=credits,
            )
            if denied is not None:
                return Err(denied)
        if self._rate_limiter is not None:
            denied = self._rate_limiter.check_and_reserve(owner_id=user.uid, model=model)
            if denied is not None:
                return Err(denied)

        try:
            raw = self._text_gen.generate(build_cast_prompt(request), model)
        except Exception:  # noqa: BLE001 - map provider error to domain failure
            return Err(ProviderFailure("Cast suggestion failed. Please try again."))

        parsed = parse_cast_suggestion(raw, request.candidates)
        if parsed is None:
            return Err(ProviderFailure("The AI model returned an unreadable cast. Please try again."))
        matches, ideas = parsed

        self._ledger.append(
            LedgerEntry(
                owner_id=user.uid,
                project_id=request.project_id or "project",
                project_title=request.title or "ToneCraft Project",
                action="AI Cast Suggestion",
                model=model,
                credits=credits,
                estimated_usd=usd_for_credits(credits),
            )
        )
        return Ok(
            CastSuggestionResult(
                matches=matches,
                new_characters=ideas,
                model_used=model,
                credits_used=credits,
            )
        )
