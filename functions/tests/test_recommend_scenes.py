# ruff: noqa: E501
"""RecommendScenesUseCase: pure normalization + the director use case."""

from __future__ import annotations

from tonecraft.application.scenes.recommend_scenes_use_case import (
    RecommendScenesRequest,
    RecommendScenesUseCase,
    normalize_scenes,
    planner_model,
    resolve_active_cast,
    resolve_total_duration,
    suggested_scene_count,
)
from tonecraft.domain.entities.authenticated_user import AuthenticatedUser
from tonecraft.domain.entities.scene import (
    CastMember,
    LipSyncIntensity,
    RawScene,
    RawSceneRecommendation,
    SectionType,
)
from tonecraft.domain.failures import ProviderFailure, ValidationFailure
from tonecraft.domain.result import Err, Ok
from tonecraft.infrastructure.ai.fakes.scene_director_fake import FakeSceneDirector
from tonecraft.infrastructure.media.fakes import InMemoryMediaFetch
from tonecraft.infrastructure.persistence.fakes import InMemoryLedger

USER = AuthenticatedUser("uid-1", "creator@example.com", True)
LUNA = CastMember(id="char_luna", name="Luna", role="Singer", style_dna="owl girl")
MILO = CastMember(id="char_milo", name="Milo", role="Friend", style_dna="bear cub")


# --- Pure helpers ------------------------------------------------------------
def test_resolve_total_duration_floors_at_6_and_defaults_32():
    assert resolve_total_duration(0) == 32
    assert resolve_total_duration(-5) == 32
    assert resolve_total_duration(3) == 6
    assert resolve_total_duration(41.4) == 41


def test_suggested_scene_count_clamped():
    assert suggested_scene_count(6) == 2  # round(0.75) -> 1, floored to 2
    assert suggested_scene_count(80) == 10
    assert suggested_scene_count(400) == 24  # capped


def test_planner_is_hydrogen_unless_neon():
    assert planner_model(None) == "gemini-4-hydrogen"
    assert planner_model("gemini-3.5-flash-lite") == "gemini-4-hydrogen"
    assert planner_model("gemini-4-neon") == "gemini-4-neon"


def test_resolve_active_cast_filters_then_falls_back():
    assert resolve_active_cast([LUNA, MILO], ["char_milo"]) == [MILO]
    # None selected -> first 4
    assert resolve_active_cast([LUNA, MILO], []) == [LUNA, MILO]


# --- Normalization -----------------------------------------------------------
def _raw(**kw) -> RawScene:
    return RawScene(**kw)


def test_scenes_are_contiguous_from_zero():
    raw = [
        _raw(start_sec=0, end_sec=8, section_type="Intro"),
        _raw(start_sec=8, end_sec=20, section_type="Verse"),  # 12s
        _raw(start_sec=20, end_sec=30, section_type="Outro"),
    ]
    scenes = normalize_scenes(raw, total_duration=30, active_cast=[LUNA], is_story=False, vocal_mode="mixed")
    assert [s.start_sec for s in scenes] == [0, 8, 20]
    assert [s.end_sec for s in scenes] == [8, 20, 30]
    # no gaps/overlaps
    for a, b in zip(scenes, scenes[1:], strict=False):
        assert a.end_sec == b.start_sec
    assert scenes[0].id == "scene_1" and scenes[0].index == 1


def test_duration_clamped_to_15_without_extend():
    raw = [_raw(start_sec=0, end_sec=40, section_type="Verse")]  # 40s -> clamp 15
    scenes = normalize_scenes(raw, total_duration=40, active_cast=[LUNA], is_story=False, vocal_mode="mixed")
    assert scenes[0].duration_sec == 15


def test_extend_caps_duration_at_10():
    raw = [
        _raw(start_sec=0, end_sec=9, section_type="Verse"),
        _raw(start_sec=9, end_sec=25, section_type="Verse", extend_previous_scene=True),
    ]
    scenes = normalize_scenes(raw, total_duration=25, active_cast=[LUNA], is_story=False, vocal_mode="mixed")
    assert scenes[1].duration_sec == 10
    assert scenes[1].extend_previous_scene is True


def test_last_scene_closes_gap_to_total():
    raw = [
        _raw(start_sec=0, end_sec=8, section_type="Intro"),
        _raw(start_sec=8, end_sec=14, section_type="Outro"),  # ends 14, total 20
    ]
    scenes = normalize_scenes(raw, total_duration=20, active_cast=[LUNA], is_story=False, vocal_mode="mixed")
    assert scenes[-1].end_sec == 20
    assert scenes[-1].duration_sec == 12


def test_invalid_section_falls_back_by_flow():
    raw = [
        _raw(start_sec=0, end_sec=8, section_type="Nonsense"),
        _raw(start_sec=8, end_sec=16, section_type="Nonsense"),
    ]
    story = normalize_scenes(raw, 16, [LUNA], is_story=True, vocal_mode="mixed")
    assert story[0].section_type == SectionType.INTRO
    assert story[1].section_type == SectionType.OUTRO
    song = normalize_scenes(raw, 16, [LUNA], is_story=False, vocal_mode="mixed")
    assert song[0].section_type == SectionType.VERSE


def test_offscreen_singer_mode_clears_singer():
    # No explicit lipSync -> it falls back off the (now cleared) singer.
    raw = [_raw(start_sec=0, end_sec=8, section_type="Verse", singing_character_id="char_luna")]
    scenes = normalize_scenes(raw, 8, [LUNA], is_story=False, vocal_mode="offscreen_singer")
    assert scenes[0].singing_character_id is None
    assert scenes[0].lip_sync_intensity == LipSyncIntensity.ACTION_RESPONSE


def test_singer_is_prepended_to_cast_and_sets_full_singing():
    raw = [_raw(start_sec=0, end_sec=8, section_type="Verse", character_ids=["char_milo"], singing_character_id="char_luna")]
    scenes = normalize_scenes(raw, 8, [LUNA, MILO], is_story=False, vocal_mode="mixed")
    assert scenes[0].character_ids[0] == "char_luna"
    assert scenes[0].lip_sync_intensity == LipSyncIntensity.FULL_SINGING


def test_unknown_character_ids_dropped_and_default_applied():
    raw = [_raw(start_sec=0, end_sec=8, section_type="Verse", character_ids=["ghost"])]
    scenes = normalize_scenes(raw, 8, [LUNA], is_story=False, vocal_mode="mixed")
    assert scenes[0].character_ids == ["char_luna"]


def test_chorus_reuse_maps_earlier_scene_for_songs_only():
    raw = [
        _raw(start_sec=0, end_sec=8, section_type="Chorus"),
        _raw(start_sec=8, end_sec=16, section_type="Verse"),
        _raw(start_sec=16, end_sec=24, section_type="Chorus", reuse_source_scene_index=1),
    ]
    song = normalize_scenes(raw, 24, [LUNA], is_story=False, vocal_mode="mixed")
    assert song[2].reuse_source_scene_id == "scene_1"
    story = normalize_scenes(raw, 24, [LUNA], is_story=True, vocal_mode="mixed")
    assert story[2].reuse_source_scene_id is None  # stories never reuse


# --- Use case ----------------------------------------------------------------
def _use_case(director=None):
    media = InMemoryMediaFetch(data=b"ID3audio", mime_type="audio/mpeg")
    ledger = InMemoryLedger()
    return (
        RecommendScenesUseCase(director or FakeSceneDirector(), media, ledger),
        ledger,
    )


def test_missing_audio_is_validation_error():
    use_case, ledger = _use_case()
    result = use_case.execute(RecommendScenesRequest(audio_url=""), USER)
    assert isinstance(result, Err)
    assert isinstance(result.failure, ValidationFailure)
    assert ledger.entries == []


def test_empty_recommendation_is_provider_error():
    director = FakeSceneDirector(
        RawSceneRecommendation("w", "c", "s", scenes=[])
    )
    use_case, ledger = _use_case(director)
    result = use_case.execute(
        RecommendScenesRequest(audio_url="https://store/song.mp3"), USER
    )
    assert isinstance(result, Err)
    assert isinstance(result.failure, ProviderFailure)
    assert ledger.entries == []


def test_recommend_bills_planner_credits_and_builds_memory():
    use_case, ledger = _use_case()
    result = use_case.execute(
        RecommendScenesRequest(
            audio_url="https://store/song.mp3",
            audio_duration_sec=16,
            cast=(LUNA,),
            title="Starlight",
        ),
        USER,
    )
    assert isinstance(result, Ok)
    value = result.value
    assert value.model_used == "gemini-4-hydrogen"
    assert value.credits_used == 2  # hydrogen batch/all
    assert len(value.scenes) == 2
    assert value.memory.scene_continuity_log.startswith("S1 (0-")
    assert ledger.entries[0].credits == 2
    contract = value.to_contract()
    assert contract["scenes"][0]["sectionType"] == "Intro"
    assert "agentMemory" in contract


def test_detailed_transcript_skips_audio_attachment():
    director = FakeSceneDirector()
    use_case, _ = _use_case(director)
    use_case.execute(
        RecommendScenesRequest(
            audio_url="https://store/song.mp3",
            transcript_text="0-4s: Twinkle twinkle little star how I wonder what you are",
        ),
        USER,
    )
    assert director.last_request is not None
    assert director.last_request.audio is None


def test_short_transcript_attaches_audio():
    director = FakeSceneDirector()
    use_case, _ = _use_case(director)
    use_case.execute(
        RecommendScenesRequest(audio_url="https://store/song.mp3", transcript_text="hi"),
        USER,
    )
    assert director.last_request is not None
    assert director.last_request.audio is not None
