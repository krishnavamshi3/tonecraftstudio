"""Framework-agnostic handler for the Character AI generation function.
Verifies the ID token + allowlist, then runs the use case."""

from __future__ import annotations

from typing import Any

from ..application.characters.generate_character_image_use_case import (
    GenerateCharacterRequest,
)
from ..container import Container
from ..domain.failures import Failure
from ..domain.result import Err


def handle_characters_generate(
    container: Container, bearer: str | None, body: dict[str, Any]
) -> tuple[int, dict[str, object]]:
    auth = container.authorize_use_case().authorize(bearer)
    if isinstance(auth, Err):
        return _error(auth.failure)
    user = auth.value

    request = GenerateCharacterRequest(
        name=str(body.get("name") or ""),
        prompt=str(body.get("prompt") or ""),
        image_model=_opt_str(body.get("imageModel")),
        image_size=_opt_str(body.get("imageSize")),
        quality=_opt_str(body.get("quality")),
        project_id=_opt_str(body.get("projectId")),
        project_title=_opt_str(body.get("projectTitle")),
    )

    result = container.generate_character_use_case().execute(request, user)
    if isinstance(result, Err):
        return _error(result.failure)
    payload: dict[str, object] = dict(result.value.to_contract())
    return 201, payload


def _opt_str(value: Any) -> str | None:
    if value is None:
        return None
    text = str(value).strip()
    return text or None


def _error(failure: Failure) -> tuple[int, dict[str, object]]:
    return failure.http_status, {"error": failure.message, "code": failure.code}
