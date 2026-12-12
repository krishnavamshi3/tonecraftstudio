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
from ...domain.ports import LedgerPort, TextGenerationPort
from ...domain.result import Err, Ok, Result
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


@dataclass(frozen=True)
class GenerateScriptRequest:
    doc_type: ScriptDocType
    title: str
    concept: str
    visual_style: str
    target_age: str
    vocal_mode: str = "mixed"
    agent_model: str | None = None
    user_notes: str | None = None
    cast: list[CastMember] = field(default_factory=list)
    project_id: str | None = None


def build_cast_list_text(cast: list[CastMember]) -> str:
    if not cast:
        return _DEFAULT_CAST
    return "\n- ".join(
        f"{c.name} ({c.role}: {c.style_dna[:120]})" for c in cast
    )


def clean_script_text(raw: str) -> str:
    text = raw.strip()
    text = _FENCE_START.sub("", text)
    text = _FENCE_END.sub("", text)
    return text.strip()


def build_script_prompt(request: GenerateScriptRequest) -> str:
    cast_list = build_cast_list_text(request.cast)
    notes = (
        f"- Creator Notes / Theme: {request.user_notes.strip()}"
        if request.user_notes and request.user_notes.strip()
        else ""
    )

    if request.doc_type is ScriptDocType.storyscript:
        return f"""You are a children's storybook writer for ToneCraft.
Write a warm, engaging, duration-free Story Script in the EXACT format shown below. Do NOT include any timestamps or second durations.

PROJECT DETAILS:
- Title: {request.title or 'Untitled Story'}
- Visual Style: {request.visual_style or '3D Stop-Motion Felt Storybook'}
- Target Age: {request.target_age or 'Toddlers 2-5 yrs'}
- Story Concept: {request.concept or 'Cozy animated storybook adventure'}
- Cast Characters:
- {cast_list}
{notes}

REQUIRED OUTPUT FORMAT (plain text only - NO markdown code fences, NO durations/timestamps):
Type: storyscript
Title: {request.title or 'Cozy Story'}
Style: Warm cozy storybook narration, expressive friendly pacing

[Scene 1: Short Scene Title]
Characters: Name1, Name2
Speaker: Narrator
Dialogue:
1 to 2 short, vivid spoken narration or character dialogue sentences.
Action: Concrete visual staging of what happens on screen.

Rules:
- Start with "Type: storyscript" on line 1.
- Write 4 to 6 sequential story scenes.
- Do NOT include timestamps or durations anywhere.
- Always list Characters present and Speaker (Narrator or a specific character name from the cast).
- Keep Dialogue concise, natural for voice-over narration, and toddler-friendly."""

    return f"""You are a children's nursery rhyme lyricist for ToneCraft.
Write catchy, rhythmic, duration-free Song Lyrics in the EXACT format shown below. Do NOT include any timestamps or second durations.

PROJECT DETAILS:
- Title: {request.title or 'Untitled Nursery Rhyme'}
- Visual Style: {request.visual_style or '3D Stop-Motion Felt Storybook'}
- Target Age: {request.target_age or 'Toddlers 2-5 yrs'}
- Vocal Mode: {request.vocal_mode} (if offscreen_singer, set "Singer: Off-Screen" on every section)
- Story Concept: {request.concept or 'Cozy musical nursery rhyme adventure'}
- Cast Characters:
- {cast_list}
{notes}

REQUIRED OUTPUT FORMAT (plain text only - NO markdown code fences, NO durations/timestamps):
Type: lyric
Title: {request.title or 'Nursery Rhyme'}
Style: Cheerful toddler nursery rhyme, warm acoustic xylophone, soft ukulele & gentle rhythm

[Opening Music]
Characters: Name1, Name2
Singer: Off-Screen
Action: Welcoming visual moment while opening melody plays.

[Hook]
Characters: Name1, Name2
Singer: Off-Screen
Lyrics:
Two catchy rhyming lines for kids to sing along!
Action: Joyful physical action matching the lyrics.

Rules:
- Start with "Type: lyric" on line 1.
- Write 4 to 6 musical sections ([Opening Music], [Hook], [Verse 1], [Chorus], [Outro]).
- Do NOT include timestamps or durations anywhere.
- Always list Characters present and Singer (Off-Screen or a cast character name)."""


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
            denied = self._rate_limiter.check_and_reserve(
                owner_id=user.uid, model=model
            )
            if denied is not None:
                return Err(denied)

        try:
            raw = self._text_gen.generate(prompt, model)
        except Exception:  # noqa: BLE001 - map provider error to domain failure
            return Err(ProviderFailure("Script generation failed. Please try again."))

        script_text = clean_script_text(raw)
        if not script_text:
            return Err(ProviderFailure("The AI model returned an empty script."))

        is_story = request.doc_type is ScriptDocType.storyscript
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
            )
        )
