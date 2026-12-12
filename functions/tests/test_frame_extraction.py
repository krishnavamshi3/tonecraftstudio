"""Frame-extraction wire contract + RemoteVideoFrameExtractor.

The wire round-trips a clip (bytes -> base64 -> bytes) and rejects a version
mismatch. The remote extractor POSTs the clip to the Cloud Run
``/extract-last-frame`` route and maps the PNG response to a GeneratedImage,
raising on non-200. An injected transport means no live server is needed.
"""

from __future__ import annotations

import json
from collections.abc import Mapping

import pytest

from tonecraft.domain.entities.media import FetchedMedia
from tonecraft.infrastructure.media.frame_extraction_wire import (
    WIRE_VERSION,
    payload_to_video,
    video_to_payload,
)
from tonecraft.infrastructure.media.frame_extractor import RemoteVideoFrameExtractor


def test_wire_round_trips_clip_bytes():
    clip = FetchedMedia(data=b"\x00\x01rawclip\xff", mime_type="video/mp4")
    restored = payload_to_video(video_to_payload(clip))
    assert restored == clip


def test_wire_rejects_version_mismatch():
    payload = video_to_payload(FetchedMedia(data=b"x", mime_type="video/mp4"))
    payload["wireVersion"] = WIRE_VERSION + 1
    with pytest.raises(ValueError, match="wire version"):
        payload_to_video(payload)


def test_wire_rejects_malformed_base64():
    with pytest.raises(ValueError, match="base64"):
        payload_to_video({"wireVersion": WIRE_VERSION, "video": {"dataB64": "!!!"}})


class _RecordingTransport:
    def __init__(self, *, status: int = 200, content: bytes = b"PNGBYTES") -> None:
        self._status = status
        self._content = content
        self.url: str | None = None
        self.headers: Mapping[str, str] | None = None
        self.sent_clip: FetchedMedia | None = None

    def __call__(
        self, url: str, body: bytes, headers: Mapping[str, str], timeout: float
    ) -> tuple[int, bytes, str]:
        self.url = url
        self.headers = headers
        self.sent_clip = payload_to_video(json.loads(body.decode("utf-8")))
        return self._status, self._content, "image/png"


def _clip() -> FetchedMedia:
    return FetchedMedia(data=b"clip-bytes", mime_type="video/mp4")


def test_posts_clip_to_extract_endpoint_and_returns_image():
    transport = _RecordingTransport(content=b"LAST-FRAME-PNG")
    extractor = RemoteVideoFrameExtractor(
        "https://render-xyz.run.app/", transport=transport
    )

    frame = extractor.extract_last_frame(_clip())

    assert transport.url == "https://render-xyz.run.app/extract-last-frame"
    assert transport.headers is not None
    assert transport.headers["Accept"] == "image/png"
    assert transport.sent_clip == _clip()
    assert frame.data == b"LAST-FRAME-PNG"
    assert frame.mime_type == "image/png"
    assert frame.model == "ffmpeg-lastframe-cloudrun"


def test_non_200_raises():
    transport = _RecordingTransport(status=500, content=b"boom")
    extractor = RemoteVideoFrameExtractor(
        "https://render.run.app", transport=transport
    )
    with pytest.raises(RuntimeError, match="HTTP 500"):
        extractor.extract_last_frame(_clip())


def test_token_provider_sets_authorization_header():
    transport = _RecordingTransport()
    extractor = RemoteVideoFrameExtractor(
        "https://render.run.app",
        transport=transport,
        token_provider=lambda audience: f"id-token-for-{audience}",
    )
    extractor.extract_last_frame(_clip())
    assert transport.headers is not None
    assert (
        transport.headers["Authorization"]
        == "Bearer id-token-for-https://render.run.app"
    )
