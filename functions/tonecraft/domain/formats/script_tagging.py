"""Deterministic '@Tag' pass over a generated script (pure, no I/O).

The model is told to tag cast members, but does not always. This guarantees the
*structural* positions — the Cast header, Characters lines, Dialogue speakers,
Action subjects (and Singer lines for lyrics) — use the character's exact '@Tag',
and tags names mentioned in Setting / Action descriptions. Spoken Dialogue words
are never touched (they are read aloud), and already-tagged text is left alone.
"""

from __future__ import annotations

import re
from collections.abc import Sequence

# (display name, '@Tag')
CastTag = tuple[str, str]

_KEYS = {
    "type", "version", "title", "language", "style", "cast", "duration", "mood",
    "setting", "location", "characters", "camera", "audio", "dialogue", "action",
    "singer", "lyrics",
}  # fmt: skip
_LIST_KEYS = {"cast", "characters", "singer"}
_PROSE_KEYS = {"setting", "action"}
_LINE = re.compile(r"^(\s*)([^:\[]+?)(\s*:\s*)(.*)$")


def _lookup(cast: Sequence[CastTag]) -> dict[str, str]:
    out: dict[str, str] = {}
    for name, tag in cast:
        if name.strip() and tag:
            out[name.strip().lower()] = tag
            out[tag.lstrip("@").lower()] = tag
    return out


def _tag_prose(text: str, cast: Sequence[CastTag]) -> str:
    # Longest names first so "Mimi – Kitchen" wins over "Mimi".
    for name, tag in sorted(cast, key=lambda c: -len(c[0])):
        name = name.strip()
        if len(name) < 2 or not tag:
            continue
        text = re.sub(rf"(?<![\w@]){re.escape(name)}(?!\w)", tag, text)
    return text


def _tag_list(value: str, by_name: dict[str, str]) -> str:
    items = []
    for item in value.split(","):
        bare = item.strip().lstrip("@").strip()
        items.append(by_name.get(bare.lower(), item.strip()))
    return ", ".join(i for i in items if i)


def tag_cast_mentions(text: str, cast: Sequence[CastTag]) -> str:
    """Return [text] with cast members referenced by their '@Tag'."""
    by_name = _lookup(cast)
    if not by_name:
        return text
    block: str | None = None
    out: list[str] = []
    for raw in text.split("\n"):
        stripped = raw.strip()
        if not stripped or stripped.startswith("#"):
            out.append(raw)
            continue
        if stripped.startswith("["):
            block = None
            out.append(raw)
            continue
        m = _LINE.match(raw)
        if not m:
            out.append(raw)
            continue
        indent, key, sep, value = m.groups()
        key_l = key.strip().lower()
        if key_l in ("dialogue", "action") and not value.strip():
            block = key_l
            out.append(raw)
            continue
        if key_l in _KEYS:
            block = None
            if key_l in _LIST_KEYS and value.strip():
                value = _tag_list(value, by_name)
            elif key_l in _PROSE_KEYS:
                value = _tag_prose(value, cast)
            out.append(f"{indent}{key.strip()}{sep}{value}")
            continue
        if block:
            who = key.strip().lstrip("@").strip()
            tag = by_name.get(who.lower())
            if tag:
                if block == "action":
                    value = _tag_prose(value, cast)
                out.append(f"{indent}{tag}{sep}{value}")
                continue
        out.append(raw)
    return "\n".join(out)
