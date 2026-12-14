"""YouTube Shorts project types: vertical 9:16 only, 20-120 s running time.

Wire values mirror firestore.rules `projectType` and the Dart `ProjectType`.
"""

from __future__ import annotations

SHORTS_PROJECT_TYPES = frozenset({"rhyme_short", "story_short"})
SHORTS_MIN_DURATION_SEC = 20
SHORTS_MAX_DURATION_SEC = 120


def is_shorts(project_type: str | None) -> bool:
    return project_type in SHORTS_PROJECT_TYPES


def shorts_duration_message(total_sec: float, what: str = "script") -> str | None:
    """None when [total_sec] fits a Short; otherwise a user-facing reason."""
    if SHORTS_MIN_DURATION_SEC <= total_sec <= SHORTS_MAX_DURATION_SEC:
        return None
    return (
        f"A YouTube Short must run {SHORTS_MIN_DURATION_SEC}-"
        f"{SHORTS_MAX_DURATION_SEC} seconds; this {what} totals {total_sec:g}s."
    )
