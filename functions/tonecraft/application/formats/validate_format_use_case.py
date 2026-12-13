"""Validate a user-supplied ToneCraft script (TCS) or transcript (TCT) file.

Stateless and free (no model call, no credits). Returns every issue with its
line number so the client can show them next to the uploaded file.
"""

from __future__ import annotations

from dataclasses import dataclass
from enum import StrEnum

from ...domain.formats.script_format import TcsScene, parse_script
from ...domain.formats.transcript_format import parse_transcript

MAX_FORMAT_CHARS = 60_000

# YouTube Shorts project types (wire values mirror firestore.rules projectType):
# vertical-only, total running time must land in this window.
SHORTS_PROJECT_TYPES = frozenset({"rhyme_short", "story_short"})
SHORTS_MIN_DURATION_SEC = 20
SHORTS_MAX_DURATION_SEC = 60


class FormatKind(StrEnum):
    script = "script"
    transcript = "transcript"


@dataclass(frozen=True)
class ValidationReport:
    kind: FormatKind
    valid: bool
    issues: list[dict[str, object]]
    summary: dict[str, object]

    def to_contract(self) -> dict[str, object]:
        return {
            "kind": self.kind.value,
            "valid": self.valid,
            "issues": self.issues,
            "summary": self.summary,
        }


def _scene_contract(s: TcsScene) -> dict[str, object]:
    return {
        "number": s.number,
        "title": s.title,
        "durationSec": s.duration_sec,
        "mood": s.mood,
        "setting": s.setting,
        "location": s.location,
        "characters": list(s.characters),
        "camera": s.camera,
        "audio": s.audio,
        "dialogue": [{"speaker": d.speaker, "text": d.text} for d in s.dialogue],
        "actions": [
            {
                "character": a.character,
                "action": a.action,
                "startSec": a.start_sec,
                "endSec": a.end_sec,
            }
            for a in s.actions
        ],
    }


def _shorts_duration_issues(total_sec: float) -> list[dict[str, object]]:
    if SHORTS_MIN_DURATION_SEC <= total_sec <= SHORTS_MAX_DURATION_SEC:
        return []
    return [
        {
            "line": 0,
            "message": (
                f"A YouTube Short must run {SHORTS_MIN_DURATION_SEC}-"
                f"{SHORTS_MAX_DURATION_SEC} seconds; this script totals "
                f"{total_sec:g}s."
            ),
        }
    ]


class ValidateFormatUseCase:
    def execute(
        self,
        kind: FormatKind,
        text: str,
        known_characters: tuple[str, ...] | None = None,
        known_locations: tuple[str, ...] | None = None,
        project_type: str | None = None,
    ) -> ValidationReport:
        if len(text) > MAX_FORMAT_CHARS:
            issue = {"line": 0, "message": f"File is too large (max {MAX_FORMAT_CHARS} chars)"}
            return ValidationReport(kind, False, [issue], {})
        if kind is FormatKind.script:
            sres = parse_script(text, known_characters, known_locations)
            sdoc = sres.document
            issues = [{"line": i.line, "message": i.message} for i in sres.issues]
            if sdoc and project_type in SHORTS_PROJECT_TYPES:
                issues += _shorts_duration_issues(sdoc.total_duration_sec)
            return ValidationReport(
                kind,
                not issues,
                issues,
                {
                    "title": sdoc.title,
                    "sceneCount": len(sdoc.scenes),
                    "totalDurationSec": sdoc.total_duration_sec,
                    "characters": sorted({c for s in sdoc.scenes for c in s.characters}),
                    "scenes": [_scene_contract(s) for s in sdoc.scenes] if sres.ok else [],
                }
                if sdoc
                else {},
            )
        tres = parse_transcript(text)
        tdoc = tres.document
        return ValidationReport(
            kind,
            tres.ok,
            [{"line": i.line, "message": i.message} for i in tres.issues],
            {"segmentCount": len(tdoc.segments), "totalDurationSec": tdoc.duration_sec}
            if tdoc
            else {},
        )
