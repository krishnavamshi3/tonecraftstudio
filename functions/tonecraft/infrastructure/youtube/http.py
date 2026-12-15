"""A tiny HTTP seam so the Google adapters can be tested without a network."""

from __future__ import annotations

import urllib.error
import urllib.request
from dataclasses import dataclass, field
from typing import Protocol


@dataclass(frozen=True)
class HttpResponse:
    status: int
    body: bytes = b""
    headers: dict[str, str] = field(default_factory=dict)


class HttpTransport(Protocol):
    def request(
        self, method: str, url: str, headers: dict[str, str], body: bytes | None = None
    ) -> HttpResponse: ...


class UrllibTransport:
    """The real thing: standard library only (no new dependency). HTTP error codes
    come back as a response, not an exception, so callers can map them."""

    def __init__(self, timeout: float = 300.0) -> None:
        self._timeout = timeout

    def request(
        self, method: str, url: str, headers: dict[str, str], body: bytes | None = None
    ) -> HttpResponse:
        req = urllib.request.Request(url, data=body, method=method, headers=headers)  # noqa: S310
        try:
            with urllib.request.urlopen(req, timeout=self._timeout) as resp:  # noqa: S310
                return HttpResponse(
                    resp.status, resp.read(), {k.lower(): v for k, v in resp.headers.items()}
                )
        except urllib.error.HTTPError as exc:
            return HttpResponse(
                exc.code, exc.read(), {k.lower(): v for k, v in exc.headers.items()}
            )
