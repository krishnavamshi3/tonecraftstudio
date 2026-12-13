import pytest

from tonecraft.domain.entities.voiceover import (
    VOICES,
    SpeechLine,
    VoiceoverScriptError,
    assign_voices,
    parse_voiceover_script,
    resolve_speakers,
    speakers_in_order,
)


def test_parses_speaker_style_and_text():
    lines = parse_voiceover_script(
        "Narrator: Wait! Let us put it: right.\n\nMimi [excited]: Yay!\nFather: Well done."
    )
    assert lines == [
        SpeechLine("Narrator", "Wait! Let us put it: right.", None),
        SpeechLine("Mimi", "Yay!", "excited"),
        SpeechLine("Father", "Well done.", None),
    ]


def test_a_line_without_a_speaker_is_rejected_not_guessed():
    with pytest.raises(VoiceoverScriptError, match="Line 2 has no speaker"):
        parse_voiceover_script("Narrator: Hello.\nJust some words")


def test_empty_script_rejected():
    with pytest.raises(VoiceoverScriptError):
        parse_voiceover_script("  \n ")


def test_speakers_must_be_in_the_scene_case_insensitive():
    lines = parse_voiceover_script("mimi: Hi\nNARRATOR: Hello")
    out = resolve_speakers(lines, ["Mimi", "Father"])
    assert [line.speaker for line in out] == ["Mimi", "Narrator"]
    with pytest.raises(VoiceoverScriptError, match='"Grandma" is not in this scene'):
        resolve_speakers(parse_voiceover_script("Grandma: Hi"), ["Mimi"])


def test_speakers_in_order_dedupes():
    lines = parse_voiceover_script("A: x\nB: y\nA: z")
    assert speakers_in_order(lines) == ["A", "B"]


def test_voices_are_distinct_and_requested_ones_win():
    out = dict(assign_voices(["Narrator", "Mimi", "Father"], {"mimi": "Fenrir"}))
    assert out["Mimi"] == "Fenrir"
    assert len(set(out.values())) == 3
    assert all(v in VOICES for v in out.values())


def test_requested_voice_already_taken_falls_back_to_a_free_one():
    out = dict(assign_voices(["A", "B"], {"A": "Puck", "B": "Puck"}))
    assert out["A"] == "Puck" and out["B"] != "Puck"


def test_invalid_requested_voice_is_ignored():
    out = dict(assign_voices(["A"], {"A": "NotAVoice"}))
    assert out["A"] in VOICES


def test_more_speakers_than_voices_rejected():
    with pytest.raises(VoiceoverScriptError, match="at most 5"):
        assign_voices([f"S{i}" for i in range(6)])
