"""Remote implementation of MediaAssemblyPort: POSTs a resolved AssemblySpec to
the Cloud Run ffmpeg render service and returns the rendered MP4 as domain bytes.

Bound in place of ``FfmpegMediaAssembler`` whenever ``ASSEMBLY_SERVICE_URL`` is
set (see ``container.py``); the Functions runtime itself has no ffmpeg binary
(ADR-0002). The HTTP call is confined to this adapter — the use case still
depends only on the port, so the domain stays pure.

The transport is injectable so the adapter is unit-tested without a live server;
the default uses stdlib ``urllib`` (no extra runtime dependency). ``token_provider``,
when supplied, mints the OIDC identity token a private Cloud Run service requires;
it is left ``None`` for the local/emulator path.
"""

from __future__ import annotations

import json
import urllib.error
import urllib.request
from collections.abc import Callable, Mapping

from ...domain.entities.media import GeneratedVideo
from ...domain.ports import AssemblySpec, MediaAssemblyPort
from .assembly_wire import spec_to_payload

_MODEL = "ffmpeg-cloudrun"

# (url, body, headers, timeout) -> (status_code, response_bytes, content_type)
Transport = Callable[[str, bytes, Mapping[str, str], float], tuple[int, bytes, str]]


class RemoteMediaAssembler(MediaAssemblyPort):
    def __init__(
        self,
        service_url: str,
        *,
        transport: Transport | None = None,
        timeout: float = 600.0,
        token_provider: Callable[[str], str] | None = None,
    ) -> None:
        self._root = service_url.rstrip("/")
        self._endpoint = f"{self._root}/assemble"
        self._transport = transport or _urllib_post
        self._timeout = timeout
        self._token_provider = token_provider

    def assemble(self, spec: AssemblySpec) -> GeneratedVideo:
        body = json.dumps(spec_to_payload(spec)).encode("utf-8")
        headers: dict[str, str] = {
            "Content-Type": "application/json",
            "Accept": "video/mp4",
        }
        if self._token_provider is not None:
            headers["Authorization"] = f"Bearer {self._token_provider(self._root)}"

        status, content, content_type = self._transport(
            self._endpoint, body, headers, self._timeout
        )
        if status != 200:
            raise RuntimeError(
                f"Assembly service returned HTTP {status}: {content[:200]!r}"
            )
        return GeneratedVideo(
            data=content,
            mime_type=content_type or "video/mp4",
            model=_MODEL,
        )


def _urllib_post(
    url: str, body: bytes, headers: Mapping[str, str], timeout: float
) -> tuple[int, bytes, str]:
    request = urllib.request.Request(  # noqa: S310 - operator-set service URL, http(s) only
        url, data=body, headers=dict(headers), method="POST"
    )
    try:
        with urllib.request.urlopen(request, timeout=timeout) as resp:  # noqa: S310
            return resp.status, resp.read(), resp.headers.get_content_type()
    except urllib.error.HTTPError as exc:
        content = exc.read() if exc.fp is not None else b""
        content_type = exc.headers.get_content_type() if exc.headers else ""
        return exc.code, content, content_type
