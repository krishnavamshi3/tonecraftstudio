"""Handler for the AI script/lyrics generation function."""

from __future__ import annotations

from typing import Any

from ..application.scripts.generate_script_use_case import (
    CastMember,
    GenerateScriptRequest,
    LocationInfo,
)
from ..container import Container
from ..domain.entities.script import ScriptDocType
from ..domain.result import Err
from .responses import error_response


def handle_generate_script(
    container: Container, bearer: str | None, body: dict[str, Any]
) -> tuple[int, dict[str, object]]:
    auth = container.authorize_use_case().authorize(bearer)
    if isinstance(auth, Err):
        return error_response(auth.failure)
    user = auth.value

    project_raw = body.get("project")
    project: dict[str, Any] = project_raw if isinstance(project_raw, dict) else {}
    cast = _cast_from(body.get("characters"))

    request = GenerateScriptRequest(
        doc_type=ScriptDocType.from_wire(_opt_str(body.get("docType"))),
        title=str(project.get("title") or body.get("title") or ""),
        concept=str(project.get("concept") or body.get("concept") or ""),
        visual_style=str(project.get("visualStyle") or ""),
        target_age=str(project.get("targetAge") or ""),
        vocal_mode=str(project.get("vocalMode") or "mixed"),
        narration_mode=str(project.get("narrationMode") or "mixed"),
        target_duration_sec=_opt_int(body.get("targetDurationSec")),
        agent_model=_opt_str(body.get("agentModel")),
        user_notes=_opt_str(body.get("userNotes")),
        current_script=_opt_str(body.get("currentScript")),
        cast=cast,
        project_id=_opt_str(body.get("projectId")),
        locations=_locations_from(body.get("locations")),
    )

    result = container.generate_script_use_case().execute(request, user)
    if isinstance(result, Err):
        return error_response(result.failure)
    return 200, result.value.to_contract()


def _cast_from(value: Any) -> list[CastMember]:
    if not isinstance(value, list):
        return []
    out: list[CastMember] = []
    for item in value:
        if not isinstance(item, dict):
            continue
        name = str(item.get("name") or "").strip()
        if not name:
            continue
        out.append(
            CastMember(
                name=name,
                role=str(item.get("role") or "Character"),
                style_dna=str(item.get("styleDna") or ""),
                tag=str(item.get("tag") or ""),
            )
        )
    return out


def _locations_from(value: Any) -> list[LocationInfo]:
    if not isinstance(value, list):
        return []
    out: list[LocationInfo] = []
    for item in value:
        if isinstance(item, dict) and str(item.get("name") or "").strip():
            out.append(
                LocationInfo(
                    name=str(item["name"]).strip(),
                    description=str(item.get("description") or ""),
                    tag=str(item.get("tag") or ""),
                )
            )
    return out


def _opt_int(value: Any) -> int | None:
    try:
        number = int(value)
    except (TypeError, ValueError):
        return None
    return number if number > 0 else None


def _opt_str(value: Any) -> str | None:
    if value is None:
        return None
    text = str(value).strip()
    return text or None
