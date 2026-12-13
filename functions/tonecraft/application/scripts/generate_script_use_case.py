"""Generate song lyrics or a story script for a project.
Ported from legacy POST /api/projects/:id/generate-script.

Prompt construction + fence cleaning are pure functions (unit tested); the model
call lives behind TextGenerationPort.
"""
# ruff: noqa: E501 - prompt templates are ported verbatim; wrapping would change them

from __future__ import annotations

import re
from dataclasses import dataclass, field

from ...domain.entities.authenticated_user import AuthenticatedUser
from ...domain.entities.ledger import LedgerEntry
from ...domain.entities.script import ScriptDocType, ScriptResult
from ...domain.failures import ProviderFailure
from ...domain.formats.script_format import parse_script
from ...domain.formats.script_tagging import tag_cast_mentions
from ...domain.narration import parse_narration_mode, script_rules
from ...domain.ports import LedgerPort, TextGenerationPort
from ...domain.result import Err, Ok, Result
from ...domain.tags import make_tag
from ...infrastructure.ai.models import (
    agent_credits,
    select_agent_model,
    usd_for_credits,
)
from ..credits.budget_guard import BudgetGuard
from ..ratelimit.rate_limit_guard import RateLimitGuard

_DEFAULT_CAST = "Luna (Lead Character), Milo (Action Performer)"
_FENCE_START = re.compile(r"^```[a-z]*\n?", re.IGNORECASE)
_FENCE_END = re.compile(r"\n?```$", re.IGNORECASE)


@dataclass(frozen=True)
class CastMember:
    name: str
    role: str
    style_dna: str = ""
    tag: str = ""  # '@Mimi'; derived from the name when absent

    @property
    def handle(self) -> str:
        return self.tag or make_tag(self.name)


@dataclass(frozen=True)
class LocationInfo:
    """A reusable place ('@LivingRoom') the script may be set in."""

    name: str
    description: str = ""
    tag: str = ""

    @property
    def handle(self) -> str:
        return self.tag or make_tag(self.name)


@dataclass(frozen=True)
class GenerateScriptRequest:
    doc_type: ScriptDocType
    title: str
    concept: str
    visual_style: str
    target_age: str
    vocal_mode: str = "mixed"
    narration_mode: str = "mixed"
    agent_model: str | None = None
    user_notes: str | None = None
    # When set (story re-ideation), the model revises this script instead of
    # writing a new one, applying `user_notes` as the requested changes.
    current_script: str | None = None
    cast: list[CastMember] = field(default_factory=list)
    project_id: str | None = None
    locations: list[LocationInfo] = field(default_factory=list)


def build_cast_list_text(cast: list[CastMember]) -> str:
    if not cast:
        return _DEFAULT_CAST
    return "\n- ".join(f"{c.handle} = {c.name} ({c.role}: {c.style_dna[:120]})" for c in cast)


def build_locations_text(locations: list[LocationInfo]) -> str:
    """Prompt block listing the usable '@Location' tags ('' when there are none)."""
    if not locations:
        return ""
    lines = "\n- ".join(f"{loc.handle} = {loc.name}: {loc.description[:160]}" for loc in locations)
    return (
        "- Locations (reuse these; tag them as @Tag):\n- " + lines + "\n"
        "- Tagging: refer to cast as @Tag and places as @Tag in Characters, Location, "
        "Dialogue and Action. Never invent a tag that is not listed above.\n"
    )


def clean_script_text(raw: str) -> str:
    text = raw.strip()
    text = _FENCE_START.sub("", text)
    text = _FENCE_END.sub("", text)
    return text.strip()


def build_script_prompt(request: GenerateScriptRequest) -> str:
    cast_list = build_cast_list_text(request.cast)
    # The Cast header uses '@Tags' too: the parser treats '@Mimi' and 'Mimi' as one.
    cast_names = ", ".join(c.handle for c in request.cast) if request.cast else "@Luna, @Milo"
    notes = (
        f"- Creator Notes / Theme: {request.user_notes.strip()}"
        if request.user_notes and request.user_notes.strip()
        else ""
    )

    current = (request.current_script or "").strip()
    revision = (
        "REVISION MODE: Below is the CURRENT script. Revise it - keep what works, "
        "apply the creator's requested changes"
        + (" (see Creator Notes above)" if notes else "")
        + ", and return the COMPLETE revised script in the same format.\n"
        f"CURRENT SCRIPT:\n{current}\n"
        if current
        else ""
    )

    if request.doc_type is ScriptDocType.storyscript:
        return f"""You are a children's storybook writer for ToneCraft.
Write a warm, engaging Story Script in the EXACT ToneCraft Script Format (TCS v1) shown below.

PROJECT DETAILS:
- Title: {request.title or "Untitled Story"}
- Visual Style: {request.visual_style or "3D Stop-Motion Felt Storybook"}
- Target Age: {request.target_age or "Toddlers 2-5 yrs"}
- Story Concept: {request.concept or "Cozy animated storybook adventure"}
- Cast Characters:
- {cast_list}
{notes}
{build_locations_text(request.locations)}
REQUIRED OUTPUT FORMAT (plain text only - NO markdown code fences):
Type: storyscript
Version: 1
Title: {request.title or "Cozy Story"}
Language: en
Style: Warm cozy storybook narration, expressive friendly pacing
Cast: {cast_names}

[Scene 1: Short Scene Title]
Duration: 10
Mood: calm, wondering
Setting: Where and when the scene takes place
Location: @LocationTag (optional; only when Locations are listed above)
Characters: @Name1, @Name2
Camera: slow push-in, eye level
Audio: soft ukulele, crickets
Dialogue:
Narrator: One or two short narration sentences.
@Name1: "A short line of spoken dialogue."
Action:
@Name1: concrete visual action [0-4]
@Name2: concrete visual action [4-10]

{revision}
Rules:
- Start with "Type: storyscript" then "Version: 1" on the first lines.
- Write 4 to 8 sequential scenes numbered Scene 1, Scene 2, ... with no gaps.
- Every scene MUST have Duration (whole seconds, 4 to 12), Mood, Characters, Camera and at least one Dialogue or Action line.
- TAGGING (required): refer to every cast member ONLY by their exact @Tag from "Cast Characters" above - in the Cast header, every Characters line, the speaker of every Dialogue line, the subject of every Action line, and whenever you mention them inside Setting or Action text. Never use a bare name for a cast member. Do NOT put "@" inside the spoken words of a Dialogue line (spoken words are plain text). "Narrator" is not a tag.
- Only use characters from the Cast. Every Dialogue speaker must be in that scene's Characters line, or be "Narrator".
- Action lines name a character from that scene's Characters; the optional [start-end] range is in seconds from scene start and must fit inside Duration.
- Keep dialogue concise and natural for voice-over and lip sync.
{script_rules(parse_narration_mode(request.narration_mode))}"""

    return f"""You are a children's nursery rhyme lyricist for ToneCraft.
Write catchy, rhythmic, duration-free Song Lyrics in the EXACT format shown below. Do NOT include any timestamps or second durations.

PROJECT DETAILS:
- Title: {request.title or "Untitled Nursery Rhyme"}
- Visual Style: {request.visual_style or "3D Stop-Motion Felt Storybook"}
- Target Age: {request.target_age or "Toddlers 2-5 yrs"}
- Vocal Mode: {request.vocal_mode} (if offscreen_singer, set "Singer: Off-Screen" on every section)
- Story Concept: {request.concept or "Cozy musical nursery rhyme adventure"}
- Cast Characters:
- {cast_list}
{notes}

{revision}
REQUIRED OUTPUT FORMAT (plain text only - NO markdown code fences, NO durations/timestamps):
Type: lyric
Title: {request.title or "Nursery Rhyme"}
Style: Cheerful toddler nursery rhyme, warm acoustic xylophone, soft ukulele & gentle rhythm

[Opening Music]
Characters: @Name1, @Name2
Singer: Off-Screen
Action: Welcoming visual moment while opening melody plays.

[Hook]
Characters: @Name1, @Name2
Singer: Off-Screen
Lyrics:
Two catchy rhyming lines for kids to sing along!
Action: Joyful physical action matching the lyrics.

Rules:
- Start with "Type: lyric" on line 1.
- Write 4 to 6 musical sections ([Opening Music], [Hook], [Verse 1], [Chorus], [Outro]).
- Do NOT include timestamps or durations anywhere.
- Always list Characters present and Singer (Off-Screen or a cast character).
- TAGGING (required): refer to cast members ONLY by their exact @Tag from "Cast Characters" above (Characters line, Singer line, and Action text). Do NOT put "@" inside the sung Lyrics lines."""


class GenerateScriptUseCase:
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
        self, request: GenerateScriptRequest, user: AuthenticatedUser
    ) -> Result[ScriptResult]:
        model = select_agent_model(request.agent_model)
        prompt = build_script_prompt(request)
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
            raw = self._text_gen.generate(prompt, model)
        except Exception:  # noqa: BLE001 - map provider error to domain failure
            return Err(ProviderFailure("Script generation failed. Please try again."))

        script_text = clean_script_text(raw)
        if not script_text:
            return Err(ProviderFailure("The AI model returned an empty script."))
        # Guarantee '@Tag' references for the cast even when the model used bare names.
        script_text = tag_cast_mentions(script_text, [(c.name, c.handle) for c in request.cast])

        is_story = request.doc_type is ScriptDocType.storyscript
        # Generated stories must satisfy TCS v1; surface (don't hide) any
        # problems so the creator can fix them in the editor before scenes.
        issues: list[str] = []
        if is_story:
            known = tuple(n for c in request.cast for n in (c.name, c.handle)) or None
            known_locs = (
                tuple(loc.handle for loc in request.locations) if request.locations else None
            )
            issues = [str(i) for i in parse_script(script_text, known, known_locs).issues]
        self._ledger.append(
            LedgerEntry(
                owner_id=user.uid,
                project_id=request.project_id or "project",
                project_title=request.title or "ToneCraft Project",
                action=f"AI Generated {'Story Script' if is_story else 'Song Lyrics'}",
                model=model,
                credits=credits,
                estimated_usd=usd_for_credits(credits),
            )
        )

        return Ok(
            ScriptResult(
                script_text=script_text,
                doc_type=request.doc_type,
                model_used=model,
                credits_used=credits,
                issues=issues,
            )
        )
