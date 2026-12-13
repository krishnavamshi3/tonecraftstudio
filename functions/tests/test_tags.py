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


def test_director_block_carries_location_but_video_prompt_stays_lean():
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
    # The video prompt is lean: the starting frame carries the place.
    assert "Location (" not in prompt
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


def test_resolve_location_tag_validates_against_library():
    from tonecraft.domain.locations import LocationRef, resolve_location_tag

    locs = (LocationRef("Living Room"), LocationRef("Lawn"))
    assert resolve_location_tag("@livingroom", locs) == "@LivingRoom"  # canonical casing
    assert resolve_location_tag("LivingRoom", locs) == "@LivingRoom"  # '@' optional
    assert resolve_location_tag("@Moon", locs) is None  # hallucinated -> dropped
    assert resolve_location_tag("", locs) is None
    assert resolve_location_tag(None, locs, "Mimi plays on the @lawn") == "@Lawn"
    assert resolve_location_tag("@Moon", locs, "on the @Lawn") == "@Lawn"
    assert resolve_location_tag("@Lawn", ()) is None


def _raw(**kw):
    from tonecraft.domain.entities.scene import RawScene

    return RawScene(title="t", start_sec=0, end_sec=8, visual_prompt="v", camera_motion="c", **kw)


def test_recommend_normalize_keeps_only_known_location_tags():
    from tonecraft.application.scenes.recommend_scenes_use_case import normalize_scenes
    from tonecraft.domain.locations import LocationRef

    locs = (LocationRef("Lawn"),)
    out = normalize_scenes(
        [_raw(location_tag="@lawn"), _raw(location_tag="@Moon"), _raw()],
        24,
        [],
        True,
        "mixed",
        locs,
    )
    assert [s.location_tag for s in out] == ["@Lawn", None, None]
    assert out[0].to_contract()["locationTag"] == "@Lawn"
    # no library -> never assigned
    bare = normalize_scenes([_raw(location_tag="@Lawn")], 8, [], True, "mixed")
    assert bare[0].location_tag is None


def _plan(i, loc=None, visual="old"):
    from tonecraft.domain.entities.scene import LipSyncIntensity, ScenePlan, SectionType

    return ScenePlan(
        id=f"scene_{i}", index=i, title="t", start_sec=0, end_sec=8, duration_sec=8,
        lyrics="", section_type=SectionType.VERSE, character_ids=[], singing_character_id=None,
        lip_sync_intensity=LipSyncIntensity.ACTION_RESPONSE, visual_prompt=visual,
        camera_motion="c", extend_previous_scene=False, is_recommended_short=False,
        short_reason="", include_in_short=False, reuse_source_scene_id=None, location_tag=loc,
    )


def test_direct_merge_sets_keeps_and_infers_location():
    from tonecraft.application.scenes.direct_scenes_use_case import merge_scenes
    from tonecraft.domain.entities.scene import RawScenePatch
    from tonecraft.domain.locations import LocationRef

    locs = (LocationRef("Lawn"), LocationRef("Living Room"))
    scenes = (_plan(1), _plan(2, loc="@LivingRoom"), _plan(3, loc="@LivingRoom"), _plan(4))
    patches = [
        RawScenePatch("scene_1", location_tag="@lawn"),  # sets (canonical casing)
        RawScenePatch("scene_2"),  # omitted -> keeps
        RawScenePatch("scene_3", location_tag="@Moon"),  # unknown -> keeps current
        RawScenePatch("scene_4", visual_prompt="Mimi on the @Lawn"),  # infers from new prompt
    ]
    out = merge_scenes(scenes, patches, [], "mixed", "all", 0, locs)
    assert [s.location_tag for s in out] == ["@Lawn", "@LivingRoom", "@LivingRoom", "@Lawn"]


def test_direct_handler_round_trips_scene_location_tag():
    from tonecraft.interface.direct_scenes_handler import _to_scene_plan

    s = _to_scene_plan({"id": "scene_1", "index": 1, "locationTag": "@Lawn"})
    assert s.location_tag == "@Lawn"
    assert _to_scene_plan({"id": "scene_2", "index": 2}).location_tag is None
