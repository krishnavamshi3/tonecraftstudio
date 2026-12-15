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
    # Wanted running time (seconds). Sets how many scenes the script has; when
    # unset the model writes 4-8 scenes.
    target_duration_sec: int | None = None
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


MIN_TARGET_SEC = 20
MAX_TARGET_SEC = 120
_AVG_SCENE_SEC = 8


def scene_count_rule(target_sec: int | None) -> str:
    """Prompt line fixing the scene count (and so the running time)."""
    if not target_sec:
        return "- Write 4 to 8 sequential scenes numbered Scene 1, Scene 2, ... with no gaps."
    target = max(MIN_TARGET_SEC, min(MAX_TARGET_SEC, target_sec))
    count = max(3, round(target / _AVG_SCENE_SEC))
    return (
        f"- TARGET LENGTH: about {target} seconds in total. Write exactly {count} sequential "
        f"scenes numbered Scene 1, Scene 2, ... with no gaps, whose Durations add up to "
        f"{target} seconds (give or take 3)."
    )


BEAT_RULES = """- BEAT SCRIPT (this becomes animation, so write it like a shot list):
  - Action lines are timed beats. Per scene the [start-end] ranges must run back to back from 0 to the scene Duration with no gaps; each beat is ONE concrete physical movement (who moves, which body part, where to, how), 2-4 seconds long. Never write vague beats like "has fun" or "feels happy".
  - Every scene has Enter, Exit and Transition. Enter = where each character is, how they stand and what their face shows in the first frame. Exit = the same for the last frame. Scene N's Enter MUST continue from scene N-1's Exit (same positions, props and clothing) so the motion carries across the cut. Scene 1's Enter sets the starting pose.
  - Transition says how this scene hands over to the NEXT one and is exactly one of: continuous (the same motion carries straight on, same place), match-cut (a shape or movement in the last frame is repeated in the next first frame), crossfade (time or place passes gently), cut (a clear change of place). Prefer continuous or match-cut. The last scene's Transition is cut.
  - Setting is a mini art-direction brief, 2-3 sentences: the place and time of day; the key light sources and their colours (e.g. "dim warm amber lamp, soft blue moonlight through the window"); a colour palette (e.g. "pastel pink and mint"); and 3-4 specific props or set details that are visible. Never write just "a cozy bedroom at night".
  - Framing and camera must agree: if Setting or an Action fixes a framing (overhead / bird's-eye, wide, close-up), the Camera line uses that same framing and never contradicts it (a fixed overhead shot is "locked-off overhead", not "push-in"). Say whether the camera holds or moves.
  - Exit is a distinct closing state, not a copy of the last Action beat: show what changed during the scene (e.g. the child's eyes now closed), and set up the Transition into the next scene.
  - Camera is one deliberate move per scene (e.g. "slow push-in on @Mimi, eye level" or "low-angle tilt up as @Mimi jumps"), and should differ from the neighbouring scenes.
  - Every Dialogue line starts with a delivery cue in brackets telling the voice how to say it: (emotion, pace), e.g. (warm, slow) or (excited, quick). Keep spoken text short enough to say within the scene: about 2 words per second."""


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
Look: One line (under 900 characters) that is the visual bible for the WHOLE film: colour palette, key light sources and time-of-day light, the main set and its recurring props, render finish (e.g. premium 3D animated family-film, soft cinematic lighting, delicate fabric textures) and 1-2 continuity rules (outfits, positions that never change).
Cast: {cast_names}

[Scene 1: Short Scene Title]
Duration: 10
Mood: calm, wondering
Setting: Where and when the scene takes place
Location: @LocationTag (optional; only when Locations are listed above)
Characters: @Name1, @Name2
Camera: slow push-in on @Name1, eye level
Audio: soft ukulele, crickets
Enter: @Name1 stands at the gate, smiling, hands behind back; @Name2 asleep in the grass
Exit: @Name1 kneels beside @Name2, hand on its back; @Name2 stirring
Transition: continuous
Dialogue:
Narrator: (warm, slow) One or two short narration sentences.
@Name1: (whispering, curious) "A short line of spoken dialogue."
Action:
@Name1: walks three steps along the path toward @Name2, looking down [0-4]
@Name2: lifts its head and blinks [4-7]
@Name1: kneels and rests a hand on @Name2's back [7-10]

{revision}
Rules:
- Start with "Type: storyscript" then "Version: 1" on the first lines. The Look line is required and every scene's Setting must stay consistent with it.
{scene_count_rule(request.target_duration_sec)}
- Every scene MUST have Duration (whole seconds, 4 to 12), Mood, Characters, Camera, Enter, Exit, Transition and at least one Dialogue or Action line.
- TAGGING (required): refer to every cast member ONLY by their exact @Tag from "Cast Characters" above - in the Cast header, every Characters line, the speaker of every Dialogue line, the subject of every Action line, and whenever you mention them inside Setting or Action text. Never use a bare name for a cast member. Do NOT put "@" inside the spoken words of a Dialogue line (spoken words are plain text). "Narrator" is not a tag.
- Only use characters from the Cast. Every Dialogue speaker must be in that scene's Characters line, or be "Narrator".
- Action lines name a character from that scene's Characters; the optional [start-end] range is in seconds from scene start and must fit inside Duration.
- Keep dialogue concise and natural for voice-over and lip sync.
{BEAT_RULES}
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
