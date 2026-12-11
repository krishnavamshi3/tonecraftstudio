"""ProbeAudioUseCase: read an uploaded asset back and return its metadata."""

from __future__ import annotations

from tonecraft.application.audio.probe_audio_use_case import (
    ProbeAudioRequest,
    ProbeAudioUseCase,
)
from tonecraft.domain.entities.audio import AudioMetadata
from tonecraft.domain.failures import (
    NotFoundFailure,
    ProviderFailure,
    ValidationFailure,
)
from tonecraft.domain.result import Err, Ok
from tonecraft.infrastructure.media.fakes import FakeAudioProbe, InMemoryMediaFetch


def _build(*, media_fail=False, probe_fail=False, metadata=None):
    media = InMemoryMediaFetch(fail=media_fail, mime_type="audio/mpeg")
    probe = FakeAudioProbe(metadata=metadata, fail=probe_fail)
    return ProbeAudioUseCase(media, probe), media, probe


def test_blank_url_is_validation_error():
    use_case, _, _ = _build()
    result = use_case.execute(ProbeAudioRequest(audio_url="   "))
    assert isinstance(result, Err)
    assert isinstance(result.failure, ValidationFailure)


def test_missing_asset_is_not_found():
    use_case, _, _ = _build(media_fail=True)
    result = use_case.execute(ProbeAudioRequest(audio_url="https://cdn/x.mp3"))
    assert isinstance(result, Err)
    assert isinstance(result.failure, NotFoundFailure)


def test_probe_failure_is_provider_error():
    use_case, _, _ = _build(probe_fail=True)
    result = use_case.execute(ProbeAudioRequest(audio_url="https://cdn/x.mp3"))
    assert isinstance(result, Err)
    assert isinstance(result.failure, ProviderFailure)


def test_success_returns_metadata():
    meta = AudioMetadata(
        duration_sec=37.5, mime_type="audio/mpeg", sample_rate=48000, channels=2
    )
    use_case, media, _ = _build(metadata=meta)
    result = use_case.execute(
        ProbeAudioRequest(audio_url="https://cdn/song.mp3", mime_type="audio/mpeg")
    )
    assert isinstance(result, Ok)
    assert result.value.duration_sec == 37.5
    assert result.value.sample_rate == 48000
    assert media.last_url == "https://cdn/song.mp3"
    assert result.value.to_contract()["durationSec"] == 37.5
