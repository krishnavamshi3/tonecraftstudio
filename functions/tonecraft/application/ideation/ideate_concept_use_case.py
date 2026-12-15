"""Ideate a whole concept in one call: the creator's rough idea, target length,
format and audio in; one reviewable package out.

The package is: a refined concept, the project's look & continuity bible (the
one-line `Look:` that later reaches every frame and clip prompt), a short
scene-by-scene outline (camera, mood, audio, enter/exit continuity), and the
cast + places the story needs (same shapes as `suggest_cast`). Nothing is
saved; the creator edits it and the client stores what they accept.

Prompt building and reply parsing are pure functions; the model call lives
behind TextGenerationPort.
"""
# ruff: noqa: E501 - the prompt template reads better unwrapped

from __future__ import annotations

import json
import logging
from dataclasses import dataclass, field
from typing import Any

from ...domain.entities.authenticated_user import AuthenticatedUser
from ...domain.entities.cast_suggestion import CastSuggestionResult
from ...domain.entities.ledger import LedgerEntry
from ...domain.failures import ProviderFailure, ValidationFailure
from ...domain.formats.script_format import MAX_LOOK_CHARS
from ...domain.narration import parse_narration_mode, script_rules
from ...domain.ports import LedgerPort, TextGenerationPort
from ...domain.result import Err, Ok, Result
from ...infrastructure.ai.models import (
    IDEATION_MODEL,
    agent_credits,
    usd_for_credits,
)
from ..cast.suggest_cast_use_case import (
    CandidateCharacter,
    KnownPlace,
    clean_json_text,
    parse_cast_suggestion,
)
from ..credits.budget_guard import BudgetGuard
from ..ratelimit.rate_limit_guard import RateLimitGuard

MAX_OUTLINE_SCENES = 14
MIN_TARGET_SEC = 20
MAX_TARGET_SEC = 120
_AVG_SCENE_SEC = 8
MAX_OUTLINE_CHARS = 1900  # stored in agentMemory.storyArcSummary (rules cap 2000)


@dataclass(frozen=True)
class IdeateRequest:
    title: str
    idea: str
    target_age: str = ""
    visual_style: str = ""
    target_duration_sec: int | None = None
    # What the creator wants to hear: "soft lullaby, rain", "narrator + ukulele", ...
    audio_notes: str = ""
    narration_mode: str | None = None
    candidates: list[CandidateCharacter] = field(default_factory=list)
    cast_names: list[str] = field(default_factory=list)
    places: list[KnownPlace] = field(default_factory=list)
    agent_model: str | None = None
    project_id: str | None = None


@dataclass(frozen=True)
class OutlineScene:
    title: str
    summary: str
    mood: str = ""
    camera: str = ""
    audio: str = ""
    enter: str = ""
    exit: str = ""
    duration_sec: int | None = None


@dataclass(frozen=True)
class IdeationResult:
    concept: str
    look: str
    outline: list[OutlineScene]
    cast: CastSuggestionResult
    model_used: str
    credits_used: int

    def outline_text(self) -> str:
        return outline_to_text(self.outline)

    def to_contract(self) -> dict[str, object]:
        out = self.cast.to_contract()
        out.update(
            {
                "concept": self.concept,
                "look": self.look,
                "outline": [
                    {
                        "title": s.title,
                        "summary": s.summary,
                        "mood": s.mood,
                        "camera": s.camera,
                        "audio": s.audio,
                        "enter": s.enter,
                        "exit": s.exit,
                        **({"durationSec": s.duration_sec} if s.duration_sec else {}),
                    }
                    for s in self.outline
                ],
                "outlineText": self.outline_text(),
            }
        )
        return out


def outline_to_text(outline: list[OutlineScene]) -> str:
    """The outline as compact numbered lines (what the script step is told to follow)."""
    lines: list[str] = []
    for i, s in enumerate(outline, 1):
        bits = [f"{i}. {s.title}: {s.summary}"]
        if s.duration_sec:
            bits.append(f"({s.duration_sec}s)")
        extras = [
            f"mood {s.mood}" if s.mood else "",
            f"camera {s.camera}" if s.camera else "",
            f"audio {s.audio}" if s.audio else "",
            f"starts: {s.enter}" if s.enter else "",
            f"ends: {s.exit}" if s.exit else "",
        ]
        extra = "; ".join(e for e in extras if e)
        lines.append(" ".join(bits) + (f" [{extra}]" if extra else ""))
    return "\n".join(lines)[:MAX_OUTLINE_CHARS]


def _scene_count(target_sec: int | None) -> str:
    if not target_sec:
        return "4 to 8 scenes"
    target = max(MIN_TARGET_SEC, min(MAX_TARGET_SEC, target_sec))
    count = max(3, round(target / _AVG_SCENE_SEC))
    return f"exactly {count} scenes whose durations add up to about {target} seconds"


def build_ideation_prompt(request: IdeateRequest) -> str:
    candidates = request.candidates[:60]
    listed = (
        "\n".join(
            f'- id="{c.id}" | {c.name}'
            + (f" ({c.tag})" if c.tag else "")
            + (f": {c.style_dna[:160]}" if c.style_dna else "")
            for c in candidates
        )
        if candidates
        else "(none - the creator has no unused global characters)"
    )
    in_cast = ", ".join(n for n in request.cast_names if n.strip())
    cast_block = f"\nALREADY IN THE CAST (never suggest these again): {in_cast}\n" if in_cast else ""
    places = request.places[:40]
    places_block = (
        "\nEXISTING PLACES (never suggest these again):\n"
        + "\n".join(f"- {p.name}" + (f": {p.description[:100]}" if p.description else "") for p in places)
        + "\n"
        if places
        else ""
    )
    audio = request.audio_notes.strip() or "(creator gave no audio wishes - suggest fitting sound)"
    narration = script_rules(parse_narration_mode(request.narration_mode))
    return f"""You are the creative director of ToneCraft, a children's animated video studio.
The creator gives you a rough idea. Develop it into ONE complete, consistent production package, the way a film director would brief a team before shooting: concept, visual bible, scene outline, cast and places.

PROJECT:
- Title: {request.title or "Untitled"}
- Target Age: {request.target_age or "Toddlers 2-5 yrs"}
- Visual Style: {request.visual_style or "3D Stop-Motion Felt Storybook"}
- Length: {_scene_count(request.target_duration_sec)}
- Audio wishes: {audio}
- Creator's idea: {request.idea.strip()}
{cast_block}{places_block}
EXISTING CHARACTERS (the creator's Global Characters, not yet in this project):
{listed}

NARRATION RULES the later script must obey (shape the outline so it fits them):
{narration}

Return ONLY a JSON object (no markdown, no commentary) with this exact shape:
{{
  "concept": "<2-4 sentences: the refined story, its heart and its ending>",
  "look": "<ONE line, under 900 characters: the visual bible for the WHOLE film - colour palette, key light sources and time-of-day light, the main set and its recurring props, render finish matching the Visual Style, and 1-2 continuity rules (outfits, positions that never change)>",
  "outline": [{{"title": "<short>", "summary": "<1-2 sentences: what happens>", "durationSec": <whole seconds 4-12>, "mood": "<2-3 words>", "camera": "<one deliberate move that matches the framing, e.g. locked-off overhead, slow push-in at eye level>", "audio": "<sound effects / music for this scene>", "enter": "<where each character is in the first frame>", "exit": "<a DISTINCT closing state that shows what changed and leads into the next scene>"}}],
  "matches": [{{"characterId": "<id from the list above>", "role": "<role>", "reason": "<one short sentence>"}}],
  "newCharacters": [{{"name": "<name>", "role": "<role>", "description": "<1-2 sentences: exact look - species, colours, outfit>"}}],
  "props": [{{"name": "<object>", "description": "<1-2 sentences: colour, shape, size, material>"}}],
  "newPlaces": [{{"name": "<place>", "description": "<1-2 sentences: layout, colours, key furniture/props, lighting>"}}]
}}

Rules:
- The outline has {_scene_count(request.target_duration_sec)}; scene N's "enter" must continue from scene N-1's "exit". Vary the camera between neighbouring scenes unless a continuous shot is intended.
- The "look" must agree with every scene (a night story is lit at night). Be specific: name colours, lights and props, never just "cozy".
- Only match an existing character when it genuinely fits; use their exact id. Never invent ids. Keep the cast small (usually 1 to 4), exactly one "Lead Character" when the story has a hero.
- "role" is one of: Lead Character, Action Performer, Lead Singer, Co-Star, Narrator, Sidekick. Props have no role.
- "newCharacters" are people/creatures only; recurring objects go in "props"; recurring settings in "newPlaces" (at most 4)."""


def _s(value: Any, limit: int) -> str:
    return " ".join(str(value or "").split())[:limit]


def parse_ideation(
    raw: str,
    request: IdeateRequest,
) -> tuple[str, str, list[OutlineScene], tuple] | None:
    """Parse the reply into (concept, look, outline, cast parts). None when unreadable
    or when the essentials (concept, look, at least one scene) are missing."""
    try:
        data = json.loads(clean_json_text(raw))
    except (ValueError, TypeError):
        return None
    if not isinstance(data, dict):
        return None
    concept = _s(data.get("concept"), 1200)
    look = _s(data.get("look"), MAX_LOOK_CHARS)
    outline: list[OutlineScene] = []
    for item in data.get("outline") or []:
        if not isinstance(item, dict):
            continue
        title = _s(item.get("title"), 80)
        summary = _s(item.get("summary"), 300)
        if not title or not summary:
            continue
        dur = item.get("durationSec")
        outline.append(
            OutlineScene(
                title=title,
                summary=summary,
                mood=_s(item.get("mood"), 60),
                camera=_s(item.get("camera"), 120),
                audio=_s(item.get("audio"), 120),
                enter=_s(item.get("enter"), 200),
                exit=_s(item.get("exit"), 200),
                duration_sec=int(dur) if isinstance(dur, (int, float)) and 1 <= dur <= 15 else None,
            )
        )
    if not concept or not look or not outline:
        return None
    cast = parse_cast_suggestion(raw, request.candidates, request.cast_names, request.places)
    if cast is None:
        return None
    return concept, look, outline[:MAX_OUTLINE_SCENES], cast

_log = logging.getLogger(__name__)


class IdeateConceptUseCase:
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

    def execute(self, request: IdeateRequest, user: AuthenticatedUser) -> Result[IdeationResult]:
        if not request.idea.strip():
            return Err(ValidationFailure("Describe your idea first."))

        model = IDEATION_MODEL
        credits = agent_credits(model, "batch")

        if self._budget is not None:
            denied = self._budget.check(
                owner_id=user.uid, project_id=request.project_id, planned_credits=credits
            )
            if denied is not None:
                return Err(denied)
        if self._rate_limiter is not None:
            denied = self._rate_limiter.check_and_reserve(owner_id=user.uid, model=model)
            if denied is not None:
                return Err(denied)

        try:
            raw = self._text_gen.generate(build_ideation_prompt(request), model)
        except Exception:  # noqa: BLE001 - map provider error to domain failure
            _log.exception("Ideation provider call failed (model=%s)", model)
            return Err(ProviderFailure("Ideation failed. Please try again."))

        parsed = parse_ideation(raw, request)
        if parsed is None:
            return Err(
                ProviderFailure("The AI model returned an unreadable concept. Please try again.")
            )
        concept, look, outline, (matches, ideas, new_places) = parsed

        self._ledger.append(
            LedgerEntry(
                owner_id=user.uid,
                project_id=request.project_id or "project",
                project_title=request.title or "ToneCraft Project",
                action="AI Concept Ideation",
                model=model,
                credits=credits,
                estimated_usd=usd_for_credits(credits),
            )
        )
        return Ok(
            IdeationResult(
                concept=concept,
                look=look,
                outline=outline,
                cast=CastSuggestionResult(
                    matches=matches,
                    new_characters=ideas,
                    new_places=new_places,
                    model_used=model,
                    credits_used=credits,
                ),
                model_used=model,
                credits_used=credits,
            )
        )
