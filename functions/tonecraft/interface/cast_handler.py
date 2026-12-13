"""Handler for the AI cast-suggestion function."""

from __future__ import annotations

from typing import Any

from ..application.cast.suggest_cast_use_case import (
    CandidateCharacter,
    KnownPlace,
    SuggestCastRequest,
)
from ..container import Container
from ..domain.result import Err
from .responses import error_response


def handle_suggest_cast(
    container: Container, bearer: str | None, body: dict[str, Any]
) -> tuple[int, dict[str, object]]:
    auth = container.authorize_use_case().authorize(bearer)
    if isinstance(auth, Err):
        return error_response(auth.failure)
    user = auth.value

    project_raw = body.get("project")
    project: dict[str, Any] = project_raw if isinstance(project_raw, dict) else {}
    request = SuggestCastRequest(
        title=str(project.get("title") or ""),
        concept=str(project.get("concept") or ""),
        target_age=str(project.get("targetAge") or ""),
        visual_style=str(project.get("visualStyle") or ""),
        candidates=_candidates_from(body.get("candidates")),
        script_text=str(project.get("scriptText") or ""),
        cast_names=_names_from(body.get("existingCast")),
        places=_places_from(body.get("places")),
        agent_model=_opt_str(body.get("agentModel")),
        project_id=_opt_str(body.get("projectId")),
    )
    result = container.suggest_cast_use_case().execute(request, user)
    if isinstance(result, Err):
        return error_response(result.failure)
    return 200, result.value.to_contract()


def _candidates_from(value: Any) -> list[CandidateCharacter]:
    if not isinstance(value, list):
        return []
    out: list[CandidateCharacter] = []
    for item in value:
        if not isinstance(item, dict):
            continue
        cid = str(item.get("id") or "").strip()
        name = str(item.get("name") or "").strip()
        if not cid or not name:
            continue
        out.append(
            CandidateCharacter(
                id=cid,
                name=name,
                tag=str(item.get("tag") or ""),
                style_dna=str(item.get("styleDna") or ""),
            )
        )
    return out


def _places_from(value: Any) -> list[KnownPlace]:
    if not isinstance(value, list):
        return []
    out: list[KnownPlace] = []
    for item in value:
        if isinstance(item, dict) and str(item.get("name") or "").strip():
            out.append(
                KnownPlace(
                    name=str(item["name"]).strip(),
                    tag=str(item.get("tag") or ""),
                    description=str(item.get("description") or ""),
                )
            )
    return out


def _names_from(value: Any) -> list[str]:
    if not isinstance(value, list):
        return []
    out: list[str] = []
    for item in value:
        name = str(item.get("name") if isinstance(item, dict) else item or "").strip()
        if name:
            out.append(name)
    return out


def _opt_str(value: Any) -> str | None:
    if value is None:
        return None
    text = str(value).strip()
    return text or None
