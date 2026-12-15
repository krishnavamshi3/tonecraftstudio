"""GenerateSongUseCase: model/credit selection, storage, duration, ledger."""

from __future__ import annotations

from tonecraft.application.audio.generate_song_use_case import (
    GenerateSongRequest,
    GenerateSongUseCase,
    build_song_prompt,
)
from tonecraft.domain.entities.authenticated_user import AuthenticatedUser
from tonecraft.domain.failures import ProviderFailure, ValidationFailure
from tonecraft.domain.result import Err, Ok
from tonecraft.infrastructure.ai.fakes.audio_gen_fakes import FakeMusicGeneration
from tonecraft.infrastructure.media.fakes import FakeAudioProbe
from tonecraft.infrastructure.persistence.fakes import InMemoryLedger
from tonecraft.infrastructure.storage.fakes import InMemoryAudioStorage

USER = AuthenticatedUser("uid-1", "creator@example.com", True)


def _build(*, fail=False, duration=30.0):
    music = FakeMusicGeneration(fail=fail, duration_sec=duration)
    storage = InMemoryAudioStorage()
    probe = FakeAudioProbe()
    ledger = InMemoryLedger()
    return (
        GenerateSongUseCase(music, storage, probe, ledger),
        music,
        storage,
        ledger,
    )


def test_build_song_prompt_includes_lyrics_and_style():
    prompt = build_song_prompt("twinkle twinkle", "jazzy")
    assert "twinkle twinkle" in prompt
    assert "jazzy" in prompt


def test_blank_lyrics_is_validation_error():
    use_case, _, storage, ledger = _build()
    result = use_case.execute(GenerateSongRequest(lyrics="  "), USER)
    assert isinstance(result, Err)
    assert isinstance(result.failure, ValidationFailure)
    assert storage.saved == []
    assert ledger.entries == []


def test_clip_bills_six_credits():
    use_case, _, storage, ledger = _build()
    result = use_case.execute(
        GenerateSongRequest(lyrics="la la", song_length="clip"), USER
    )
    assert isinstance(result, Ok)
    assert result.value.model_used == "lyria-3.5"
    assert result.value.credits_used == 6
    assert result.value.duration_sec == 30.0
    assert len(storage.saved) == 1
    assert ledger.entries[0].credits == 6


def test_full_track_bills_twelve_credits():
    use_case, _, _, ledger = _build()
    result = use_case.execute(
        GenerateSongRequest(lyrics="la la", song_length="full_track"), USER
    )
    assert isinstance(result, Ok)
    assert result.value.model_used == "lyria-3.5"
    assert result.value.credits_used == 12
    assert "Full Track" in ledger.entries[0].action


def test_provider_failure_not_billed():
    use_case, _, storage, ledger = _build(fail=True)
    result = use_case.execute(GenerateSongRequest(lyrics="la la"), USER)
    assert isinstance(result, Err)
    assert isinstance(result.failure, ProviderFailure)
    assert storage.saved == []
    assert ledger.entries == []


def test_contract_shape():
    use_case, _, _, _ = _build()
    result = use_case.execute(GenerateSongRequest(lyrics="la la"), USER)
    assert isinstance(result, Ok)
    contract = result.value.to_contract()
    assert contract["audio"]["durationSec"] == 30.0
    assert contract["creditsUsed"] == 6


def test_rhyme_short_rejects_full_track_before_calling_the_provider():
    use_case, music, storage, ledger = _build()
    result = use_case.execute(
        GenerateSongRequest(
            lyrics="la la", song_length="full_track", project_type="rhyme_short"
        ),
        USER,
    )
    assert isinstance(result, Err)
    assert isinstance(result.failure, ValidationFailure)
    assert storage.saved == [] and ledger.entries == []


def test_rhyme_short_rejects_out_of_window_song_and_does_not_bill():
    use_case, _, storage, ledger = _build(duration=135.0)
    result = use_case.execute(
        GenerateSongRequest(lyrics="la la", project_type="rhyme_short"), USER
    )
    assert isinstance(result, Err)
    assert "20-120" in result.failure.message
    assert storage.saved == [] and ledger.entries == []


def test_rhyme_short_accepts_a_30s_clip():
    use_case, _, _, ledger = _build(duration=30.0)
    result = use_case.execute(
        GenerateSongRequest(lyrics="la la", project_type="rhyme_short"), USER
    )
    assert isinstance(result, Ok)
    assert len(ledger.entries) == 1
