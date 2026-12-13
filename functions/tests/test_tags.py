from tonecraft.domain.formats.script_format import parse_script
from tonecraft.domain.tags import extract_tags, make_tag, normalize_tag, unresolved_tags

SCRIPT = """Type: storyscript
Version: 1
Title: T
Cast: @Mimi, Milo

[Scene 1: Hi]
Duration: 8
Mood: calm
Setting: Morning in @LivingRoom
Location: @LivingRoom
Characters: @Mimi
Camera: wide
Dialogue:
@Mimi: "Hello @Milo!"
Action:
@Mimi: waves at @Teddy [0-4]
"""


def test_make_tag():
    assert make_tag("Mimi") == "@Mimi"
    assert make_tag("living room") == "@LivingRoom"
    assert make_tag("  ") == ""
    assert make_tag("123") == ""


def test_extract_and_unresolved():
    assert extract_tags("hi @Mimi and @mimi, mail a@b.com @Teddy") == ["@Mimi", "@Teddy"]
    assert unresolved_tags("@Mimi @Bob", {"mimi"}) == ["@Bob"]
    assert normalize_tag("@Mimi") == "mimi"


def test_tagged_script_valid_with_libraries():
    r = parse_script(SCRIPT, ("@Mimi", "Milo", "@Teddy"), ("@LivingRoom",))
    assert r.ok, r.issues
    assert r.document.scenes[0].location == "@LivingRoom"
    assert r.document.scenes[0].characters == ("Mimi",)


def test_unknown_tags_raise_validation():
    r = parse_script(SCRIPT, ("Mimi", "Milo"), ("@Lawn",))
    msgs = [i.message for i in r.issues]
    assert any("unknown location '@LivingRoom'" in m for m in msgs)
    assert any("unknown tag '@Teddy'" in m for m in msgs)
    assert any("unknown tag '@LivingRoom'" in m for m in msgs)


def test_plain_scripts_unchanged_without_locations():
    r = parse_script(SCRIPT.replace("@Teddy", "teddy"), ("Mimi", "Milo"))
    assert r.ok, r.issues


def test_script_prompt_carries_tags_and_locations():
    from tonecraft.application.scripts.generate_script_use_case import (
        CastMember,
        GenerateScriptRequest,
        LocationInfo,
        build_script_prompt,
    )
    from tonecraft.domain.entities.script import ScriptDocType

    prompt = build_script_prompt(
        GenerateScriptRequest(
            doc_type=ScriptDocType.storyscript,
            title="T",
            concept="c",
            visual_style="v",
            target_age="a",
            cast=[CastMember("Mimi", "Lead Character", "grey eyes")],
            locations=[LocationInfo("Living Room", "cozy, sunlit")],
        )
    )
    assert "@Mimi = Mimi" in prompt
    assert "@LivingRoom = Living Room: cozy, sunlit" in prompt


def test_frame_prompt_resolves_location_and_tagged_characters():
    from tonecraft.application.frames.generate_frame_use_case import (
        FrameCharacter,
        GenerateFrameRequest,
        build_frame_prompt,
        scene_characters,
        scene_location,
    )
    from tonecraft.domain.locations import LocationRef

    req = GenerateFrameRequest(
        scene_id="s1",
        scene_index=1,
        scene_title="Hi",
        section_type="verse",
        visual_prompt="@Mimi waves in @LivingRoom",
        characters=(FrameCharacter("c1", "Mimi", "Lead"), FrameCharacter("c2", "Milo", "Co")),
        locations=(LocationRef("Living Room", description="sunlit sofa"),),
    )
    assert [c.name for c in scene_characters(req)] == ["Mimi"]  # tag pulls Mimi in, not Milo
    assert scene_location(req).name == "Living Room"
    assert "LOCATION CONSISTENCY: this scene takes place in Living Room (@LivingRoom)" in (
        build_frame_prompt(req, [], None)
    )


def test_scene_prompt_and_director_blocks_carry_location():
    from tonecraft.application.scenes.generate_scene_use_case import (
        GenerateSceneRequest,
        build_scene_prompt,
    )
    from tonecraft.domain.locations import LocationRef, locations_block

    loc = LocationRef("Lawn", description="green, picket fence")
    req = GenerateSceneRequest(
        scene_id="s", scene_index=1, visual_prompt="@Mimi runs across @Lawn", locations=(loc,)
    )
    prompt = build_scene_prompt(req, mode="fresh", ref_notes=[], perf="", duration=8)
    assert "Location (@Lawn, Lawn): green, picket fence" in prompt
    assert '@Lawn: "Lawn" — green, picket fence' in locations_block((loc,))
    assert locations_block(()) == ""


def test_explicit_scene_location_tag_selects_location_without_prompt_mention():
    from tonecraft.application.frames.generate_frame_use_case import (
        GenerateFrameRequest,
        scene_location,
    )
    from tonecraft.domain.locations import LocationRef

    req = GenerateFrameRequest(
        scene_id="s",
        scene_index=1,
        scene_title="t",
        section_type="verse",
        visual_prompt="a quiet moment",
        locations=(LocationRef("Living Room"), LocationRef("Lawn")),
        location_tag="@lawn",
    )
    assert scene_location(req).name == "Lawn"
    assert scene_location(GenerateFrameRequest("s", 1, "t", "v", "no tags")) is None
