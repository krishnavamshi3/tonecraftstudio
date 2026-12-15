"""Validate a user-supplied ToneCraft script (TCS) or transcript (TCT) file.

Stateless and free (no model call, no credits). Returns every issue with its
line number so the client can show them next to the uploaded file.
"""

from __future__ import annotations

from dataclasses import dataclass
from enum import StrEnum

from ...domain.beats import script_warnings
from ...domain.formats.script_format import TcsScene, parse_script
from ...domain.formats.transcript_format import parse_transcript
from ...domain.shorts import is_shorts, shorts_duration_message

MAX_FORMAT_CHARS = 60_000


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
        "enter": s.enter,
        "exit": s.exit,
        "transition": s.transition,
        "dialogue": [
            {"speaker": d.speaker, "text": d.text, "delivery": d.delivery} for d in s.dialogue
        ],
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
            if sdoc and is_shorts(project_type):
                reason = shorts_duration_message(sdoc.total_duration_sec)
                if reason:
                    issues.append({"line": 0, "message": reason})
            return ValidationReport(
                kind,
                not issues,
                issues,
                {
                    "title": sdoc.title,
                    "look": sdoc.look,
                    "sceneCount": len(sdoc.scenes),
                    "totalDurationSec": sdoc.total_duration_sec,
                    "characters": sorted({c for s in sdoc.scenes for c in s.characters}),
                    "scenes": [_scene_contract(s) for s in sdoc.scenes] if sres.ok else [],
                    "warnings": script_warnings(sdoc) if sres.ok else [],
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
