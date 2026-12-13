"""GenerateSceneVoiceoverUseCase: who-says-what validation, distinct voices,
server-side attach, never-pay-twice."""

from __future__ import annotations

from tonecraft.application.audio.generate_scene_voiceover_use_case import (
    GenerateSceneVoiceoverUseCase,
    SceneVoiceoverRequest,
)
from tonecraft.application.audio.generate_voiceover_use_case import (
    GenerateVoiceoverUseCase,
)
from tonecraft.domain.entities.authenticated_user import AuthenticatedUser
from tonecraft.domain.failures import (
    ConflictFailure,
    PermissionFailure,
    ProviderFailure,
    ValidationFailure,
)
from tonecraft.domain.result import Err, Ok
from tonecraft.infrastructure.ai.fakes.audio_gen_fakes import FakeVoiceover
from tonecraft.infrastructure.media.fakes import FakeAudioProbe
from tonecraft.infrastructure.persistence.fakes import (
    InMemoryLedger,
    InMemoryScenePersistence,
)
from tonecraft.infrastructure.storage.fakes import InMemoryAudioStorage

USER = AuthenticatedUser("uid-1", "creator@example.com", True)
CAST = ("Mimi", "Father")
SCRIPT = (
    "Narrator: Wait! Let us put it in the right place!\n"
    "Mimi [excited]: Yay! Red goes in the red basket!\n"
    "Father: Well done, Mimi."
)


def _build(*, fail=False):
    tts = FakeVoiceover(fail=fail)
    storage = InMemoryAudioStorage()
    ledger = InMemoryLedger()
    scenes = InMemoryScenePersistence()
    scenes.add_scene("p1", "scene_1", owner_id="uid-1")
    tts_use_case = GenerateVoiceoverUseCase(tts, storage, FakeAudioProbe(), ledger)
    return GenerateSceneVoiceoverUseCase(tts_use_case, scenes), tts, scenes, ledger


def _req(**kw):
    base = dict(
        project_id="p1",
        scene_id="scene_1",
        script=SCRIPT,
        cast=CAST,
        scene_duration_sec=8,
    )
    base.update(kw)
    return SceneVoiceoverRequest(**base)


def test_multi_speaker_scene_gives_each_speaker_a_distinct_voice_and_style():
    use_case, tts, scenes, ledger = _build()
    result = use_case.execute(_req(voices=(("Mimi", "Puck"),)), USER)
    assert isinstance(result, Ok)
    sent = tts.last_request
    assert sent is not None and sent.is_multi_speaker
    voices = dict(sent.speaker_voices)
    assert set(voices) == {"Narrator", "Mimi", "Father"}
    assert len(set(voices.values())) == 3  # distinct
    assert voices["Mimi"] == "Puck"  # the creator's choice wins
    assert [(t.speaker, t.style) for t in sent.turns][1] == ("Mimi", "excited")
    assert result.value.credits_used == 4 and ledger.entries[0].credits == 4
    assert result.value.voices == tuple(voices.items())


def test_single_speaker_uses_the_cheap_single_voice_model():
    use_case, tts, _, _ = _build()
    result = use_case.execute(_req(script="Narrator: Once upon a time."), USER)
    assert isinstance(result, Ok)
    assert result.value.credits_used == 2
    assert tts.last_request is not None and not tts.last_request.is_multi_speaker


def test_result_is_attached_to_the_scene_by_the_server():
    use_case, _, scenes, _ = _build()
    result = use_case.execute(_req(), USER)
    assert isinstance(result, Ok)
    doc = scenes.voiceovers[("p1", "scene_1")]
    assert doc["status"] == "ready"
    assert doc["url"] == result.value.url
    assert "Mimi [excited]: Yay!" in doc["text"]
    assert doc["durationSec"] == result.value.duration_sec


def test_unknown_speaker_is_refused_before_any_call_or_charge():
    use_case, tts, scenes, ledger = _build()
    result = use_case.execute(_req(script="Grandma: Hello"), USER)
    assert isinstance(result, Err) and isinstance(result.failure, ValidationFailure)
    assert "Grandma" in result.failure.message
    assert tts.last_request is None and ledger.entries == []
    assert ("p1", "scene_1") not in scenes.voiceovers


def test_a_line_with_no_speaker_is_refused():
    use_case, tts, _, _ = _build()
    result = use_case.execute(_req(script="Narrator: Hi\nwho is this"), USER)
    assert isinstance(result, Err) and "no speaker" in result.failure.message
    assert tts.last_request is None


def test_same_script_again_is_free_and_does_not_call_tts():
    use_case, tts, _, ledger = _build()
    use_case.execute(_req(), USER)
    tts.last_request = None
    again = use_case.execute(_req(), USER)
    assert isinstance(again, Ok) and again.value.already_ready
    assert again.value.credits_used == 0
    assert tts.last_request is None and len(ledger.entries) == 1


def test_edited_script_regenerates_and_force_rerenders():
    use_case, tts, _, ledger = _build()
    use_case.execute(_req(), USER)
    edited = use_case.execute(_req(script="Narrator: A new line."), USER)
    assert isinstance(edited, Ok) and not edited.value.already_ready
    forced = use_case.execute(_req(script="Narrator: A new line.", force=True), USER)
    assert isinstance(forced, Ok) and not forced.value.already_ready
    assert len(ledger.entries) == 3


def test_in_progress_returns_conflict_and_stale_run_is_reclaimed():
    use_case, _, scenes, _ = _build()
    scenes.voiceovers[("p1", "scene_1")] = {
        "ownerId": "uid-1",
        "status": "generating",
        "updatedAt": scenes.now,
    }
    busy = use_case.execute(_req(), USER)
    assert isinstance(busy, Err) and isinstance(busy.failure, ConflictFailure)
    scenes.now += 700  # past the stale cutoff
    again = use_case.execute(_req(), USER)
    assert isinstance(again, Ok)


def test_tts_failure_releases_the_claim_and_bills_nothing():
    use_case, _, scenes, ledger = _build(fail=True)
    result = use_case.execute(_req(), USER)
    assert isinstance(result, Err) and isinstance(result.failure, ProviderFailure)
    assert scenes.voiceovers[("p1", "scene_1")]["status"] == "error"
    assert ledger.entries == []


def test_other_owners_scene_is_forbidden():
    use_case, tts, _, _ = _build()
    other = AuthenticatedUser("uid-2", "x@example.com", True)
    result = use_case.execute(_req(), other)
    assert isinstance(result, Err) and isinstance(result.failure, PermissionFailure)
    assert tts.last_request is None


def test_persistence_failure_does_not_lose_the_billed_audio():
    use_case, _, scenes, _ = _build()
    scenes.fail_saves = True
    result = use_case.execute(_req(), USER)
    assert isinstance(result, Ok) and result.value.url


def test_fits_scene_flag_warns_when_the_voice_overruns_the_clip():
    use_case, _, _, _ = _build()
    # The fake TTS speaks for 12 s.
    over = use_case.execute(_req(scene_duration_sec=8), USER)
    assert isinstance(over, Ok) and over.value.fits_scene is False
    ok = use_case.execute(_req(script="Narrator: Short.", scene_duration_sec=20), USER)
    assert isinstance(ok, Ok) and ok.value.fits_scene is True
