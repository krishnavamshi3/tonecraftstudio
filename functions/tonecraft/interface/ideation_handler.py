"""Handler for the AI concept-ideation function."""

from __future__ import annotations

from typing import Any

from ..application.ideation.ideate_concept_use_case import IdeateRequest
from ..container import Container
from ..domain.result import Err
from .cast_handler import _candidates_from, _names_from, _opt_str, _places_from
from .responses import error_response


def handle_ideate_concept(
    container: Container, bearer: str | None, body: dict[str, Any]
) -> tuple[int, dict[str, object]]:
    auth = container.authorize_use_case().authorize(bearer)
    if isinstance(auth, Err):
        return error_response(auth.failure)
    user = auth.value

    project_raw = body.get("project")
    project: dict[str, Any] = project_raw if isinstance(project_raw, dict) else {}
    duration = body.get("targetDurationSec")
    request = IdeateRequest(
        title=str(project.get("title") or ""),
        idea=str(body.get("idea") or project.get("concept") or ""),
        target_age=str(project.get("targetAge") or ""),
        visual_style=str(project.get("visualStyle") or ""),
        target_duration_sec=(
            int(duration) if isinstance(duration, (int, float)) and duration > 0 else None
        ),
        audio_notes=str(body.get("audioNotes") or "")[:600],
        narration_mode=_opt_str(body.get("narrationMode")),
        candidates=_candidates_from(body.get("candidates")),
        cast_names=_names_from(body.get("existingCast")),
        places=_places_from(body.get("places")),
        agent_model=_opt_str(body.get("agentModel")),
        project_id=_opt_str(body.get("projectId")),
    )
    result = container.ideate_concept_use_case().execute(request, user)
    if isinstance(result, Err):
        return error_response(result.failure)
    return 200, result.value.to_contract()
