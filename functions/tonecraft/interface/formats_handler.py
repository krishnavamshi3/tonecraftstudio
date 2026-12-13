"""Handler for validating an uploaded/edited script or transcript file."""

from __future__ import annotations

from typing import Any

from ..application.formats.validate_format_use_case import FormatKind
from ..container import Container
from ..domain.failures import ValidationFailure
from ..domain.result import Err
from .responses import error_response


def handle_validate_format(
    container: Container, bearer: str | None, body: dict[str, Any]
) -> tuple[int, dict[str, object]]:
    auth = container.authorize_use_case().authorize(bearer)
    if isinstance(auth, Err):
        return error_response(auth.failure)

    kind_raw = body.get("kind")
    text = body.get("text")
    if kind_raw not in ("script", "transcript") or not isinstance(text, str):
        return error_response(
            ValidationFailure("Body needs kind ('script'|'transcript') and text.")
        )
    cast_raw = body.get("characters")
    cast = (
        tuple(str(c).strip() for c in cast_raw if str(c).strip())
        if isinstance(cast_raw, list)
        else None
    )
    loc_raw = body.get("locations")
    locations = (
        tuple(str(c).strip() for c in loc_raw if str(c).strip())
        if isinstance(loc_raw, list)
        else None
    )
    report = container.validate_format_use_case().execute(
        FormatKind(kind_raw),
        text,
        cast or None,
        locations,
        project_type=str(body["projectType"]) if body.get("projectType") else None,
    )
    return 200, report.to_contract()
