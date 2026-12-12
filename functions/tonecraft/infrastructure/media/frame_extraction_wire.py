"""Wire contract for the Cloud Run ffmpeg last-frame extraction route.

The Functions runtime has no ffmpeg (ADR-0002), so the scene-extension fallback's
``VideoFrameExtractorPort`` is bound to ``RemoteVideoFrameExtractor``, which POSTs
a video clip to the Cloud Run render image. Both sides import these two pure
functions so the JSON request shape has exactly one definition:

- the **client** (``RemoteVideoFrameExtractor``) calls ``video_to_payload``,
- the **server** (``infra/cloudrun/server.py``) calls ``payload_to_video`` and
  runs ``FfmpegVideoFrameExtractor`` on the reconstructed clip.

The clip travels inline as base64; the extracted still image comes back as the
raw HTTP response body, not through here. Pure stdlib — no HTTP, no SDKs — so it
imports cleanly inside both the Functions package and the slim render image.
"""

from __future__ import annotations

import base64
from collections.abc import Mapping

from ...domain.entities.media import FetchedMedia

# Bump when the JSON shape changes incompatibly; the server rejects a mismatch.
WIRE_VERSION = 1


def video_to_payload(video: FetchedMedia) -> dict[str, object]:
    """Serialize a clip to a JSON-able dict (bytes -> base64)."""
    return {
        "wireVersion": WIRE_VERSION,
        "video": {
            "mimeType": video.mime_type,
            "dataB64": base64.b64encode(video.data).decode("ascii"),
        },
    }


def payload_to_video(payload: Mapping[str, object]) -> FetchedMedia:
    """Reconstruct the clip from the wire dict. Raises ``ValueError`` on a
    malformed or version-mismatched payload (the server maps that to HTTP 400)."""
    version = payload.get("wireVersion")
    if isinstance(version, bool) or not isinstance(version, int):
        raise ValueError("wireVersion must be an integer.")
    if version != WIRE_VERSION:
        raise ValueError(
            f"Unsupported frame-extraction wire version {version} "
            f"(expected {WIRE_VERSION})."
        )
    video = payload.get("video")
    if not isinstance(video, Mapping):
        raise ValueError("video must be an object.")
    data_b64 = video.get("dataB64")
    if not isinstance(data_b64, str):
        raise ValueError("video.dataB64 must be a base64 string.")
    try:
        data = base64.b64decode(data_b64, validate=True)
    except Exception as exc:  # noqa: BLE001 - any decode error maps to HTTP 400
        raise ValueError("video.dataB64 is not valid base64.") from exc
    mime = video.get("mimeType")
    return FetchedMedia(
        data=data,
        mime_type=mime if isinstance(mime, str) else "video/mp4",
    )
