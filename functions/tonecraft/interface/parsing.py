"""Shared request-body parsing for handlers."""

from __future__ import annotations

from ..domain.locations import LocationRef


def locations_from(value: object) -> tuple[LocationRef, ...]:
    """Parse the optional `locations` body list into domain refs (bad items skipped)."""
    if not isinstance(value, list):
        return ()
    out: list[LocationRef] = []
    for item in value:
        if not isinstance(item, dict) or not str(item.get("name") or "").strip():
            continue
        refs = item.get("referenceImages")
        out.append(
            LocationRef(
                name=str(item["name"]).strip(),
                tag=str(item.get("tag") or ""),
                description=str(item.get("description") or ""),
                reference_image_urls=tuple(str(r) for r in refs if isinstance(r, str) and r)
                if isinstance(refs, list)
                else (),
            )
        )
    return tuple(out)
