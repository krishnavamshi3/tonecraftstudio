from tonecraft.domain.formats.script_format import parse_script
from tonecraft.domain.formats.transcript_format import (
    SegmentKind,
    parse_transcript,
    serialize_transcript,
)

TCT = """Type: transcript
Version: 1
Duration: 24
Language: en

[00:00.0-00:08.0] instrumental | Opening Music
[00:08.0-00:16.5] lullaby | Verse 1 | Twinkle twinkle little star
[00:16.5-00:20.0] humming | Hook
[00:20.0-00:24.0] text | Interlude | Goodnight, little one
"""


def test_transcript_valid_round_trip() -> None:
    r = parse_transcript(TCT)
    assert r.ok, r.issues
    assert r.document and [s.kind for s in r.document.segments] == [
        SegmentKind.instrumental,
        SegmentKind.lullaby,
        SegmentKind.humming,
        SegmentKind.text,
    ]
    assert r.document.segments[1].duration_sec == 8.5
    again = parse_transcript(serialize_transcript(r.document))
    assert again.ok and again.document == r.document


def test_transcript_catches_gap_overlap_kind_and_text() -> None:
    bad = TCT.replace(
        "[00:16.5-00:20.0] humming | Hook", "[00:17.0-00:20.0] humming | Hook | la la"
    )
    msgs = [str(i) for i in parse_transcript(bad).issues]
    assert any("Gap" in m for m in msgs) and any("must not carry text" in m for m in msgs)
    assert any(
        "overlap" in str(i)
        for i in parse_transcript(TCT.replace("00:08.0-00:16.5", "00:07.0-00:16.5")).issues
    )
    assert any(
        "Unknown kind" in str(i) for i in parse_transcript(TCT.replace("humming", "whistle")).issues
    )
    assert any(
        "Duration is" in str(i)
        for i in parse_transcript(TCT.replace("Duration: 24", "Duration: 30")).issues
    )
    assert not parse_transcript("hello").ok


SCRIPT = """Type: storyscript
Version: 1
Title: The Sleepy Moon
Cast: Luna, Milo

[Scene 1: Moonrise]
Duration: 12
Mood: calm
Characters: Luna, Milo
Camera: slow push-in
Audio: ukulele
Dialogue:
Narrator: The moon yawned.
Luna: "Good night, moon!"
Action:
Luna: waves up [0-4]
Milo: curls up [4-12]
"""


def test_script_valid() -> None:
    r = parse_script(SCRIPT)
    assert r.ok, r.issues
    assert r.document and r.document.total_duration_sec == 12
    assert r.document.scenes[0].dialogue[1].text == "Good night, moon!"
    assert r.document.scenes[0].actions[1].end_sec == 12


def test_script_validation_errors() -> None:
    def issues(s: str) -> str:
        return " | ".join(str(i) for i in parse_script(s).issues)

    assert "unknown character 'Zed'" in issues(
        SCRIPT.replace("Characters: Luna, Milo", "Characters: Luna, Zed")
    )
    assert "'Duration:'" in issues(SCRIPT.replace("Duration: 12\n", ""))
    assert "'Camera:' is required" in issues(SCRIPT.replace("Camera: slow push-in\n", ""))
    assert "within the 12s scene" in issues(SCRIPT.replace("[4-12]", "[4-15]"))
    assert "not listed in Characters" in issues(SCRIPT.replace('Luna: "Good', 'Bob: "Good'))
    assert "Type: storyscript" in issues(SCRIPT.replace("storyscript", "lyric"))
    assert "expected 1" in issues(SCRIPT.replace("Scene 1", "Scene 2"))
    # project cast overrides the script's own Cast header
    assert "unknown character 'Milo'" in " ".join(
        str(i) for i in parse_script(SCRIPT, ("Luna",)).issues
    )


def test_validate_use_case_reports_lines_and_summary() -> None:
    from tonecraft.application.formats.validate_format_use_case import (
        FormatKind,
        ValidateFormatUseCase,
    )

    uc = ValidateFormatUseCase()
    ok = uc.execute(FormatKind.script, SCRIPT).to_contract()
    assert ok["valid"] is True and ok["summary"]["sceneCount"] == 1  # type: ignore[index]
    bad = uc.execute(FormatKind.script, SCRIPT.replace("Duration: 12\n", "")).to_contract()
    assert bad["valid"] is False and bad["issues"][0]["line"] > 0  # type: ignore[index]
    assert uc.execute(FormatKind.transcript, TCT).valid
    assert not uc.execute(FormatKind.transcript, "nope").valid
    assert not uc.execute(FormatKind.script, "x" * 70_000).valid


def test_transcription_emits_tct_that_validates() -> None:
    from tonecraft.application.transcription.transcribe_song_use_case import (
        infer_kind,
        to_tct,
    )
    from tonecraft.domain.entities.transcript import TranscriptSegment

    assert infer_kind("") is SegmentKind.instrumental
    assert infer_kind("hmm mmm ooh") is SegmentKind.humming
    assert infer_kind("Twinkle twinkle") is SegmentKind.lullaby
    segs = [
        TranscriptSegment(0, 6, "Opening Music", ""),
        TranscriptSegment(6, 14, "Verse 1", "Twinkle | twinkle"),
        TranscriptSegment(14, 20, "Hook", "hmm hmm"),
    ]
    assert parse_transcript(to_tct(segs, 20)).ok


def test_generated_story_is_validated() -> None:
    from tonecraft.application.scripts.generate_script_use_case import (
        GenerateScriptRequest,
        build_script_prompt,
    )
    from tonecraft.domain.entities.script import ScriptDocType

    prompt = build_script_prompt(
        GenerateScriptRequest(ScriptDocType.storyscript, "T", "c", "s", "a")
    )
    assert "Version: 1" in prompt and "Camera:" in prompt and "Duration:" in prompt


def test_valid_script_returns_structured_scenes() -> None:
    from tonecraft.application.formats.validate_format_use_case import (
        FormatKind,
        ValidateFormatUseCase,
    )

    out = ValidateFormatUseCase().execute(FormatKind.script, SCRIPT).to_contract()
    scene = out["summary"]["scenes"][0]  # type: ignore[index]
    assert scene["durationSec"] == 12 and scene["camera"] == "slow push-in"
    assert scene["dialogue"][1] == {"speaker": "Luna", "text": "Good night, moon!", "delivery": ""}
    assert scene["actions"][0]["endSec"] == 4
    bad = ValidateFormatUseCase().execute(FormatKind.script, "nope").to_contract()
    assert bad["summary"] == {}


def test_speaking_scene_prompt_separates_voiceover_from_on_camera_lines() -> None:
    from tonecraft.application.scenes.generate_scene_use_case import (
        GenerateSceneRequest,
        SceneCharacter,
        performance_instruction,
    )

    req = GenerateSceneRequest(
        scene_id="s1",
        scene_index=1,
        visual_prompt="v",
        lyrics='Narrator: The moon yawned.\nLuna: "Good night, moon!"',
        lip_sync_intensity="speaking",
        character_ids=("c1",),
        characters=(SceneCharacter("c1", "Luna", "Lead"),),
    )
    text = performance_instruction(req, None, 10)
    assert "natural lip sync" in text
    on_cam, _, vo = text.partition("Off-screen narrator")
    assert "Luna:" in on_cam and "Narrator:" not in on_cam
    assert "Narrator: The moon yawned." in vo


def test_speaking_is_an_accepted_lip_sync_value() -> None:
    from tonecraft.application.scenes import direct_scenes_use_case as d
    from tonecraft.domain.entities.scene import LipSyncIntensity

    assert d._coerce_lip("speaking", LipSyncIntensity.ACTION_RESPONSE) is (
        LipSyncIntensity.SPEAKING
    )


def test_shorts_project_types_enforce_20_to_120_second_scripts() -> None:
    from tonecraft.application.formats.validate_format_use_case import (
        FormatKind,
        ValidateFormatUseCase,
    )

    uc = ValidateFormatUseCase()
    # SCRIPT is a single 12 s scene: fine for a normal story, too short for a Short.
    assert uc.execute(FormatKind.script, SCRIPT, project_type="short_story").valid
    short = uc.execute(FormatKind.script, SCRIPT, project_type="story_short")
    assert not short.valid and "20-120" in str(short.issues[0]["message"])
    head, scene = SCRIPT.split("\n\n", 1)

    def script_of(n: int) -> str:
        return head + "\n\n" + "\n".join(
            scene.replace("Scene 1", f"Scene {k}") for k in range(1, n + 1)
        )

    # Three 12 s scenes = 36 s and ten = 120 s (both in range); eleven = 132 s (too long).
    assert uc.execute(FormatKind.script, script_of(3), project_type="story_short").valid
    assert uc.execute(FormatKind.script, script_of(10), project_type="story_short").valid
    long_ = uc.execute(FormatKind.script, script_of(11), project_type="rhyme_short")
    assert not long_.valid and "132s" in str(long_.issues[0]["message"])
