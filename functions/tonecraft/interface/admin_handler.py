"""Admin allowlist management handler. Every operation is admin-gated via
AuthorizeRequestUseCase.authorize_admin before any state is touched."""

from __future__ import annotations

from typing import Any

from ..container import Container
from ..domain.result import Err
from .responses import error_response


def handle_admin_allowlist(
    container: Container, method: str, bearer: str | None, body: dict[str, Any]
) -> tuple[int, dict[str, object]]:
    auth = container.authorize_use_case().authorize_admin(bearer)
    if isinstance(auth, Err):
        return error_response(auth.failure)

    manage = container.manage_allowlist_use_case()

    if method == "GET":
        listed = manage.list_users()
        if isinstance(listed, Err):
            return error_response(listed.failure)
        return 200, {"users": [u.to_contract() for u in listed.value]}

    if method == "POST":
        result = manage.add_or_update(
            email=str(body.get("email") or ""),
            role=str(body.get("role") or ""),
            active=body.get("active", True) is not False,
            note=_opt_str(body.get("note")),
        )
        if isinstance(result, Err):
            return error_response(result.failure)
        return 200, {"user": result.value.to_contract()}

    if method == "DELETE":
        removed = manage.remove(str(body.get("email") or ""))
        if isinstance(removed, Err):
            return error_response(removed.failure)
        return 200, {"removed": str(body.get("email") or "").strip().lower()}

    return 405, {"error": "Method not allowed.", "code": "validation_error"}


def _opt_str(value: Any) -> str | None:
    if value is None:
        return None
    text = str(value).strip()
    return text or None
