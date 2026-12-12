"""VideoFrameExtractorPort implementations.

``FfmpegVideoFrameExtractor`` grabs the final rendered frame of a clip with
ffmpeg (``-sseof`` seeks from the end, ``-update 1`` keeps overwriting so the
last decoded frame survives). Like ``FfmpegMediaAssembler`` it needs an ffmpeg
binary and runs on the Cloud Run render image (ADR-0002); the Functions runtime
has none, so in production the extractor is ``RemoteVideoFrameExtractor``, which
POSTs the clip to that same service's ``/extract-last-frame`` route. The in-process
path is covered via ``FakeVideoFrameExtractor`` (no ffmpeg in CI).
"""

from __future__ import annotations

import json
import os
import subprocess  # noqa: S404 - ffmpeg is a trusted, fixed-arg local binary
import tempfile
import urllib.error
import urllib.request
from collections.abc import Callable, Mapping
from pathlib import Path

from ...domain.entities.media import FetchedMedia, GeneratedImage
from ...domain.ports import VideoFrameExtractorPort
from .frame_extraction_wire import video_to_payload

_LOCAL_MODEL = "ffmpeg-lastframe"
_REMOTE_MODEL = "ffmpeg-lastframe-cloudrun"

# (url, body, headers, timeout) -> (status_code, response_bytes, content_type)
Transport = Callable[[str, bytes, Mapping[str, str], float], tuple[int, bytes, str]]


class FfmpegVideoFrameExtractor(VideoFrameExtractorPort):  # pragma: no cover - needs ffmpeg
    def extract_last_frame(self, video: FetchedMedia) -> GeneratedImage:
        with tempfile.TemporaryDirectory(prefix="tonecraft_lastframe_") as work:
            root = Path(work)
            src = root / "clip.bin"
            src.write_bytes(video.data)
            out = root / "last_frame.png"
            # -sseof -1: seek to 1s before the end; -update 1 overwrites so only
            # the final decoded frame remains. Robust even for very short clips.
            self._run(
                [
                    "ffmpeg", "-y", "-sseof", "-1", "-i", str(src),
                    "-update", "1", "-q:v", "2", "-frames:v", "1",
                    "-f", "image2", str(out),
                ]
            )
            if not out.exists():  # fallback: decode from the start, keep the last
                self._run(
                    [
                        "ffmpeg", "-y", "-i", str(src),
                        "-update", "1", "-q:v", "2", "-f", "image2", str(out),
                    ]
                )
            return GeneratedImage(
                data=out.read_bytes(), mime_type="image/png", model=_LOCAL_MODEL
            )

    @staticmethod
    def _run(args: list[str]) -> None:
        subprocess.run(  # noqa: S603 - fixed arg vector, no shell
            args,
            check=True,
            capture_output=True,
            timeout=120,
            env={**os.environ, "AV_LOG_FORCE_NOCOLOR": "1"},
        )


class RemoteVideoFrameExtractor(VideoFrameExtractorPort):
    """POSTs a clip to the Cloud Run render service's ``/extract-last-frame``
    route and returns the extracted still as domain image bytes. Bound whenever
    ``ASSEMBLY_SERVICE_URL`` is set (see ``container.py``). The transport is
    injectable so the adapter is unit-tested without a live server; the default
    uses stdlib ``urllib``. ``token_provider`` mints the OIDC token a private
    Cloud Run service needs (``None`` for the local/emulator path)."""

    def __init__(
        self,
        service_url: str,
        *,
        transport: Transport | None = None,
        timeout: float = 120.0,
        token_provider: Callable[[str], str] | None = None,
    ) -> None:
        self._root = service_url.rstrip("/")
        self._endpoint = f"{self._root}/extract-last-frame"
        self._transport = transport or _urllib_post
        self._timeout = timeout
        self._token_provider = token_provider

    def extract_last_frame(self, video: FetchedMedia) -> GeneratedImage:
        body = json.dumps(video_to_payload(video)).encode("utf-8")
        headers: dict[str, str] = {
            "Content-Type": "application/json",
            "Accept": "image/png",
        }
        if self._token_provider is not None:
            headers["Authorization"] = f"Bearer {self._token_provider(self._root)}"

        status, content, content_type = self._transport(
            self._endpoint, body, headers, self._timeout
        )
        if status != 200:
            raise RuntimeError(
                f"Frame-extraction service returned HTTP {status}: {content[:200]!r}"
            )
        return GeneratedImage(
            data=content,
            mime_type=content_type or "image/png",
            model=_REMOTE_MODEL,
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
