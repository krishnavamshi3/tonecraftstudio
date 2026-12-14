"""ToneCraft Script Format (TCS v1, story scripts) — see docs/FORMATS.md.

    Type: storyscript
    Version: 1
    Title: The Sleepy Moon
    Language: en
    Style: Warm cozy storybook narration
    Look: optional one line - palette, light, set and continuity rules for every scene
    Cast: Luna, Milo, Narrator

    [Scene 1: Moonrise]
    Duration: 12
    Mood: calm, wondering
    Setting: A hilltop meadow at dusk
    Characters: Luna, Milo
    Camera: slow push-in, eye level
    Audio: soft ukulele, crickets
    Dialogue:
    Narrator: The moon yawned over the hill.
    Luna: "Good night, moon!"
    Action:
    Luna: waves up at the moon [0-4]
    Milo: curls up in the grass [4-12]

Every scene must declare Duration, Mood, Characters, Camera and at least one
Dialogue or Action line, so each can drive video + audio generation with lip
sync. Action ranges are seconds relative to the scene start. Pure functions.
"""

from __future__ import annotations

import re
from dataclasses import dataclass

from ..tags import normalize_tag, unresolved_tags
from .transcript_format import FormatIssue

MAX_LOOK_CHARS = 1200  # the project's worldBible is capped at 2000 by firestore.rules


TCS_VERSION = 1
NARRATOR = "narrator"
MAX_SCENE_SEC = 15.0  # a fresh video clip is at most 15s
_SCENE = re.compile(r"^\[\s*Scene\s+(\d+)\s*:\s*(.+?)\s*\]$", re.IGNORECASE)
_RANGE = re.compile(r"\[\s*(\d+(?:\.\d+)?)\s*-\s*(\d+(?:\.\d+)?)\s*\]\s*$")
_FIELDS = {
    "duration",
    "mood",
    "setting",
    "location",
    "characters",
    "camera",
    "audio",
    "enter",
    "exit",
    "transition",
}
# How a scene hands over to the NEXT one. Blank = unspecified (assembly decides).
TRANSITIONS = ("cut", "crossfade", "match-cut", "continuous")
_DELIVERY = re.compile(r"^\(([^()]{1,80})\)\s*(.*)$", re.DOTALL)


@dataclass(frozen=True)
class DialogueLine:
    speaker: str
    text: str
    delivery: str = ""  # emotion/pace cue from a leading "(warm, hushed)"; '' when absent


@dataclass(frozen=True)
class ActionLine:
    character: str
    action: str
    start_sec: float | None = None
    end_sec: float | None = None


@dataclass(frozen=True)
class TcsScene:
    number: int
    title: str
    duration_sec: float
    mood: str
    setting: str
    characters: tuple[str, ...]
    camera: str
    audio: str
    dialogue: tuple[DialogueLine, ...]
    actions: tuple[ActionLine, ...]
    location: str = ""  # '@LivingRoom' tag (optional); validated against known locations
    enter: str = ""  # opening pose/state; continues the previous scene's `exit`
    exit: str = ""  # closing pose/state the next scene must pick up from
    transition: str = ""  # hand-off INTO the next scene (one of TRANSITIONS, or '')


@dataclass(frozen=True)
class TcsDocument:
    title: str
    language: str
    style: str
    cast: tuple[str, ...]
    scenes: tuple[TcsScene, ...]
    look: str = ""  # optional one-line look & continuity bible (Look: header)

    @property
    def total_duration_sec(self) -> float:
        return sum(s.duration_sec for s in self.scenes)


@dataclass(frozen=True)
class TcsParseResult:
    document: TcsDocument | None
    issues: tuple[FormatIssue, ...]

    @property
    def ok(self) -> bool:
        return self.document is not None and not self.issues


def _names(value: str) -> tuple[str, ...]:
    # '@Mimi' and 'Mimi' are the same character: the bare name is canonical.
    return tuple(n.strip().lstrip("@").strip() for n in value.split(",") if n.strip().lstrip("@"))


def _who(value: str) -> str:
    return value.strip().lstrip("@").strip()


def parse_script(
    text: str,
    known_characters: tuple[str, ...] | None = None,
    known_locations: tuple[str, ...] | None = None,
) -> TcsParseResult:
    """Parse + validate. `known_characters` (project + global cast, names or
    '@Tags') is checked when given; otherwise the script's own `Cast:` header is
    the roster. `known_locations` (project + global) validates `Location:` and
    inline '@Tag' mentions when given."""
    issues: list[FormatIssue] = []
    header: dict[str, str] = {}
    header_line: dict[str, int] = {}
    raw_scenes: list[dict] = []
    cur: dict | None = None
    block: str | None = None

    for no, raw in enumerate(text.replace("\r\n", "\n").split("\n"), start=1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        sm = _SCENE.match(line)
        if sm:
            cur = {
                "no": no,
                "number": int(sm[1]),
                "title": sm[2],
                "dialogue": [],
                "action": [],
                "f": {},
                "fl": {},
            }
            raw_scenes.append(cur)
            block = None
            continue
        if line.startswith("["):
            issues.append(FormatIssue(no, "Bad scene header; expected [Scene N: Title]"))
            cur, block = None, None
            continue
        key, sep, value = line.partition(":")
        key_l = key.strip().lower()
        if cur is None:
            if not sep:
                issues.append(FormatIssue(no, f"Unexpected line: '{line[:40]}'"))
            else:
                header[key_l] = value.strip()
                header_line[key_l] = no
            continue
        if sep and key_l in ("dialogue", "action") and not value.strip():
            block = key_l
            continue
        if sep and key_l in _FIELDS:
            cur["f"][key_l] = value.strip()
            cur["fl"][key_l] = no
            block = None
            continue
        if block and sep:
            cur[block].append((no, key.strip(), value.strip()))
            continue
        issues.append(FormatIssue(no, f"Unexpected line in scene {cur['number']}: '{line[:40]}'"))

    if header.get("type", "").lower() != "storyscript":
        issues.append(
            FormatIssue(header_line.get("type", 1), "First field must be 'Type: storyscript'")
        )
    if header.get("version") != str(TCS_VERSION):
        issues.append(
            FormatIssue(header_line.get("version", 1), f"'Version: {TCS_VERSION}' is required")
        )
    if not header.get("title"):
        issues.append(FormatIssue(header_line.get("title", 1), "'Title:' is required"))
    if not raw_scenes:
        issues.append(FormatIssue(0, "At least one [Scene N: Title] is required"))

    cast = _names(header.get("cast", ""))
    roster = {c.lower() for c in (known_characters if known_characters is not None else cast)}
    roster.add(NARRATOR)
    roster = {normalize_tag(r) for r in roster}
    loc_roster = {normalize_tag(x) for x in (known_locations or ())}
    # Inline @Tag mentions are only checkable when the caller supplied the libraries.
    tag_roster = roster | loc_roster if known_locations is not None else None
    scenes: list[TcsScene] = []
    for i, rs in enumerate(raw_scenes, start=1):
        f, fl, n = rs["f"], rs["fl"], rs["number"]
        if n != i:
            issues.append(
                FormatIssue(rs["no"], f"Scenes must be numbered in order: expected {i}, found {n}")
            )
        dur = 0.0
        try:
            dur = float(f["duration"].rstrip("sS"))
            if not 0 < dur <= MAX_SCENE_SEC:
                raise ValueError
        except (KeyError, ValueError):
            issues.append(
                FormatIssue(
                    fl.get("duration", rs["no"]),
                    f"Scene {n}: 'Duration:' must be 1–{MAX_SCENE_SEC:g} seconds",
                )
            )
        for req in ("mood", "camera"):
            if not f.get(req):
                issues.append(
                    FormatIssue(rs["no"], f"Scene {n}: '{req.capitalize()}:' is required")
                )
        chars = _names(f.get("characters", ""))
        if not chars:
            issues.append(FormatIssue(rs["no"], f"Scene {n}: 'Characters:' is required"))
        for c in chars:
            if c.lower() not in roster:
                issues.append(
                    FormatIssue(
                        fl.get("characters", rs["no"]), f"Scene {n}: unknown character '{c}'"
                    )
                )
        location = f.get("location", "").strip()
        if location and known_locations is not None:
            if normalize_tag(location) not in loc_roster:
                issues.append(
                    FormatIssue(
                        fl.get("location", rs["no"]),
                        f"Scene {n}: unknown location '{location}' — add it to the project "
                        "or global Locations, or fix the tag",
                    )
                )
        if tag_roster is not None:
            for key, text_value in (("setting", f.get("setting", "")),):
                for t in unresolved_tags(text_value, tag_roster):
                    issues.append(
                        FormatIssue(fl.get(key, rs["no"]), f"Scene {n}: unknown tag '{t}'")
                    )
        transition = f.get("transition", "").strip().lower()
        if transition and transition not in TRANSITIONS:
            issues.append(
                FormatIssue(
                    fl.get("transition", rs["no"]),
                    f"Scene {n}: 'Transition:' must be one of {', '.join(TRANSITIONS)}",
                )
            )
        present = {c.lower() for c in chars} | {NARRATOR}
        if not rs["dialogue"] and not rs["action"]:
            issues.append(
                FormatIssue(rs["no"], f"Scene {n}: needs at least one Dialogue or Action line")
            )
        dialogue = []
        for no, who, said in rs["dialogue"]:
            who = _who(who)
            if who.lower() not in present:
                issues.append(
                    FormatIssue(no, f"Scene {n}: speaker '{who}' is not listed in Characters")
                )
            said = said.strip()
            delivery = ""
            dm = _DELIVERY.match(said)
            if dm:
                delivery, said = dm[1].strip(), dm[2].strip()
            if not said.strip('"“” '):
                issues.append(FormatIssue(no, f"Scene {n}: empty dialogue for '{who}'"))
            if tag_roster is not None:
                for t in unresolved_tags(said, tag_roster):
                    issues.append(FormatIssue(no, f"Scene {n}: unknown tag '{t}'"))
            dialogue.append(DialogueLine(who, said.strip('"“” '), delivery))
        actions = []
        for no, who, what in rs["action"]:
            who = _who(who)
            if who.lower() not in present or who.lower() == NARRATOR:
                issues.append(
                    FormatIssue(
                        no, f"Scene {n}: '{who}' in Action must be a character listed in Characters"
                    )
                )
            start = end = None
            rm = _RANGE.search(what)
            if rm:
                start, end = float(rm[1]), float(rm[2])
                what = what[: rm.start()].strip()
                if not start < end or (dur and end > dur + 0.001):
                    issues.append(
                        FormatIssue(
                            no,
                            f"Scene {n}: action range [{start:g}-{end:g}] must be ascending "
                            f"and within the {dur:g}s scene",
                        )
                    )
            if not what:
                issues.append(FormatIssue(no, f"Scene {n}: empty action for '{who}'"))
            if tag_roster is not None:
                for t in unresolved_tags(what, tag_roster):
                    issues.append(FormatIssue(no, f"Scene {n}: unknown tag '{t}'"))
            actions.append(ActionLine(who, what, start, end))
        scenes.append(
            TcsScene(
                n,
                rs["title"],
                dur,
                f.get("mood", ""),
                f.get("setting", ""),
                chars,
                f.get("camera", ""),
                f.get("audio", ""),
                tuple(dialogue),
                tuple(actions),
                location,
                f.get("enter", ""),
                f.get("exit", ""),
                transition,
            )
        )

    doc = (
        TcsDocument(
            header.get("title", ""),
            header.get("language", "en"),
            header.get("style", ""),
            cast,
            tuple(scenes),
            header.get("look", "")[:MAX_LOOK_CHARS],
        )
        if scenes
        else None
    )
    return TcsParseResult(doc, tuple(issues))
