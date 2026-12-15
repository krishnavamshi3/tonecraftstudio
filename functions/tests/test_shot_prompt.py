"""Clip prompt: structured shot brief with a highlighted lead character."""

from tonecraft.application.scenes.generate_scene_use_case import (
    GenerateSceneRequest,
    SceneCharacter,
    build_scene_prompt,
    main_character,
    subject_block,
)
from tonecraft.domain.formats.script_format import parse_script

LUNA = SceneCharacter(id="c1", name="Luna", role="lead")
MILO = SceneCharacter(id="c2", name="Milo", role="friend")


def _req(**kw) -> GenerateSceneRequest:
    base = dict(
        scene_id="scene_2",
        scene_index=2,
        visual_prompt="Luna waves.",
        characters=(LUNA, MILO),
        character_ids=("c1", "c2"),
        animation_prompt=(
            "Opening frame: Luna at the gate.\n0–4s: Luna walks to Milo.\n"
            "Closing frame: Luna kneels."
        ),
        camera_motion="low-angle tilt up on Luna",
    )
    base.update(kw)
    return GenerateSceneRequest(**base)  # type: ignore[arg-type]


def _prompt(req: GenerateSceneRequest, mode: str = "fresh") -> str:
    return build_scene_prompt(req, mode=mode, ref_notes=[], perf="Luna acts.", duration=8)


def test_first_listed_character_is_the_highlighted_lead() -> None:
    assert main_character(_req()) == LUNA
    block = subject_block(_req())
    assert "MAIN CHARACTER: Luna" in block
    assert "Milo" in block and "secondary" in block


def test_the_singer_is_the_lead_when_there_is_one() -> None:
    assert main_character(_req(singing_character_id="c2")) == MILO


def test_no_characters_means_no_subject_block() -> None:
    req = _req(characters=(), character_ids=())
    assert subject_block(req) == ""
    assert "MAIN CHARACTER" not in _prompt(req)


def test_sections_come_in_cinematographer_order() -> None:
    p = _prompt(_req())
    order = [
        "continuous take",
        "MAIN CHARACTER: Luna",
        "Animation (what moves, beat by beat):",
        "Character Performance & Vocals:",
        "Camera Direction: low-angle tilt up on Luna.",
        "Audio:",
        "Avoid:",
    ]
    positions = [p.index(s) for s in order]
    assert positions == sorted(positions)


def test_opening_and_closing_frames_reach_the_model_with_a_hold_rule() -> None:
    p = _prompt(_req())
    assert "Opening frame: Luna at the gate." in p
    assert "Closing frame: Luna kneels." in p
    assert "hold it steady for the last half second" in p


def test_one_camera_move_and_negatives_are_stated() -> None:
    p = _prompt(_req())
    assert "One deliberate camera move" in p
    for bad in ("jump cuts", "morphing", "on-screen text"):
        assert bad in p


def test_clip_audio_has_no_music_unless_the_character_sings() -> None:
    assert "No background music" in _prompt(_req(lip_sync_intensity="action_response"))
    assert "No background music" in _prompt(_req(lip_sync_intensity="speaking"))
    assert "No background music" not in _prompt(_req(lip_sync_intensity="full_singing"))
    assert "No background music" not in _prompt(_req(lip_sync_intensity="gentle_hum"))


def test_extension_mode_keeps_the_seamless_head() -> None:
    p = _prompt(_req(), mode="extension")
    assert p.startswith("SEAMLESS CONTINUOUS VIDEO EXTENSION")


def test_look_header_is_parsed_and_optional():
    base = (
        "Type: storyscript\nVersion: 1\nTitle: T\nCast: @Mimi\n{look}\n"
        "[Scene 1: A]\nDuration: 6\nMood: calm\nCharacters: @Mimi\nCamera: hold\n"
        "Action:\n@Mimi: waves [0-6]\n"
    )
    with_look = parse_script(base.format(look="Look: pastel, amber lamp"), ["@Mimi"])
    assert with_look.document and with_look.document.look == "pastel, amber lamp"
    without = parse_script(base.format(look=""), ["@Mimi"])
    assert without.document and without.document.look == ""
