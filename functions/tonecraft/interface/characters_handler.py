"""Framework-agnostic handler for the Character AI generation function.
Verifies the ID token + allowlist, then runs the use case."""

from __future__ import annotations

from typing import Any

from ..application.characters.generate_character_image_use_case import (
    GenerateCharacterRequest,
)
from ..container import Container
from ..domain.result import Err
from .responses import error_response


def handle_characters_generate(
    container: Container, bearer: str | None, body: dict[str, Any]
) -> tuple[int, dict[str, object]]:
    auth = container.authorize_use_case().authorize(bearer)
    if isinstance(auth, Err):
        return error_response(auth.failure)
    user = auth.value

    request = GenerateCharacterRequest(
        name=str(body.get("name") or ""),
        prompt=str(body.get("prompt") or ""),
        image_model=_opt_str(body.get("imageModel")),
        image_size=_opt_str(body.get("imageSize")),
        quality=_opt_str(body.get("quality")),
        project_id=_opt_str(body.get("projectId")),
        project_title=_opt_str(body.get("projectTitle")),
        kind=_kind(body.get("kind")),
        base_image_url=_opt_str(body.get("baseImageUrl")),
        edit_instruction=_opt_str(body.get("editInstruction")),
        reference_image_urls=_urls(body.get("referenceImageUrls")),
    )

    result = container.generate_character_use_case().execute(request, user)
    if isinstance(result, Err):
        return error_response(result.failure)
    payload: dict[str, object] = dict(result.value.to_contract())
    return 201, payload


def _urls(value: Any) -> tuple[str, ...]:
    if not isinstance(value, list):
        return ()
    return tuple(str(v).strip() for v in value if isinstance(v, str) and v.strip())


def _kind(value: Any) -> str:
    return value if value in ("location", "prop", "group") else "character"


def _opt_str(value: Any) -> str | None:
    if value is None:
        return None
    text = str(value).strip()
    return text or None
