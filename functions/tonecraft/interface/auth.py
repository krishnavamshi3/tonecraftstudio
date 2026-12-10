"""Request auth helpers for Function handlers."""

from __future__ import annotations

from collections.abc import Mapping


def bearer_token(headers: Mapping[str, str]) -> str | None:
    """Extract the Bearer token from an Authorization header (case-insensitive)."""
    value = headers.get("Authorization") or headers.get("authorization")
    if not value:
        return None
    parts = value.split(" ", 1)
    if len(parts) == 2 and parts[0].lower() == "bearer" and parts[1].strip():
        return parts[1].strip()
    return None
