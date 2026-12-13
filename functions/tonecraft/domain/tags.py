"""@Tag identifiers for characters and locations (pure, no I/O).

A tag is the stable handle users type in scripts and prompts: "Mimi" -> "@Mimi",
"Living Room" -> "@LivingRoom". Matching is case-insensitive.
"""

from __future__ import annotations

import re

TAG_PATTERN = re.compile(r"(?<![\w@])@([A-Za-z][A-Za-z0-9_]{0,39})")
_NON_WORD = re.compile(r"[^A-Za-z0-9]+")


def make_tag(name: str) -> str:
    """Derive the canonical '@Tag' from a display name ('' if nothing usable)."""
    parts = [p for p in _NON_WORD.split(name.strip()) if p]
    body = "".join(p[:1].upper() + p[1:] for p in parts)
    if not body or not body[0].isalpha():
        return ""
    return "@" + body[:40]


def normalize_tag(value: str) -> str:
    """Lower-cased tag key without the leading '@' (for comparisons)."""
    return value.strip().lstrip("@").lower()


def extract_tags(text: str) -> list[str]:
    """Every '@Tag' mentioned in `text`, in order, de-duplicated (case-insensitive)."""
    seen: set[str] = set()
    out: list[str] = []
    for m in TAG_PATTERN.finditer(text):
        key = m[1].lower()
        if key not in seen:
            seen.add(key)
            out.append("@" + m[1])
    return out


def unresolved_tags(text: str, known: set[str]) -> list[str]:
    """Tags in `text` not present in `known` (a set of normalized tag keys)."""
    return [t for t in extract_tags(text) if normalize_tag(t) not in known]
