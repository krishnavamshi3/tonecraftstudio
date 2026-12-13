"""GenerateBackgroundMusicUseCase: instrumental bed prompt, server-side attach,
never-pay-twice, ownership."""

from __future__ import annotations

from tonecraft.application.audio.generate_background_music_use_case import (
    BackgroundMusicRequest,
    GenerateBackgroundMusicUseCase,
    build_music_prompt,
    canonical_prompt,
)
from tonecraft.domain.entities.authenticated_user import AuthenticatedUser
from tonecraft.domain.failures import (
    ConflictFailure,
    PermissionFailure,
    ProviderFailure,
    ValidationFailure,
)
from tonecraft.domain.result import Err, Ok
from tonecraft.infrastructure.ai.fakes.audio_gen_fakes import FakeMusicGeneration
from tonecraft.infrastructure.media.fakes import FakeAudioProbe
from tonecraft.infrastructure.persistence.fakes import (
    InMemoryLedger,
    InMemoryScenePersistence,
)
from tonecraft.infrastructure.storage.fakes import InMemoryAudioStorage

USER = AuthenticatedUser("uid-1", "creator@example.com", True)
PROMPT = "Upbeat playful ukulele and light percussion, sunny and curious"


def _build(*, fail=False):
    music = FakeMusicGeneration(fail=fail)
    storage = InMemoryAudioStorage()
    ledger = InMemoryLedger()
    scenes = InMemoryScenePersistence()
    scenes.add_project("p1", owner_id="uid-1")
    uc = GenerateBackgroundMusicUseCase(music, storage, FakeAudioProbe(), ledger, scenes)
    return uc, music, scenes, ledger


def _req(**kw):
    base = dict(project_id="p1", prompt=PROMPT, project_title="Red teddy")
    base.update(kw)
    return BackgroundMusicRequest(**base)


def test_prompt_is_forced_instrumental_with_a_hook_and_room_for_a_narrator():
    text = build_music_prompt("  Upbeat   ukulele \n")
    assert text.startswith("Upbeat ukulele")  # whitespace normalised
    assert "no vocals" in text and "first two seconds" in text
    assert "narrator can speak over it" in text


def test_generates_stores_bills_and_attaches_to_the_project():
    uc, music, scenes, ledger = _build()
    result = uc.execute(_req(), USER)
    assert isinstance(result, Ok)
    assert result.value.audio.credits_used == 6 and not result.value.already_ready
    assert music.last_request is not None
    assert "no vocals" in music.last_request.lyrics
    doc = scenes.music["p1"]
    assert doc["status"] == "ready" and doc["url"] == result.value.audio.url
    assert doc["text"] == canonical_prompt(PROMPT) and doc["durationSec"] == 30.0
    assert [e.credits for e in ledger.entries] == [6]
    assert "Background Music" in ledger.entries[0].action


def test_an_identical_prompt_is_reused_for_zero_credits():
    uc, music, _scenes, ledger = _build()
    first = uc.execute(_req(), USER)
    music.last_request = None
    again = uc.execute(_req(prompt="  " + PROMPT + "  "), USER)
    assert isinstance(first, Ok) and isinstance(again, Ok)
    assert again.value.already_ready and again.value.audio.credits_used == 0
    assert again.value.audio.url == first.value.audio.url
    assert music.last_request is None and len(ledger.entries) == 1


def test_an_edited_prompt_or_force_regenerates():
    uc, _music, _scenes, ledger = _build()
    uc.execute(_req(), USER)
    uc.execute(_req(prompt=PROMPT + ", with a gentle bass"), USER)
    uc.execute(_req(prompt=PROMPT + ", with a gentle bass", force=True), USER)
    assert len(ledger.entries) == 3


def test_a_second_request_while_generating_is_a_conflict():
    uc, _music, scenes, _ledger = _build()
    scenes.music["p1"] = {"ownerId": "uid-1", "status": "generating", "updatedAt": scenes.now}
    result = uc.execute(_req(), USER)
    assert isinstance(result, Err) and isinstance(result.failure, ConflictFailure)


def test_a_crashed_generation_is_retried_after_the_stale_window():
    uc, _music, scenes, _ledger = _build()
    scenes.music["p1"] = {
        "ownerId": "uid-1",
        "status": "generating",
        "updatedAt": scenes.now - 3600,
    }
    assert isinstance(uc.execute(_req(), USER), Ok)


def test_failure_releases_the_claim_and_bills_nothing():
    uc, _music, scenes, ledger = _build(fail=True)
    result = uc.execute(_req(), USER)
    assert isinstance(result, Err) and isinstance(result.failure, ProviderFailure)
    assert scenes.music["p1"]["status"] == "error"
    assert ledger.entries == []


def test_failed_regeneration_keeps_the_previous_track():
    uc, music, scenes, _ledger = _build()
    uc.execute(_req(), USER)
    music._fail = True  # noqa: SLF001 - flip the fake to fail
    result = uc.execute(_req(prompt="something else entirely"), USER)
    assert isinstance(result, Err)
    assert scenes.music["p1"]["status"] == "ready" and scenes.music["p1"]["url"]


def test_another_users_project_is_refused_without_spending():
    uc, music, _scenes, ledger = _build()
    other = AuthenticatedUser("uid-2", "x@example.com", True)
    result = uc.execute(_req(), other)
    assert isinstance(result, Err) and isinstance(result.failure, PermissionFailure)
    assert music.last_request is None and ledger.entries == []


def test_empty_or_too_long_prompts_are_rejected_before_anything_happens():
    uc, music, scenes, _ledger = _build()
    for bad in ("   ", "x" * 1001):
        result = uc.execute(_req(prompt=bad), USER)
        assert isinstance(result, Err) and isinstance(result.failure, ValidationFailure)
    assert music.last_request is None and "p1" not in scenes.music


def test_a_save_failure_after_billing_still_returns_the_track():
    uc, _music, scenes, ledger = _build()
    scenes.fail_saves = True
    result = uc.execute(_req(), USER)
    assert isinstance(result, Ok) and result.value.audio.url
    assert len(ledger.entries) == 1
