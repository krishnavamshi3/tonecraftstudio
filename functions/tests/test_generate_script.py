"""GenerateScriptUseCase: pure prompt building/cleaning + the generation flow."""

from __future__ import annotations

from tonecraft.application.scripts.generate_script_use_case import (
    CastMember,
    GenerateScriptRequest,
    GenerateScriptUseCase,
    build_cast_list_text,
    build_script_prompt,
    clean_script_text,
)
from tonecraft.domain.entities.authenticated_user import AuthenticatedUser
from tonecraft.domain.entities.script import ScriptDocType
from tonecraft.domain.failures import ProviderFailure
from tonecraft.domain.result import Err, Ok
from tonecraft.infrastructure.ai.fakes.text_fake import FakeTextGeneration
from tonecraft.infrastructure.persistence.fakes import InMemoryLedger

USER = AuthenticatedUser("uid-1", "creator@example.com", True)


# --- pure helpers -------------------------------------------------------------
def test_build_cast_list_text_defaults_when_empty():
    assert build_cast_list_text([]).startswith("Luna")


def test_build_cast_list_text_truncates_style_dna():
    long = CastMember(name="Luna", role="Lead Character", style_dna="x" * 300)
    text = build_cast_list_text([long])
    assert text.startswith("@Luna = Luna (Lead Character: ")
    # 120-char cap on styleDna
    assert "x" * 120 in text
    assert "x" * 121 not in text


def test_clean_script_text_strips_code_fences():
    assert clean_script_text("```lyric\nType: lyric\nhi\n```") == "Type: lyric\nhi"
    assert clean_script_text("```\nhello\n```") == "hello"
    assert clean_script_text("  plain  ") == "plain"


def test_build_prompt_lyric_vs_storyscript():
    base = dict(
        title="Twinkle",
        concept="stars",
        visual_style="Felt",
        target_age="2-5",
    )
    lyric = build_script_prompt(
        GenerateScriptRequest(doc_type=ScriptDocType.lyric, **base)
    )
    story = build_script_prompt(
        GenerateScriptRequest(doc_type=ScriptDocType.storyscript, **base)
    )
    assert "Type: lyric" in lyric
    assert "nursery rhyme lyricist" in lyric
    assert "Type: storyscript" in story
    assert "storybook writer" in story


def test_build_prompt_includes_user_notes_and_cast():
    prompt = build_script_prompt(
        GenerateScriptRequest(
            doc_type=ScriptDocType.lyric,
            title="T",
            concept="c",
            visual_style="v",
            target_age="a",
            user_notes="make it jazzy",
            cast=[CastMember(name="Milo", role="Action Performer")],
        )
    )
    assert "make it jazzy" in prompt
    assert "Milo (Action Performer" in prompt


def test_story_prompt_revision_mode_includes_current_script_and_changes():
    base = dict(
        doc_type=ScriptDocType.storyscript,
        title="T",
        concept="A brave owl",
        visual_style="v",
        target_age="a",
        cast=[CastMember(name="Luna", role="Lead Character", style_dna="teal cloak")],
    )
    fresh = build_script_prompt(GenerateScriptRequest(**base))
    assert "REVISION MODE" not in fresh
    revised = build_script_prompt(
        GenerateScriptRequest(
            **base,
            user_notes="make scene 2 funnier",
            current_script="Type: storyscript\nTitle: Old",
        )
    )
    assert "REVISION MODE" in revised
    assert "Title: Old" in revised
    assert "make scene 2 funnier" in revised
    assert "Luna (Lead Character: teal cloak" in revised  # cast stays from the project
    assert "A brave owl" in revised  # so does the concept


def test_lyric_prompt_revision_mode_includes_current_lyrics_and_changes():
    base = dict(
        doc_type=ScriptDocType.lyric,
        title="T",
        concept="stars",
        visual_style="v",
        target_age="a",
    )
    assert "REVISION MODE" not in build_script_prompt(GenerateScriptRequest(**base))
    revised = build_script_prompt(
        GenerateScriptRequest(
            **base,
            user_notes="shorter chorus",
            current_script="Type: lyric\nTitle: Old",
        )
    )
    assert "REVISION MODE" in revised
    assert "Title: Old" in revised
    assert "shorter chorus" in revised


# --- use case -----------------------------------------------------------------
def _build(*, text="Type: lyric\nTitle: T\n[Hook]\nla la", fail=False):
    gen = FakeTextGeneration(text=text, fail=fail)
    ledger = InMemoryLedger()
    return GenerateScriptUseCase(gen, ledger), gen, ledger


def _req(doc=ScriptDocType.lyric, model=None):
    return GenerateScriptRequest(
        doc_type=doc,
        title="Twinkle",
        concept="stars",
        visual_style="Felt",
        target_age="2-5",
        agent_model=model,
        project_id="proj_1",
    )


def test_default_model_bills_one_credit():
    use_case, gen, ledger = _build()
    result = use_case.execute(_req(), USER)
    assert isinstance(result, Ok)
    assert result.value.doc_type is ScriptDocType.lyric
    assert result.value.model_used == "gemini-3.5-flash-lite"
    assert result.value.credits_used == 1
    assert gen.last_model == "gemini-3.5-flash-lite"
    assert ledger.entries[0].credits == 1
    assert ledger.entries[0].estimated_usd == 0.01  # round(1 * 0.015, 2)


def test_neon_model_bills_four_credits_and_story_label():
    use_case, _, ledger = _build()
    result = use_case.execute(
        _req(doc=ScriptDocType.storyscript, model="gemini-4-neon"), USER
    )
    assert isinstance(result, Ok)
    assert result.value.model_used == "gemini-4-neon"
    assert result.value.credits_used == 4
    assert ledger.entries[0].action == "AI Generated Story Script"


def test_invalid_model_falls_back_to_default():
    use_case, gen, _ = _build()
    use_case.execute(_req(model="totally-made-up"), USER)
    assert gen.last_model == "gemini-3.5-flash-lite"


def test_empty_output_is_provider_failure_and_not_billed():
    use_case, _, ledger = _build(text="   ```   ```  ")
    result = use_case.execute(_req(), USER)
    assert isinstance(result, Err)
    assert isinstance(result.failure, ProviderFailure)
    assert ledger.entries == []


def test_model_error_is_provider_failure():
    use_case, _, ledger = _build(fail=True)
    result = use_case.execute(_req(), USER)
    assert isinstance(result, Err)
    assert isinstance(result.failure, ProviderFailure)
    assert ledger.entries == []
