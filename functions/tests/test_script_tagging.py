"""tag_cast_mentions: guarantees '@Tag' references for cast members."""

from __future__ import annotations

from tonecraft.application.scripts.generate_script_use_case import (
    CastMember,
    GenerateScriptRequest,
    GenerateScriptUseCase,
    build_script_prompt,
)
from tonecraft.domain.entities.authenticated_user import AuthenticatedUser
from tonecraft.domain.entities.script import ScriptDocType
from tonecraft.domain.formats.script_format import parse_script
from tonecraft.domain.formats.script_tagging import tag_cast_mentions
from tonecraft.domain.result import Ok
from tonecraft.infrastructure.ai.fakes.text_fake import FakeTextGeneration
from tonecraft.infrastructure.persistence.fakes import InMemoryLedger

CAST = [("Mimi", "@Mimi"), ("Milo", "@Milo"), ("Mimi – Kitchen", "@MimiKitchen")]

BARE = """Type: storyscript
Version: 1
Title: Bake Day
Language: en
Cast: Mimi, Milo

[Scene 1: Dough]
Duration: 10
Mood: warm
Setting: Mimi's cozy kitchen at dawn
Characters: Mimi, Milo
Camera: slow push-in
Dialogue:
Narrator: Mimi loves baking.
Mimi: "Milo, pass the flour!"
Action:
Mimi: kneads the dough while Milo watches [0-5]
Milo: Hands her the flour [5-10]
"""


def test_tags_structural_positions_and_prose_but_not_spoken_words():
    out = tag_cast_mentions(BARE, CAST)
    assert "Cast: @Mimi, @Milo" in out
    assert "Characters: @Mimi, @Milo" in out
    assert '@Mimi: "Milo, pass the flour!"' in out  # speaker tagged, speech untouched
    assert "Narrator: Mimi loves baking." in out  # narration is spoken: untouched
    assert "@Mimi: kneads the dough while @Milo watches [0-5]" in out
    assert "@Milo: Hands her the flour [5-10]" in out
    assert "Setting: @Mimi's cozy kitchen at dawn" in out


def test_is_idempotent_and_keeps_existing_tags():
    once = tag_cast_mentions(BARE, CAST)
    assert tag_cast_mentions(once, CAST) == once
    assert "@@" not in once


def test_longer_variant_name_wins_over_its_parent_and_unknowns_are_kept():
    text = "Setting: Mimi – Kitchen bakes; Pip watches\nCharacters: Mimi – Kitchen, Pip"
    out = tag_cast_mentions(text, CAST)
    assert "Setting: @MimiKitchen bakes; Pip watches" in out
    assert "Characters: @MimiKitchen, Pip" in out  # Pip is not in the cast


def test_tagged_script_still_parses_and_resolves_every_character():
    out = tag_cast_mentions(BARE, CAST)
    res = parse_script(out, ("Mimi", "@Mimi", "Milo", "@Milo"), ("@Kitchen",))
    assert not res.issues, res.issues
    assert res.document is not None
    assert res.document.scenes[0].characters == ("Mimi", "Milo")


def test_prompt_always_demands_tags_even_without_locations():
    req = GenerateScriptRequest(
        doc_type=ScriptDocType.storyscript,
        title="T",
        concept="c",
        visual_style="v",
        target_age="a",
        cast=[CastMember(name="Mimi", role="Lead Character", tag="@Mimi")],
    )
    prompt = build_script_prompt(req)
    assert "TAGGING (required)" in prompt
    assert "Cast: @Mimi" in prompt
    assert '@Name1: (whispering, curious) "A short line of spoken dialogue."' in prompt


def test_use_case_tags_a_model_reply_that_used_bare_names():
    uc = GenerateScriptUseCase(FakeTextGeneration(text=BARE), InMemoryLedger())
    req = GenerateScriptRequest(
        doc_type=ScriptDocType.storyscript,
        title="Bake Day",
        concept="c",
        visual_style="v",
        target_age="a",
        cast=[
            CastMember(name="Mimi", role="Lead Character", tag="@Mimi"),
            CastMember(name="Milo", role="Co-Star", tag="@Milo"),
        ],
    )
    res = uc.execute(req, AuthenticatedUser("u", "u@example.com", True))
    assert isinstance(res, Ok)
    text = res.value.script_text
    assert "Characters: @Mimi, @Milo" in text
    assert "@Mimi: kneads" in text
    assert res.value.issues == []


def test_lyric_characters_singer_and_inline_action_are_tagged_but_lyrics_are_not():
    lyric = (
        "Type: lyric\nTitle: T\n\n[Hook]\nCharacters: Mimi, Milo\nSinger: Mimi\n"
        "Lyrics:\nMimi and Milo bake a cake\nAction: Milo stirs the bowl\n"
    )
    out = tag_cast_mentions(lyric, CAST)
    assert "Characters: @Mimi, @Milo" in out
    assert "Singer: @Mimi" in out
    assert "Mimi and Milo bake a cake" in out  # sung words untouched
    assert "Action: @Milo stirs the bowl" in out
