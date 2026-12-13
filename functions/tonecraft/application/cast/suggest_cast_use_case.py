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
    NewPlaceIdea,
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
MAX_PROPS = 6
MAX_NEW_PLACES = 4
MAX_PLACES_LISTED = 40
MAX_SCRIPT_CHARS = 6000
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
class KnownPlace:
    """A place already in the creator's library (Global or this project's)."""

    name: str
    tag: str = ""
    description: str = ""


@dataclass(frozen=True)
class SuggestCastRequest:
    title: str
    concept: str
    target_age: str = ""
    visual_style: str = ""
    candidates: list[CandidateCharacter] = field(default_factory=list)
    # The saved script / lyrics, when the project already has them (song flow does).
    script_text: str = ""
    # Names already in this project's cast: never suggested again.
    cast_names: list[str] = field(default_factory=list)
    # Places already in the library: matching settings need no new place.
    places: list[KnownPlace] = field(default_factory=list)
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
    script = request.script_text.strip()[:MAX_SCRIPT_CHARS]
    script_block = f"\nSCRIPT / LYRICS SO FAR:\n{script}\n" if script else ""
    in_cast = ", ".join(n for n in request.cast_names if n.strip())
    cast_block = (
        f"\nALREADY IN THE CAST (never suggest these again): {in_cast}\n" if in_cast else ""
    )
    known_places = request.places[:MAX_PLACES_LISTED]
    places_block = (
        "\nEXISTING PLACES (already in the creator's library; never suggest these again):\n"
        + "\n".join(
            f"- {p.name}"
            + (f" ({p.tag})" if p.tag else "")
            + (f": {p.description[:100]}" if p.description else "")
            for p in known_places
        )
        + "\n"
        if known_places
        else ""
    )
    return f"""You are a casting director and continuity supervisor for ToneCraft, a children's animated video studio.
Read the project below, decide which characters AND recurring props the story needs so every scene stays visually consistent, then match them to the creator's existing characters.

PROJECT:
- Title: {request.title or "Untitled"}
- Target Age: {request.target_age or "Toddlers 2-5 yrs"}
- Visual Style: {request.visual_style or "3D Stop-Motion Felt Storybook"}
- Concept: {request.concept}
{script_block}{cast_block}{places_block}
EXISTING CHARACTERS (the creator's Global Characters, not yet in this project):
{listed}

Return ONLY a JSON object (no markdown, no commentary) with this exact shape:
{{
  "matches": [{{"characterId": "<id from the list above>", "role": "<role>", "reason": "<one short sentence: why they fit>"}}],
  "newCharacters": [{{"name": "<name>", "role": "<role>", "description": "<1-2 sentences: exact look - species, colours, outfit>"}}],
  "props": [{{"name": "<short object name, e.g. Red toy>", "description": "<1-2 sentences: exact look - colour, shape, size, material>"}}],
  "newPlaces": [{{"name": "<place name>", "description": "<1-2 sentences: layout, colours, key furniture/props, lighting>"}}]
}}

Rules:
- "role" must be one of: {", ".join(CAST_ROLES)}. For a prop leave "role" empty.
- Only match an existing character when it genuinely fits the concept; use their exact id. Never invent ids.
- "newCharacters": only people/creatures the story needs that NO existing character fits (including named background characters that appear more than once). Objects never go here.
- "props": scan the concept and script line by line and list EVERY physical object that is named or clearly implied and is central or appears in more than one moment: toys, baskets, balloons, vehicles, instruments, food items, magic items, etc. When colours or numbers distinguish them (a red toy and a blue toy) make ONE prop per distinct item. Give each a precise visual description (colour, shape, size, material). Skip only generic one-off scenery. At most {MAX_PROPS}. Do not return an empty "props" list when the text mentions such objects.
- Also suggest "newPlaces": the distinct settings the story is set in (e.g. kitchen, garden, bedroom) that are NOT in EXISTING PLACES, each with a precise visual description so the setting looks the same in every scene. At most {MAX_NEW_PLACES}; skip one-off backdrops.
- Never suggest anything already in the cast. At most {MAX_NEW_CHARACTERS} newCharacters.
- Keep the cast small and focused: usually 1 to 4 people/creatures. Exactly one should be the "Lead Character" when the story has a hero."""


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
    raw: str,
    candidates: list[CandidateCharacter],
    cast_names: list[str] | None = None,
    places: list[KnownPlace] | None = None,
) -> tuple[list[CastMatch], list[NewCharacterIdea], list[NewPlaceIdea]] | None:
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
    taken = {c.name.strip().lower() for c in candidates} | {
        n.strip().lower() for n in (cast_names or [])
    }
    for item in data.get("newCharacters") or []:
        if not isinstance(item, dict):
            continue
        name = str(item.get("name") or "").strip()
        # A "new" character that duplicates an existing one's name is just that character.
        if not name or name.lower() in taken:
            continue
        taken.add(name.lower())
        kind = "prop" if str(item.get("kind") or "").strip().lower() == "prop" else "character"
        ideas.append(
            NewCharacterIdea(
                name=name[:60],
                # Props have no cast role.
                role="" if kind == "prop" else _role(item.get("role")),
                description=str(item.get("description") or "").strip()[:400],
                kind=kind,
            )
        )
    prop_count = 0
    for item in data.get("props") or []:
        if not isinstance(item, dict) or prop_count >= MAX_PROPS:
            continue
        name = str(item.get("name") or "").strip()
        if not name or name.lower() in taken:
            continue
        taken.add(name.lower())
        prop_count += 1
        ideas.append(
            NewCharacterIdea(
                name=name[:60],
                role="",
                description=str(item.get("description") or "").strip()[:400],
                kind="prop",
            )
        )
    known_places = {p.name.strip().lower() for p in (places or [])} | {
        p.tag.lstrip("@").lower() for p in (places or []) if p.tag
    }
    new_places: list[NewPlaceIdea] = []
    for item in data.get("newPlaces") or []:
        if not isinstance(item, dict):
            continue
        pname = str(item.get("name") or "").strip()
        key = pname.lower()
        if not pname or key in known_places:
            continue
        known_places.add(key)
        new_places.append(
            NewPlaceIdea(
                name=pname[:60], description=str(item.get("description") or "").strip()[:400]
            )
        )
    return (
        matches[:MAX_MATCHES],
        ideas[: MAX_NEW_CHARACTERS + MAX_PROPS],
        new_places[:MAX_NEW_PLACES],
    )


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
        if not request.concept.strip() and not request.script_text.strip():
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

        parsed = parse_cast_suggestion(raw, request.candidates, request.cast_names, request.places)
        if parsed is None:
            return Err(
                ProviderFailure("The AI model returned an unreadable cast. Please try again.")
            )
        matches, ideas, new_places = parsed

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
                new_places=new_places,
                model_used=model,
                credits_used=credits,
            )
        )
