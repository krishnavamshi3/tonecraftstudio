"""narrationMode: who tells a story (narrator / characters / both / music only)."""

from __future__ import annotations

import pytest

from tests.test_direct_scenes import LUNA as DIRECT_LUNA
from tests.test_direct_scenes import MILO, _scene
from tests.test_scene_voiceover import _build as build_voiceover
from tests.test_scene_voiceover import _req as voiceover_req
from tonecraft.application.scenes.direct_scenes_use_case import merge_scenes
from tonecraft.application.scenes.generate_scene_use_case import (
    GenerateSceneRequest,
    performance_instruction,
)
from tonecraft.application.scenes.recommend_scenes_use_case import (
    build_flow_prompt,
    normalize_scenes,
)
from tonecraft.application.scripts.generate_script_use_case import (
    GenerateScriptRequest,
    build_script_prompt,
)
from tonecraft.domain.entities.scene import (
    CastMember,
    LipSyncIntensity,
    RawScene,
    RawScenePatch,
)
from tonecraft.domain.entities.script import ScriptDocType
from tonecraft.domain.failures import ValidationFailure
from tonecraft.domain.narration import (
    NarrationMode,
    parse_narration_mode,
    speaker_problem,
)
from tonecraft.domain.result import Err, Ok

LUNA = CastMember(id="char_luna", name="Luna", role="Lead", style_dna="owl girl")


def test_parse_defaults_to_mixed_for_missing_or_unknown():
    assert parse_narration_mode(None) is NarrationMode.MIXED
    assert parse_narration_mode("") is NarrationMode.MIXED
    assert parse_narration_mode("nonsense") is NarrationMode.MIXED
    assert parse_narration_mode("music_only") is NarrationMode.MUSIC_ONLY


def test_mode_flags():
    assert not NarrationMode.MUSIC_ONLY.has_speech
    assert NarrationMode.NARRATOR_ONLY.has_narrator
    assert not NarrationMode.CHARACTERS_SPEAK.has_narrator
    assert NarrationMode.MIXED.characters_speak_on_camera
    assert not NarrationMode.NARRATOR_ONLY.characters_speak_on_camera
    assert not NarrationMode.MUSIC_ONLY.characters_speak_on_camera


# --- script prompt -----------------------------------------------------------
@pytest.mark.parametrize(
    ("mode", "needle"),
    [
        ("narrator_only", "narrator only"),
        ("characters_speak", "There is NO narrator"),
        ("music_only", "omit the Dialogue block"),
        ("mixed", "narrator + characters"),
    ],
)
def test_story_prompt_carries_the_narration_rules(mode, needle):
    prompt = build_script_prompt(
        GenerateScriptRequest(
            doc_type=ScriptDocType.storyscript,
            title="T",
            concept="c",
            visual_style="felt",
            target_age="3",
            narration_mode=mode,
        )
    )
    assert needle in prompt


# --- scene planning ----------------------------------------------------------
def _story_scenes(mode: NarrationMode):
    raw = [
        RawScene(
            start_sec=0,
            end_sec=8,
            section_type="Intro",
            lip_sync_intensity="full_singing",
            singing_character_id="char_luna",
        )
    ]
    return normalize_scenes(
        raw, 8, [LUNA], True, "mixed", narration_mode=mode
    )


@pytest.mark.parametrize("mode", [NarrationMode.NARRATOR_ONLY, NarrationMode.MUSIC_ONLY])
def test_no_on_camera_speech_when_characters_do_not_speak(mode):
    scene = _story_scenes(mode)[0]
    assert scene.singing_character_id is None
    assert scene.lip_sync_intensity is LipSyncIntensity.ACTION_RESPONSE


@pytest.mark.parametrize("mode", [NarrationMode.MIXED, NarrationMode.CHARACTERS_SPEAK])
def test_on_camera_speech_kept_when_characters_speak(mode):
    scene = _story_scenes(mode)[0]
    assert scene.singing_character_id == "char_luna"


def test_flow_prompt_mentions_music_only_and_narrator_only():
    assert "music only" in build_flow_prompt(True, "mixed", "music_only")
    assert "narrator only" in build_flow_prompt(True, "mixed", "narrator_only")
    assert "NARRATION MODE" not in build_flow_prompt(True, "mixed", "mixed")


def test_director_never_turns_a_narrated_scene_into_speech():
    scenes = (_scene("scene_1", 1, lip=LipSyncIntensity.SPEAKING),)
    patches = [RawScenePatch(scene_id="scene_1", visual_prompt="Luna waves.")]
    for mode in (NarrationMode.NARRATOR_ONLY, NarrationMode.MUSIC_ONLY):
        out = merge_scenes(
            scenes, patches, [DIRECT_LUNA, MILO], "mixed", "all", -1, (), mode
        )
        assert out[0].lip_sync_intensity is LipSyncIntensity.ACTION_RESPONSE
    kept = merge_scenes(
        scenes, patches, [DIRECT_LUNA, MILO], "mixed", "all", -1, (), NarrationMode.MIXED
    )
    assert kept[0].lip_sync_intensity is LipSyncIntensity.SPEAKING


# --- clip prompt -------------------------------------------------------------
def _speaking_request(mode: str) -> GenerateSceneRequest:
    return GenerateSceneRequest(
        scene_id="scene_1",
        scene_index=1,
        visual_prompt="Luna on a hill.",
        lyrics='Narrator: Once upon a time.\nLuna: "Hello!"',
        lip_sync_intensity="speaking",
        narration_mode=mode,
    )


def test_clip_prompt_is_silent_for_music_only():
    text = performance_instruction(_speaking_request("music_only"), None, 8)
    assert "NO ONE SPEAKS" in text
    assert "Hello" not in text


def test_clip_prompt_has_no_on_camera_speech_for_narrator_only():
    text = performance_instruction(_speaking_request("narrator_only"), None, 8)
    assert "NO CHARACTER SPEAKS ON CAMERA" in text
    assert "Hello" not in text


def test_clip_prompt_keeps_dialogue_when_characters_speak():
    text = performance_instruction(_speaking_request("mixed"), None, 8)
    assert "Spoken on camera" in text


# --- voice-over --------------------------------------------------------------
def test_speaker_problem_rules():
    assert speaker_problem(NarrationMode.MUSIC_ONLY, ["Narrator"])
    assert speaker_problem(NarrationMode.NARRATOR_ONLY, ["Narrator", "Mimi"])
    assert speaker_problem(NarrationMode.NARRATOR_ONLY, ["Narrator"]) is None
    assert speaker_problem(NarrationMode.CHARACTERS_SPEAK, ["Narrator"])
    assert speaker_problem(NarrationMode.CHARACTERS_SPEAK, ["Mimi"]) is None
    assert speaker_problem(NarrationMode.MIXED, ["Narrator", "Mimi"]) is None


def test_music_only_project_refuses_a_voiceover_and_pays_nothing():
    use_case, tts, _scenes, ledger = build_voiceover()
    result = use_case.execute(
        voiceover_req(narration_mode="music_only"),
        _user(),
    )
    assert isinstance(result, Err)
    assert isinstance(result.failure, ValidationFailure)
    assert "music only" in result.failure.message
    assert not ledger.entries


def test_narrator_only_refuses_character_lines_but_allows_narrator():
    use_case, *_ = build_voiceover()
    bad = use_case.execute(voiceover_req(narration_mode="narrator_only"), _user())
    assert isinstance(bad, Err)
    use_case, *_ = build_voiceover()
    ok = use_case.execute(
        voiceover_req(script="Narrator: Once upon a time.", narration_mode="narrator_only"),
        _user(),
    )
    assert isinstance(ok, Ok)


def _user():
    from tests.test_scene_voiceover import USER

    return USER


def test_narrator_rows_with_a_delivery_cue_are_still_the_narrators():
    from tonecraft.application.scenes.generate_scene_use_case import is_narrator_row

    assert is_narrator_row("Narrator: The moon yawned.")
    assert is_narrator_row("narrator [warm, slow]: The moon yawned.")
    assert not is_narrator_row("Mimi [whispering]: Good night.")
    assert not is_narrator_row("Narrator Bob: hello")
