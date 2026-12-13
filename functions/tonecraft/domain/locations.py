"""Reusable location context shared by the director, frame and video flows (pure)."""

from __future__ import annotations

from dataclasses import dataclass

from .tags import extract_tags, make_tag, normalize_tag


@dataclass(frozen=True)
class LocationRef:
    """A place ('@LivingRoom') a scene can be set in."""

    name: str
    tag: str = ""
    description: str = ""
    reference_image_urls: tuple[str, ...] = ()

    @property
    def handle(self) -> str:
        return self.tag or make_tag(self.name)


def locations_block(locations: tuple[LocationRef, ...] | list[LocationRef]) -> str:
    """Prompt section describing the usable locations ('' when none)."""
    if not locations:
        return ""
    lines = "\n".join(
        f'- {loc.handle}: "{loc.name}" — {loc.description[:200]}' for loc in locations
    )
    return (
        "LOCATIONS (reuse these places for consistency; refer to them as @Tag in "
        "visualPrompt and keep their look identical across scenes). For each scene "
        'set "locationTag" to the ONE tag above where it takes place; omit it when '
        "no listed place fits - never invent a tag:\n" + lines
    )


def resolve_location_tag(
    raw: str | None,
    locations: tuple[LocationRef, ...] | list[LocationRef],
    fallback_text: str = "",
) -> str | None:
    """Canonical '@Tag' of the library location the model named, else None.

    A hallucinated/unknown tag is dropped (never persisted). When the model gave
    no usable tag, the first known '@Tag' mentioned in `fallback_text` (the
    scene's visual prompt) is used; otherwise None.
    """
    for candidate in ([raw] if raw and raw.strip() else []) + extract_tags(fallback_text):
        key = normalize_tag(candidate)
        for loc in locations:
            if normalize_tag(loc.handle) == key:
                return loc.handle
    return None


def find_location(
    locations: tuple[LocationRef, ...] | list[LocationRef], *texts: str
) -> LocationRef | None:
    """First location whose '@Tag' is mentioned in any of `texts` (or is itself a tag)."""
    for text in texts:
        for tag in extract_tags(text) or ([text] if text.startswith("@") else []):
            for loc in locations:
                if normalize_tag(loc.handle) == normalize_tag(tag):
                    return loc
    return None
