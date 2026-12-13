"""Wire contract between RemoteMediaAssembler and the Cloud Run render service:
spec_to_payload / payload_to_spec must round-trip an AssemblySpec losslessly and
reject malformed input (the server maps a ValueError to HTTP 400)."""

from __future__ import annotations

import base64

import pytest

from tonecraft.domain.entities.media import FetchedMedia
from tonecraft.domain.ports import AssemblySegment, AssemblySpec, AssemblyVoiceover
from tonecraft.infrastructure.media.assembly_wire import (
    WIRE_VERSION,
    payload_to_spec,
    spec_to_payload,
)


def _spec(*, srt: str | None = None) -> AssemblySpec:
    return AssemblySpec(
        segments=(
            AssemblySegment(
                index=1,
                media=FetchedMedia(data=b"\x00\x01clip-bytes\xff", mime_type="video/mp4"),
                is_still=False,
                duration_sec=8,
                audio_start_sec=0,
            ),
            AssemblySegment(
                index=2,
                media=FetchedMedia(data=b"png-still", mime_type="image/png"),
                is_still=True,
                duration_sec=5,
                audio_start_sec=8,
            ),
        ),
        audio=FetchedMedia(data=b"master-audio\x00", mime_type="audio/mpeg"),
        target_width=1280,
        target_height=720,
        fps=24,
        srt=srt,
        subtitle_font_size=22,
        subtitle_margin_v=42,
    )


def test_round_trips_losslessly():
    original = _spec(srt="1\n00:00:00,000 --> 00:00:08,000\ntwinkle\n")
    restored = payload_to_spec(spec_to_payload(original))
    assert restored == original


def test_round_trips_without_subtitles():
    original = _spec(srt=None)
    restored = payload_to_spec(spec_to_payload(original))
    assert restored == original
    assert restored.srt is None


def test_payload_is_json_safe_base64():
    payload = spec_to_payload(_spec())
    audio = payload["audio"]
    assert isinstance(audio, dict)
    # Bytes are base64 strings (JSON-safe), decoding back to the originals.
    assert base64.b64decode(audio["dataB64"]) == b"master-audio\x00"
    # No mix attached => still the v1 shape an older render service understands.
    assert payload["wireVersion"] == 1
    assert "voiceovers" not in payload and "music" not in payload


def test_rejects_wrong_wire_version():
    payload = spec_to_payload(_spec())
    payload["wireVersion"] = 999
    with pytest.raises(ValueError, match="wire version"):
        payload_to_spec(payload)


def test_rejects_non_base64_media():
    payload = spec_to_payload(_spec())
    payload["audio"] = {"mimeType": "audio/mpeg", "dataB64": "not valid base64!!"}
    with pytest.raises(ValueError, match="base64"):
        payload_to_spec(payload)


def test_rejects_missing_integer_field():
    payload = spec_to_payload(_spec())
    del payload["targetWidth"]
    with pytest.raises(ValueError, match="targetWidth"):
        payload_to_spec(payload)


def test_wire_round_trips_a_spec_without_master_audio():
    spec = _spec()
    spec = AssemblySpec(
        segments=spec.segments,
        audio=None,
        target_width=spec.target_width,
        target_height=spec.target_height,
    )
    assert payload_to_spec(spec_to_payload(spec)).audio is None


def _mixed_spec() -> AssemblySpec:
    base = _spec()
    return AssemblySpec(
        segments=base.segments,
        audio=None,
        target_width=base.target_width,
        target_height=base.target_height,
        voiceovers=(
            AssemblyVoiceover(FetchedMedia(b"vo-1", "audio/mpeg"), 0.0, 8.0, 6.5),
            AssemblyVoiceover(FetchedMedia(b"vo-2", "audio/mpeg"), 8.0, 8.0, 7.25),
        ),
        music=FetchedMedia(b"music-bed", "audio/mpeg"),
    )


def test_a_mix_round_trips_and_is_stamped_v2():
    spec = _mixed_spec()
    payload = spec_to_payload(spec)
    assert payload["wireVersion"] == WIRE_VERSION == 2
    assert payload_to_spec(payload) == spec


def test_an_old_render_service_would_refuse_a_mix_instead_of_dropping_it():
    # The mix payload carries a version an older service rejects (HTTP 400), so a
    # voice-over can never be silently missing from the exported video.
    assert spec_to_payload(_mixed_spec())["wireVersion"] != 1


def test_rejects_a_malformed_voiceover_entry():
    payload = spec_to_payload(_mixed_spec())
    payload["voiceovers"] = [{"startSec": "soon", "slotSec": 8, "durationSec": 6, "media": {}}]
    with pytest.raises(ValueError):
        payload_to_spec(payload)
