"""ToneCraft Script Format (TCS v1, story scripts) — see docs/FORMATS.md.

    Type: storyscript
    Version: 1
    Title: The Sleepy Moon
    Language: en
    Style: Warm cozy storybook narration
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

from .transcript_format import FormatIssue

TCS_VERSION = 1
NARRATOR = "narrator"
MAX_SCENE_SEC = 15.0  # a fresh video clip is at most 15s
_SCENE = re.compile(r"^\[\s*Scene\s+(\d+)\s*:\s*(.+?)\s*\]$", re.IGNORECASE)
_RANGE = re.compile(r"\[\s*(\d+(?:\.\d+)?)\s*-\s*(\d+(?:\.\d+)?)\s*\]\s*$")
_FIELDS = {"duration", "mood", "setting", "characters", "camera", "audio"}


@dataclass(frozen=True)
class DialogueLine:
    speaker: str
    text: str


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


@dataclass(frozen=True)
class TcsDocument:
    title: str
    language: str
    style: str
    cast: tuple[str, ...]
    scenes: tuple[TcsScene, ...]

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
    return tuple(n.strip() for n in value.split(",") if n.strip())


def parse_script(text: str, known_characters: tuple[str, ...] | None = None) -> TcsParseResult:
    """Parse + validate. `known_characters` (the project's cast) is checked when
    given; otherwise the script's own `Cast:` header is the roster."""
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
        present = {c.lower() for c in chars} | {NARRATOR}
        if not rs["dialogue"] and not rs["action"]:
            issues.append(
                FormatIssue(rs["no"], f"Scene {n}: needs at least one Dialogue or Action line")
            )
        dialogue = []
        for no, who, said in rs["dialogue"]:
            if who.lower() not in present:
                issues.append(
                    FormatIssue(no, f"Scene {n}: speaker '{who}' is not listed in Characters")
                )
            if not said.strip('"“” '):
                issues.append(FormatIssue(no, f"Scene {n}: empty dialogue for '{who}'"))
            dialogue.append(DialogueLine(who, said.strip().strip('"“”')))
        actions = []
        for no, who, what in rs["action"]:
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
            )
        )

    doc = (
        TcsDocument(
            header.get("title", ""),
            header.get("language", "en"),
            header.get("style", ""),
            cast,
            tuple(scenes),
        )
        if scenes
        else None
    )
    return TcsParseResult(doc, tuple(issues))
