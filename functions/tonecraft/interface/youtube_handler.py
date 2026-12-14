"""Handlers for linking a YouTube channel and publishing to it."""

from __future__ import annotations

import os
from typing import Any
from urllib.parse import urlencode

from ..application.publishing.youtube_use_cases import PublishRequest
from ..container import Container
from ..domain.result import Err
from .responses import error_response


def handle_youtube_connect(
    container: Container, bearer: str | None, body: dict[str, Any]
) -> tuple[int, dict[str, object]]:
    auth = container.authorize_use_case().authorize(bearer)
    if isinstance(auth, Err):
        return error_response(auth.failure)
    result = container.connect_youtube_use_case().execute(auth.value)
    if isinstance(result, Err):
        return error_response(result.failure)
    return 200, {"url": result.value}


def handle_youtube_status(
    container: Container, bearer: str | None, body: dict[str, Any]
) -> tuple[int, dict[str, object]]:
    auth = container.authorize_use_case().authorize(bearer)
    if isinstance(auth, Err):
        return error_response(auth.failure)
    result = container.youtube_status_use_case().execute(auth.value)
    if isinstance(result, Err):
        return error_response(result.failure)
    return 200, result.value


def handle_youtube_disconnect(
    container: Container, bearer: str | None, body: dict[str, Any]
) -> tuple[int, dict[str, object]]:
    auth = container.authorize_use_case().authorize(bearer)
    if isinstance(auth, Err):
        return error_response(auth.failure)
    result = container.disconnect_youtube_use_case().execute(auth.value)
    if isinstance(result, Err):
        return error_response(result.failure)
    return 200, {"connected": False}


def handle_publish_youtube(
    container: Container, bearer: str | None, body: dict[str, Any]
) -> tuple[int, dict[str, object]]:
    auth = container.authorize_use_case().authorize(bearer)
    if isinstance(auth, Err):
        return error_response(auth.failure)
    tags_raw = body.get("tags")
    kids = body.get("madeForKids")
    request = PublishRequest(
        project_id=str(body.get("projectId") or ""),
        video_url=str(body.get("videoUrl") or ""),
        title=str(body.get("title") or ""),
        description=str(body.get("description") or ""),
        tags=tuple(str(t) for t in tags_raw) if isinstance(tags_raw, list) else (),
        privacy=str(body.get("privacy") or "private"),
        made_for_kids=kids if isinstance(kids, bool) else None,
        publish_at=str(body.get("publishAt") or ""),
    )
    result = container.publish_to_youtube_use_case().execute(request, auth.value)
    if isinstance(result, Err):
        return error_response(result.failure)
    return 200, result.value.to_contract()


def handle_youtube_callback(container: Container, query: dict[str, str]) -> str:
    """The browser's landing after Google's consent screen. Returns the URL to send
    it on to: always the one fixed return address (never one taken from the request,
    so it can't be used as an open redirect)."""
    base = os.environ.get("YOUTUBE_RETURN_URL", "").strip()
    if query.get("error"):  # the creator pressed "Cancel"
        outcome = "cancelled"
    else:
        done = container.complete_youtube_oauth_use_case().execute(
            query.get("code", ""), query.get("state", "")
        )
        outcome = "error" if isinstance(done, Err) else "connected"
    if not base:
        return ""
    return f"{base}{'&' if '?' in base else '?'}{urlencode({'youtube': outcome})}"
