"""Wire contract for the Cloud Run ffmpeg render service.

The Functions runtime has no ffmpeg (ADR-0002), so AssembleVideoUseCase's
``MediaAssemblyPort`` is bound to ``RemoteMediaAssembler``, which POSTs a
fully-resolved ``AssemblySpec`` to the Cloud Run render image. Both sides import
these two pure functions so the JSON shape has exactly one definition:

- the **client** (``RemoteMediaAssembler``) calls ``spec_to_payload``,
- the **server** (``infra/cloudrun/server.py``) calls ``payload_to_spec`` and
  runs ``FfmpegMediaAssembler`` on the reconstructed spec.

Media bytes travel inline as base64 (the ``AssemblySpec`` already attaches every
clip/still/audio inline as bytes); the rendered MP4 comes back as the raw HTTP
response body, not through here. Pure stdlib — no HTTP, no SDKs — so it imports
cleanly inside both the Functions package and the slim render image.
"""

from __future__ import annotations

import base64
from collections.abc import Mapping, Sequence
from typing import cast

from ...domain.entities.media import FetchedMedia
from ...domain.ports import AssemblySegment, AssemblySpec

# Bump when the JSON shape changes incompatibly; the server rejects a mismatch.
WIRE_VERSION = 1


def spec_to_payload(spec: AssemblySpec) -> dict[str, object]:
    """Serialize a resolved AssemblySpec to a JSON-able dict (bytes -> base64)."""
    return {
        "wireVersion": WIRE_VERSION,
        "targetWidth": spec.target_width,
        "targetHeight": spec.target_height,
        "fps": spec.fps,
        "srt": spec.srt,
        "subtitleFontSize": spec.subtitle_font_size,
        "subtitleMarginV": spec.subtitle_margin_v,
        "audio": _media_to_wire(spec.audio) if spec.audio is not None else None,
        "segments": [
            {
                "index": seg.index,
                "isStill": seg.is_still,
                "durationSec": seg.duration_sec,
                "audioStartSec": seg.audio_start_sec,
                "media": _media_to_wire(seg.media),
            }
            for seg in spec.segments
        ],
    }


def payload_to_spec(payload: Mapping[str, object]) -> AssemblySpec:
    """Reconstruct an AssemblySpec from the wire dict. Raises ``ValueError`` on a
    malformed or version-mismatched payload (the server maps that to HTTP 400)."""
    version = _req_int(payload, "wireVersion")
    if version != WIRE_VERSION:
        raise ValueError(
            f"Unsupported assembly wire version {version} (expected {WIRE_VERSION})."
        )
    segments_raw = payload.get("segments")
    if not isinstance(segments_raw, Sequence) or isinstance(segments_raw, str | bytes):
        raise ValueError("segments must be a list.")
    segments = tuple(_segment_from_wire(cast("Mapping[str, object]", s)) for s in segments_raw)
    return AssemblySpec(
        segments=segments,
        audio=(
            _media_from_wire(_req_mapping(payload, "audio"))
            if payload.get("audio") is not None
            else None
        ),
        target_width=_req_int(payload, "targetWidth"),
        target_height=_req_int(payload, "targetHeight"),
        fps=_req_int(payload, "fps"),
        srt=_opt_str(payload.get("srt")),
        subtitle_font_size=_req_int(payload, "subtitleFontSize"),
        subtitle_margin_v=_req_int(payload, "subtitleMarginV"),
    )


# --- helpers ------------------------------------------------------------------
def _media_to_wire(media: FetchedMedia) -> dict[str, object]:
    return {
        "mimeType": media.mime_type,
        "dataB64": base64.b64encode(media.data).decode("ascii"),
    }


def _media_from_wire(wire: Mapping[str, object]) -> FetchedMedia:
    data_b64 = wire.get("dataB64")
    if not isinstance(data_b64, str):
        raise ValueError("media.dataB64 must be a base64 string.")
    try:
        data = base64.b64decode(data_b64, validate=True)
    except Exception as exc:  # noqa: BLE001 - any decode error maps to HTTP 400
        raise ValueError("media.dataB64 is not valid base64.") from exc
    mime = wire.get("mimeType")
    return FetchedMedia(
        data=data, mime_type=mime if isinstance(mime, str) else "application/octet-stream"
    )


def _segment_from_wire(wire: Mapping[str, object]) -> AssemblySegment:
    return AssemblySegment(
        index=_req_int(wire, "index"),
        media=_media_from_wire(_req_mapping(wire, "media")),
        is_still=bool(wire.get("isStill")),
        duration_sec=_req_int(wire, "durationSec"),
        audio_start_sec=_req_int(wire, "audioStartSec"),
    )


def _req_int(wire: Mapping[str, object], key: str) -> int:
    value = wire.get(key)
    if isinstance(value, bool) or not isinstance(value, int):
        raise ValueError(f"{key} must be an integer.")
    return value


def _req_mapping(wire: Mapping[str, object], key: str) -> Mapping[str, object]:
    value = wire.get(key)
    if not isinstance(value, Mapping):
        raise ValueError(f"{key} must be an object.")
    return cast("Mapping[str, object]", value)


def _opt_str(value: object) -> str | None:
    if value is None:
        return None
    if not isinstance(value, str):
        raise ValueError("srt must be a string or null.")
    return value
