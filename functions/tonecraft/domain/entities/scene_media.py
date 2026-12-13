"""Server-side persistence of generated scene media (clips + frames).

The server writes the result onto the scene document itself — the client no
longer has to survive the request for the clip/frame to be attached. These pure
types + the claim decision carry no Firebase/SDK imports (see ports.py
`ScenePersistencePort`).
"""

from __future__ import annotations

import re
from dataclasses import dataclass
from enum import StrEnum
from typing import Any

# A scene stuck in `generating` longer than this is treated as a crashed run and
# may be claimed again. Above the 540 s function timeout.
STALE_GENERATING_SEC = 600


class ClaimOutcome(StrEnum):
    CLAIMED = "claimed"  # this request now owns the generation
    ALREADY_READY = "already_ready"  # a ready clip exists and no re-render asked
    IN_PROGRESS = "in_progress"  # another request is generating it right now
    NOT_FOUND = "not_found"  # no scene doc (nothing to persist onto)
    FORBIDDEN = "forbidden"  # the scene belongs to someone else


@dataclass(frozen=True)
class ClipSnapshot:
    clip_url: str
    interaction_id: str | None


@dataclass(frozen=True)
class ClipClaim:
    outcome: ClaimOutcome
    existing: ClipSnapshot | None = None




def safe_slug(value: str) -> str:
    """File-name-safe form of an id (kept short, no path characters)."""
    return re.sub(r"[^A-Za-z0-9_-]", "", value)[:60] or "scene"


def ratio_slug(aspect_ratio: str) -> str:
    return "9x16" if aspect_ratio == "9:16" else "16x9"


def clip_keys(aspect_ratio: str) -> tuple[str, str, str]:
    """(url field, interaction-id field, status field) on the scene doc."""
    slug = ratio_slug(aspect_ratio)
    return f"clip{slug}Url", f"videoInteractionId{slug}", f"status{slug}"


def frame_keys(tier: str) -> tuple[str, str]:
    """(url field, status field) for a frame tier."""
    return (
        ("finalFrameUrl", "finalFrameStatus")
        if tier == "final"
        else ("draftFrameUrl", "draftFrameStatus")
    )


def ready_snapshot(doc: dict[str, Any] | None, aspect_ratio: str) -> ClipSnapshot | None:
    if doc is None:
        return None
    url_key, id_key, status_key = clip_keys(aspect_ratio)
    url = doc.get(url_key)
    if doc.get(status_key) == "ready" and isinstance(url, str) and url:
        interaction = doc.get(id_key)
        return ClipSnapshot(url, interaction if isinstance(interaction, str) else None)
    return None


def decide_clip_claim(
    doc: dict[str, Any] | None,
    *,
    owner_id: str,
    aspect_ratio: str,
    force: bool,
    now: float,
    updated_at: float | None,
    stale_after_sec: float = STALE_GENERATING_SEC,
) -> ClipClaim:
    """Pure claim decision over the scene document (run inside a transaction by
    the Firestore adapter). `updated_at` is the doc's last write, epoch seconds."""
    if doc is None:
        return ClipClaim(ClaimOutcome.NOT_FOUND)
    if doc.get("ownerId") != owner_id:
        return ClipClaim(ClaimOutcome.FORBIDDEN)
    snapshot = ready_snapshot(doc, aspect_ratio)
    if snapshot is not None and not force:
        return ClipClaim(ClaimOutcome.ALREADY_READY, snapshot)
    _, _, status_key = clip_keys(aspect_ratio)
    if doc.get(status_key) == "generating" and (
        updated_at is not None and now - updated_at < stale_after_sec
    ):
        return ClipClaim(ClaimOutcome.IN_PROGRESS)
    return ClipClaim(ClaimOutcome.CLAIMED)


# --- Voice-over (per-scene TTS audio) ---------------------------------------

# Fields of the per-scene voice-over doc `projects/{p}/voiceovers/{sceneId}`
# (separate from the scene doc: the creator writes only `script`; the server
# writes the rest).
VOICEOVER_URL = "url"
VOICEOVER_STATUS = "status"


@dataclass(frozen=True)
class VoiceoverSnapshot:
    url: str
    duration_sec: float
    text: str


@dataclass(frozen=True)
class VoiceoverClaim:
    outcome: ClaimOutcome
    existing: VoiceoverSnapshot | None = None


def ready_voiceover(doc: dict[str, Any] | None) -> VoiceoverSnapshot | None:
    if doc is None:
        return None
    url = doc.get(VOICEOVER_URL)
    if doc.get(VOICEOVER_STATUS) == "ready" and isinstance(url, str) and url:
        duration = doc.get("durationSec")
        text = doc.get("text")
        return VoiceoverSnapshot(
            url,
            float(duration) if isinstance(duration, int | float) else 0.0,
            text if isinstance(text, str) else "",
        )
    return None


def decide_voiceover_claim(
    doc: dict[str, Any] | None,
    *,
    owner_id: str,
    script: str,
    force: bool,
    now: float,
    updated_at: float | None,
    stale_after_sec: float = STALE_GENERATING_SEC,
) -> VoiceoverClaim:
    """Same shape as `decide_clip_claim`. A ready voice-over is only reused when
    it was made from this exact script (so an edited script regenerates)."""
    if doc is None:
        return VoiceoverClaim(ClaimOutcome.NOT_FOUND)
    if doc.get("ownerId") != owner_id:
        return VoiceoverClaim(ClaimOutcome.FORBIDDEN)
    snapshot = ready_voiceover(doc)
    if snapshot is not None and snapshot.text == script and not force:
        return VoiceoverClaim(ClaimOutcome.ALREADY_READY, snapshot)
    if doc.get(VOICEOVER_STATUS) == "generating" and (
        updated_at is not None and now - updated_at < stale_after_sec
    ):
        return VoiceoverClaim(ClaimOutcome.IN_PROGRESS)
    return VoiceoverClaim(ClaimOutcome.CLAIMED)
