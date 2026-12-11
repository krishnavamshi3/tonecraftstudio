"""Request auth helpers for Function handlers."""

from __future__ import annotations

from typing import Protocol


class HeaderLookup(Protocol):
    """Anything that resolves a header by name. Satisfied by a plain
    ``dict[str, str]`` and by the web framework's own header mapping (e.g.
    werkzeug ``Headers``), so handlers stay framework-agnostic without the
    boundary having to copy headers into a dict."""

    def get(self, key: str, /) -> str | None: ...


def bearer_token(headers: HeaderLookup) -> str | None:
    """Extract the Bearer token from an Authorization header (case-insensitive)."""
    value = headers.get("Authorization") or headers.get("authorization")
    if not value:
        return None
    parts = value.split(" ", 1)
    if len(parts) == 2 and parts[0].lower() == "bearer" and parts[1].strip():
        return parts[1].strip()
    return None
