# ruff: noqa: E501
"""DirectScenesUseCase: the Project Director Agent (agent-direct).

Covers the pure merge/memory logic and the use case (scope, validation, billing,
budget enforcement, provider failure)."""

from __future__ import annotations

from tonecraft.application.credits.budget_guard import BudgetGuard
from tonecraft.application.scenes.direct_scenes_use_case import (
    DirectScenesRequest,
    DirectScenesUseCase,
    build_next_memory,
    default_memory,
    merge_scenes,
)
from tonecraft.domain.entities.authenticated_user import AuthenticatedUser
from tonecraft.domain.entities.scene import (
    CastMember,
    LipSyncIntensity,
    ProjectMemory,
    RawDirectorResult,
    RawScenePatch,
    ScenePlan,
    SectionType,
)
from tonecraft.domain.failures import BudgetFailure, ProviderFailure, ValidationFailure
from tonecraft.domain.result import Err, Ok
from tonecraft.infrastructure.ai.fakes.scene_redirector_fake import FakeSceneRedirector
from tonecraft.infrastructure.persistence.fakes import (
    FakeProjectBudget,
    InMemoryLedger,
    InMemoryLedgerRead,
)

USER = AuthenticatedUser("uid-1", "creator@example.com", True)
LUNA = CastMember(id="char_luna", name="Luna", role="Lead Singer", style_dna="owl girl")
MILO = CastMember(id="char_milo", name="Milo", role="Action Performer", style_dna="bear cub")


def _scene(
    sid: str,
    index: int,
    *,
    section: SectionType = SectionType.VERSE,
    lip: LipSyncIntensity = LipSyncIntensity.ACTION_RESPONSE,
    characters: list[str] | None = None,
    singer: str | None = None,
    extend: bool = False,
) -> ScenePlan:
    start = (index - 1) * 8
    return ScenePlan(
        id=sid,
        index=index,
        title=f"Scene {index}",
        start_sec=start,
        end_sec=start + 8,
        duration_sec=8,
        lyrics="la la",
        section_type=section,
        character_ids=characters if characters is not None else ["char_luna"],
        singing_character_id=singer,
        lip_sync_intensity=lip,
        visual_prompt="A warm scene.",
        camera_motion="Gentle push.",
        extend_previous_scene=extend,
        is_recommended_short=False,
        short_reason="",
        include_in_short=False,
        reuse_source_scene_id=None,
    )


# --- Pure: default + memory --------------------------------------------------
def test_default_memory_starts_at_version_zero():
    req = DirectScenesRequest(scenes=(), cast=(LUNA,), title="Twinkle", concept="stars")
    mem = default_memory(req)
    assert mem.version == 0
    assert "Twinkle" in mem.world_bible
    assert "Luna" in mem.character_continuity


def test_build_next_memory_bumps_version_and_merges_directive():
    existing = ProjectMemory(
        world_bible="old world",
        character_continuity="old cc",
        story_arc_summary="old arc",
        scene_continuity_log="old log",
        user_directives="keep it cozy",
        version=2,
    )
    raw = RawDirectorResult(world_bible="new world", scenes=[])  # others blank
    mem = build_next_memory(raw, existing, "add more owls")
    assert mem.version == 3
    assert mem.world_bible == "new world"  # raw wins when present
    assert mem.character_continuity == "old cc"  # existing kept when raw blank
    assert mem.user_directives == "keep it cozy\nadd more owls"


# --- Pure: merge -------------------------------------------------------------
def test_merge_patches_matching_scene_and_preserves_timing():
    scenes = (_scene("scene_1", 1), _scene("scene_2", 2))
    patches = [
        RawScenePatch(
            scene_id="scene_2",
            title="Big Chorus",
            section_type="Chorus",
            visual_prompt="Luna beams under the moon.",
        )
    ]
    out = merge_scenes(scenes, patches, [LUNA, MILO], "mixed", "all", -1)
    assert out[0] == scenes[0]  # untouched
    assert out[1].title == "Big Chorus"
    assert out[1].section_type == SectionType.CHORUS
    assert out[1].visual_prompt == "Luna beams under the moon."
    # Timing/lyrics are never re-written by the director.
    assert (out[1].start_sec, out[1].end_sec, out[1].duration_sec) == (8, 16, 8)


def test_merge_drops_unknown_cast_and_keeps_scene_populated():
    scenes = (_scene("scene_1", 1, characters=["char_luna"]),)
    patches = [RawScenePatch(scene_id="scene_1", character_ids=["ghost", "char_milo"])]
    out = merge_scenes(scenes, patches, [LUNA, MILO], "mixed", "all", -1)
    assert out[0].character_ids == ["char_milo"]  # ghost dropped


def test_merge_singer_prepended_for_full_singing():
    scenes = (_scene("scene_1", 1, characters=["char_milo"]),)
    patches = [
        RawScenePatch(
            scene_id="scene_1",
            lip_sync_intensity="full_singing",
            singing_character_id="char_luna",
            character_ids=["char_milo"],
        )
    ]
    out = merge_scenes(scenes, patches, [LUNA, MILO], "onscreen_characters", "all", -1)
    assert out[0].singing_character_id == "char_luna"
    assert out[0].character_ids[0] == "char_luna"  # prepended
    assert out[0].lip_sync_intensity == LipSyncIntensity.FULL_SINGING


def test_merge_offscreen_mode_forces_action_response():
    scenes = (_scene("scene_1", 1),)
    patches = [
        RawScenePatch(
            scene_id="scene_1",
            lip_sync_intensity="full_singing",
            singing_character_id="char_luna",
        )
    ]
    out = merge_scenes(scenes, patches, [LUNA], "offscreen_singer", "all", -1)
    assert out[0].lip_sync_intensity == LipSyncIntensity.ACTION_RESPONSE
    assert out[0].singing_character_id is None


def test_merge_scene_one_never_extends():
    scenes = (_scene("scene_1", 1),)
    patches = [RawScenePatch(scene_id="scene_1", extend_previous_scene=True)]
    out = merge_scenes(scenes, patches, [LUNA], "mixed", "all", -1)
    assert out[0].extend_previous_scene is False


def test_merge_single_fallback_applies_lone_patch():
    scenes = (_scene("scene_1", 1), _scene("scene_2", 2))
    # One patch with a mismatched id, single scope targeting index 1.
    patches = [RawScenePatch(scene_id="wrong_id", title="Patched")]
    out = merge_scenes(scenes, patches, [LUNA], "mixed", "single", 1)
    assert out[0].title == "Scene 1"  # untouched
    assert out[1].title == "Patched"  # fallback applied to the target


# --- Use case ----------------------------------------------------------------
def _ledger() -> InMemoryLedger:
    return InMemoryLedger()


def test_empty_timeline_is_validation_error():
    ledger = _ledger()
    director = FakeSceneRedirector()
    result = DirectScenesUseCase(director, ledger).execute(
        DirectScenesRequest(scenes=()), USER
    )
    assert isinstance(result, Err)
    assert isinstance(result.failure, ValidationFailure)
    assert director.last_request is None  # no paid call
    assert ledger.entries == []


def test_single_scope_bad_target_is_validation_error():
    director = FakeSceneRedirector()
    result = DirectScenesUseCase(director, _ledger()).execute(
        DirectScenesRequest(
            scenes=(_scene("scene_1", 1),),
            scope="single",
            target_scene_id="nope",
        ),
        USER,
    )
    assert isinstance(result, Err)
    assert isinstance(result.failure, ValidationFailure)
    assert director.last_request is None


def test_provider_failure_is_mapped():
    result = DirectScenesUseCase(FakeSceneRedirector(fail=True), _ledger()).execute(
        DirectScenesRequest(scenes=(_scene("scene_1", 1),), cast=(LUNA,)),
        USER,
    )
    assert isinstance(result, Err)
    assert isinstance(result.failure, ProviderFailure)


def test_direct_all_bills_batch_credits_and_bumps_memory():
    ledger = _ledger()
    raw = RawDirectorResult(
        agent_notes="Tuned continuity.",
        world_bible="felt world v2",
        scenes=[RawScenePatch(scene_id="scene_2", title="New Chorus")],
    )
    result = DirectScenesUseCase(FakeSceneRedirector(raw), ledger).execute(
        DirectScenesRequest(
            scenes=(_scene("scene_1", 1), _scene("scene_2", 2)),
            scope="all",
            cast=(LUNA,),
            agent_model="gemini-4-neon",
            project_id="proj_abc123",
            existing_memory=ProjectMemory(
                world_bible="felt world",
                character_continuity="",
                story_arc_summary="",
                scene_continuity_log="",
                version=1,
            ),
        ),
        USER,
    )
    assert isinstance(result, Ok)
    value = result.value
    assert value.scenes[1].title == "New Chorus"
    assert value.agent_notes == "Tuned continuity."
    assert value.memory.version == 2
    assert value.credits_used == 4  # neon batch
    assert len(ledger.entries) == 1
    assert "all 2 scenes" in ledger.entries[0].action


def test_direct_single_bills_scene_credits_and_targets_one():
    ledger = _ledger()
    raw = RawDirectorResult(scenes=[RawScenePatch(scene_id="scene_2", title="Solo")])
    result = DirectScenesUseCase(FakeSceneRedirector(raw), ledger).execute(
        DirectScenesRequest(
            scenes=(_scene("scene_1", 1), _scene("scene_2", 2)),
            scope="single",
            target_scene_id="scene_2",
            cast=(LUNA,),
            agent_model="gemini-4-neon",
        ),
        USER,
    )
    assert isinstance(result, Ok)
    assert result.value.credits_used == 2  # neon scene
    assert result.value.scenes[0].title == "Scene 1"
    assert result.value.scenes[1].title == "Solo"
    assert "refined Scene 2" in ledger.entries[0].action


def test_over_budget_is_refused_before_the_paid_call():
    ledger = _ledger()
    director = FakeSceneRedirector()
    guard = BudgetGuard(FakeProjectBudget(2.0), InMemoryLedgerRead(total=2))
    result = DirectScenesUseCase(director, ledger, guard).execute(
        DirectScenesRequest(
            scenes=(_scene("scene_1", 1),),
            cast=(LUNA,),
            agent_model="gemini-4-neon",
            project_id="proj_abc123",
        ),
        USER,
    )
    assert isinstance(result, Err)
    assert isinstance(result.failure, BudgetFailure)
    assert director.last_request is None  # never called the AI
    assert ledger.entries == []
