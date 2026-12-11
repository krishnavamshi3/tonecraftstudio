"""GenerateVoiceoverUseCase: TTS model/voice selection, credits, storage, ledger."""

from __future__ import annotations

from tonecraft.application.audio.generate_voiceover_use_case import (
    GenerateVoiceoverRequest,
    GenerateVoiceoverUseCase,
)
from tonecraft.domain.entities.authenticated_user import AuthenticatedUser
from tonecraft.domain.failures import ProviderFailure, ValidationFailure
from tonecraft.domain.result import Err, Ok
from tonecraft.infrastructure.ai.fakes.audio_gen_fakes import FakeVoiceover
from tonecraft.infrastructure.media.fakes import FakeAudioProbe
from tonecraft.infrastructure.persistence.fakes import InMemoryLedger
from tonecraft.infrastructure.storage.fakes import InMemoryAudioStorage

USER = AuthenticatedUser("uid-1", "creator@example.com", True)


def _build(*, fail=False):
    tts = FakeVoiceover(fail=fail)
    storage = InMemoryAudioStorage()
    probe = FakeAudioProbe()
    ledger = InMemoryLedger()
    return GenerateVoiceoverUseCase(tts, storage, probe, ledger), tts, storage, ledger


def test_blank_script_is_validation_error():
    use_case, _, storage, ledger = _build()
    result = use_case.execute(GenerateVoiceoverRequest(script_text="   "), USER)
    assert isinstance(result, Err)
    assert isinstance(result.failure, ValidationFailure)
    assert storage.saved == []
    assert ledger.entries == []


def test_single_speaker_bills_two_credits_default_voice():
    use_case, tts, _, ledger = _build()
    result = use_case.execute(
        GenerateVoiceoverRequest(script_text="Once upon a time"), USER
    )
    assert isinstance(result, Ok)
    assert result.value.model_used == "gemini-3.8-flash-lite-tts"
    assert result.value.credits_used == 2
    assert tts.last_request is not None
    assert tts.last_request.voice == "Kore"
    assert ledger.entries[0].credits == 2


def test_invalid_voice_falls_back_to_kore():
    use_case, tts, _, _ = _build()
    use_case.execute(
        GenerateVoiceoverRequest(script_text="hi", voice_name="Nonsense"), USER
    )
    assert tts.last_request is not None
    assert tts.last_request.voice == "Kore"


def test_valid_custom_voice_is_used():
    use_case, tts, _, _ = _build()
    use_case.execute(
        GenerateVoiceoverRequest(script_text="hi", voice_name="Puck"), USER
    )
    assert tts.last_request is not None
    assert tts.last_request.voice == "Puck"


def test_multi_speaker_bills_four_credits():
    use_case, _, _, ledger = _build()
    result = use_case.execute(
        GenerateVoiceoverRequest(script_text="hi", multi_speaker=True), USER
    )
    assert isinstance(result, Ok)
    assert result.value.model_used == "gemini-3.8-flash-tts"
    assert result.value.credits_used == 4
    assert "Multi-Speaker" in ledger.entries[0].action


def test_provider_failure_not_billed():
    use_case, _, storage, ledger = _build(fail=True)
    result = use_case.execute(GenerateVoiceoverRequest(script_text="hi"), USER)
    assert isinstance(result, Err)
    assert isinstance(result.failure, ProviderFailure)
    assert storage.saved == []
    assert ledger.entries == []
