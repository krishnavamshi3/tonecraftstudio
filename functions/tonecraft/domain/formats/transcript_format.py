"""ToneCraft Transcript Format (TCT v1) — see docs/FORMATS.md.

A plain-text, human-editable timeline of a song/lullaby. Every line is one
segment with an exact time range and a kind, so scene planning never guesses:

    Type: transcript
    Version: 1
    Duration: 92.0
    Language: en

    [00:00.0-00:08.0] instrumental | Opening Music
    [00:08.0-00:16.5] lullaby | Verse 1 | Twinkle twinkle little star
    [00:16.5-00:20.0] humming | Hook
    [00:20.0-00:24.0] text | Interlude | Goodnight, little one

Pure functions only: no provider or I/O imports.
"""

from __future__ import annotations

import re
from dataclasses import dataclass
from enum import StrEnum

TCT_VERSION = 1
_EPS = 0.051  # tolerance for 0.1 s precision rounding


class SegmentKind(StrEnum):
    lullaby = "lullaby"  # sung lyrics
    text = "text"  # spoken words
    humming = "humming"  # wordless vocal
    instrumental = "instrumental"  # music only

    @property
    def needs_text(self) -> bool:
        return self in (SegmentKind.lullaby, SegmentKind.text)


@dataclass(frozen=True)
class FormatIssue:
    line: int
    message: str

    def __str__(self) -> str:
        return f"line {self.line}: {self.message}" if self.line else self.message


@dataclass(frozen=True)
class TctSegment:
    start_sec: float
    end_sec: float
    kind: SegmentKind
    section: str
    text: str = ""

    @property
    def duration_sec(self) -> float:
        return round(self.end_sec - self.start_sec, 3)


@dataclass(frozen=True)
class TctDocument:
    duration_sec: float
    language: str
    segments: tuple[TctSegment, ...]


@dataclass(frozen=True)
class TctParseResult:
    document: TctDocument | None
    issues: tuple[FormatIssue, ...]

    @property
    def ok(self) -> bool:
        return self.document is not None and not self.issues


_TIME = r"(\d{1,3}):([0-5]\d(?:\.\d{1,3})?)"
_SEG = re.compile(rf"^\[{_TIME}\s*-\s*{_TIME}\]\s*(.*)$")


def _secs(m: str, s: str) -> float:
    return int(m) * 60 + float(s)


def format_time(sec: float) -> str:
    total = round(sec, 1)
    m = int(total // 60)
    return f"{m:02d}:{total - m * 60:04.1f}"


def parse_transcript(text: str) -> TctParseResult:
    issues: list[FormatIssue] = []
    header: dict[str, str] = {}
    segments: list[TctSegment] = []
    header_line: dict[str, int] = {}

    lines = text.replace("\r\n", "\n").split("\n")
    for no, raw in enumerate(lines, start=1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("["):
            m = _SEG.match(line)
            if not m:
                issues.append(
                    FormatIssue(
                        no, "Bad segment header; expected [MM:SS.s-MM:SS.s] kind | section | text"
                    )
                )
                continue
            start, end = _secs(m[1], m[2]), _secs(m[3], m[4])
            parts = [p.strip() for p in m[5].split("|", 2)]
            kind_raw = parts[0].lower()
            try:
                kind = SegmentKind(kind_raw)
            except ValueError:
                allowed = ", ".join(k.value for k in SegmentKind)
                issues.append(FormatIssue(no, f"Unknown kind '{kind_raw}' (use: {allowed})"))
                continue
            section = parts[1] if len(parts) > 1 else ""
            body = parts[2] if len(parts) > 2 else ""
            segments.append(TctSegment(start, end, kind, section, body))
            continue
        if ":" in line and not segments:
            key, _, value = line.partition(":")
            key = key.strip().lower()
            header[key] = value.strip()
            header_line[key] = no
            continue
        issues.append(FormatIssue(no, f"Unexpected line: '{line[:40]}'"))

    if header.get("type", "").lower() != "transcript":
        issues.append(
            FormatIssue(header_line.get("type", 1), "First field must be 'Type: transcript'")
        )
    if header.get("version") != str(TCT_VERSION):
        issues.append(
            FormatIssue(header_line.get("version", 1), f"'Version: {TCT_VERSION}' is required")
        )

    total = 0.0
    try:
        total = float(header["duration"].rstrip("sS"))
        if total <= 0:
            raise ValueError
    except (KeyError, ValueError):
        issues.append(
            FormatIssue(
                header_line.get("duration", 1),
                "'Duration: <seconds>' (positive number) is required",
            )
        )

    if not segments:
        issues.append(FormatIssue(0, "At least one segment is required"))

    prev_end = 0.0
    for i, s in enumerate(segments):
        no = _line_of(lines, i)
        if s.end_sec <= s.start_sec:
            issues.append(FormatIssue(no, "Segment end must be after start"))
        if s.start_sec < prev_end - _EPS:
            issues.append(FormatIssue(no, "Segments must not overlap"))
        elif s.start_sec > prev_end + _EPS:
            issues.append(
                FormatIssue(
                    no,
                    f"Gap before segment: {format_time(prev_end)} to "
                    f"{format_time(s.start_sec)} is uncovered (add an instrumental segment)",
                )
            )
        if s.kind.needs_text and not s.text:
            issues.append(FormatIssue(no, f"A '{s.kind.value}' segment needs its text"))
        if not s.kind.needs_text and s.text:
            issues.append(FormatIssue(no, f"A '{s.kind.value}' segment must not carry text"))
        prev_end = max(prev_end, s.end_sec)
    if segments and total > 0 and abs(prev_end - total) > _EPS:
        issues.append(
            FormatIssue(0, f"Segments end at {format_time(prev_end)} but Duration is {total:g}s")
        )

    doc = TctDocument(total, header.get("language", "en"), tuple(segments)) if segments else None
    return TctParseResult(doc, tuple(issues))


def _line_of(lines: list[str], seg_index: int) -> int:
    n = -1
    for no, raw in enumerate(lines, start=1):
        if raw.strip().startswith("["):
            n += 1
            if n == seg_index:
                return no
    return 0


def serialize_transcript(doc: TctDocument) -> str:
    out = [
        "Type: transcript",
        f"Version: {TCT_VERSION}",
        f"Duration: {doc.duration_sec:g}",
        f"Language: {doc.language}",
        "",
    ]
    for s in doc.segments:
        row = f"[{format_time(s.start_sec)}-{format_time(s.end_sec)}] {s.kind.value} | {s.section}"
        if s.text:
            row += f" | {s.text}"
        out.append(row)
    return "\n".join(out) + "\n"
