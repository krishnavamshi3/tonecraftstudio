"""Beat script: Enter/Exit/Transition, dialogue delivery cues, timing warnings."""

from tonecraft.application.formats.validate_format_use_case import (
    FormatKind,
    ValidateFormatUseCase,
)
from tonecraft.application.scripts.generate_script_use_case import (
    BEAT_RULES,
    GenerateScriptRequest,
    build_script_prompt,
    scene_count_rule,
)
from tonecraft.domain.beats import estimate_speech_sec, scene_warnings
from tonecraft.domain.entities.script import ScriptDocType
from tonecraft.domain.formats.script_format import TRANSITIONS, parse_script

HEAD = """Type: storyscript
Version: 1
Title: Sleepy Moon
Cast: Luna, Milo
"""

SCENE = """
[Scene 1: Moonrise]
Duration: 10
Mood: calm
Characters: Luna, Milo
Camera: slow push-in on Luna, eye level
Enter: Luna stands at the gate, smiling; Milo asleep in the grass
Exit: Luna kneels beside Milo, hand on his back
Transition: Match-Cut
Dialogue:
Narrator: (warm, slow) The moon yawned over the hill.
Luna: (whispering, curious) "Good night, moon!"
Action:
Luna: walks to Milo [0-4]
Milo: lifts his head [4-7]
Luna: kneels beside him [7-10]
"""


def _scene(text: str = SCENE):
    result = parse_script(HEAD + text)
    assert result.ok, result.issues
    assert result.document
    return result.document.scenes[0]


def test_parses_enter_exit_transition_and_delivery() -> None:
    scene = _scene()
    assert scene.enter.startswith("Luna stands at the gate")
    assert scene.exit.startswith("Luna kneels")
    assert scene.transition == "match-cut"  # normalised to lower case
    assert scene.dialogue[0].speaker == "Narrator"
    assert scene.dialogue[0].delivery == "warm, slow"
    assert scene.dialogue[0].text == "The moon yawned over the hill."
    assert scene.dialogue[1].delivery == "whispering, curious"
    assert scene.dialogue[1].text == "Good night, moon!"


def test_beat_fields_are_optional_so_old_scripts_still_parse() -> None:
    plain = SCENE.replace("Enter:", "#").replace("Exit:", "#").replace("Transition:", "#")
    plain = "\n".join(
        line for line in plain.splitlines() if not line.startswith("#")
    ).replace("(warm, slow) ", "").replace("(whispering, curious) ", "")
    scene = _scene(plain)
    assert (scene.enter, scene.exit, scene.transition) == ("", "", "")
    assert all(d.delivery == "" for d in scene.dialogue)


def test_unknown_transition_is_an_issue() -> None:
    result = parse_script(HEAD + SCENE.replace("Match-Cut", "wipe"))
    assert any("Transition" in str(i) for i in result.issues)
    assert "match-cut" in TRANSITIONS


def test_dialogue_with_only_a_delivery_cue_is_empty() -> None:
    result = parse_script(HEAD + SCENE.replace('"Good night, moon!"', ""))
    assert any("empty dialogue" in str(i) for i in result.issues)


def test_speech_estimate_scales_with_words() -> None:
    assert estimate_speech_sec("") == 0.0
    assert estimate_speech_sec("Hi.") < estimate_speech_sec("The moon yawned over the hill.")


def test_well_timed_scene_has_no_warnings() -> None:
    assert scene_warnings(_scene()) == []


def test_narration_longer_than_the_scene_warns() -> None:
    long_line = " ".join(["moonbeam"] * 40) + "."
    scene = _scene(SCENE.replace("The moon yawned over the hill.", long_line))
    assert any("to say" in w for w in scene_warnings(scene))


def test_gaps_in_the_action_timeline_warn() -> None:
    gappy = SCENE.replace("[4-7]", "[6-7]").replace("[7-10]", "[7-8]")
    warnings = scene_warnings(_scene(gappy))
    assert any("nothing happens from 4s to 6s" in w for w in warnings)
    assert any("actions stop at 8s of 10s" in w for w in warnings)


def test_validate_format_returns_beat_fields_and_warnings() -> None:
    report = ValidateFormatUseCase().execute(FormatKind.script, HEAD + SCENE)
    assert report.valid
    scene = report.summary["scenes"][0]  # type: ignore[index]
    assert scene["transition"] == "match-cut"
    assert scene["dialogue"][0]["delivery"] == "warm, slow"
    assert report.summary["warnings"] == []


def test_prompt_teaches_the_beat_format() -> None:
    prompt = build_script_prompt(
        GenerateScriptRequest(
            doc_type=ScriptDocType.storyscript,
            title="T",
            concept="c",
            visual_style="v",
            target_age="a",
        )
    )
    for needle in ("Enter:", "Exit:", "Transition:", "BEAT SCRIPT", "(warm, slow)"):
        assert needle in prompt
    assert BEAT_RULES in prompt
    assert "Write 4 to 8 sequential scenes" in prompt


def test_target_duration_sets_the_scene_count() -> None:
    assert "4 to 8" in scene_count_rule(None)
    assert "exactly 8 sequential scenes" in scene_count_rule(60)
    assert "exactly 15 sequential scenes" in scene_count_rule(120)
    assert "exactly 3 sequential scenes" in scene_count_rule(5)  # clamped up to 20 s → 3
    assert "120 seconds" in scene_count_rule(500)  # clamped down
