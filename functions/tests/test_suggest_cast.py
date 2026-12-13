"""SuggestCastUseCase: prompt building, tolerant reply parsing, and the flow."""

from __future__ import annotations

import json

from tonecraft.application.cast.suggest_cast_use_case import (
    CandidateCharacter,
    KnownPlace,
    SuggestCastRequest,
    SuggestCastUseCase,
    build_cast_prompt,
    parse_cast_suggestion,
)
from tonecraft.domain.entities.authenticated_user import AuthenticatedUser
from tonecraft.domain.failures import ProviderFailure, ValidationFailure
from tonecraft.domain.result import Err, Ok
from tonecraft.infrastructure.ai.fakes.text_fake import FakeTextGeneration
from tonecraft.infrastructure.persistence.fakes import InMemoryLedger

USER = AuthenticatedUser("uid-1", "creator@example.com", True)
LUNA = CandidateCharacter(id="char_luna", name="Luna", tag="@Luna", style_dna="teal cloak owl")
MILO = CandidateCharacter(id="char_milo", name="Milo", tag="@Milo", style_dna="orange fox")


def _req(**kw):
    base = dict(
        title="Brave Owl",
        concept="An owl and her fox friend find the moon",
        candidates=[LUNA, MILO],
    )
    base.update(kw)
    return SuggestCastRequest(**base)


def _reply(**kw):
    data = {
        "matches": [
            {"characterId": "char_luna", "role": "Lead Character", "reason": "An owl hero."}
        ],
        "newCharacters": [{"name": "Pip", "role": "Sidekick", "description": "A tiny firefly."}],
    }
    data.update(kw)
    return json.dumps(data)


def test_prompt_lists_candidates_with_ids_and_concept():
    prompt = build_cast_prompt(_req())
    assert 'id="char_luna"' in prompt
    assert "@Milo" in prompt
    assert "An owl and her fox friend" in prompt
    assert "Lead Character" in prompt  # the allowed roles are spelled out


def test_prompt_handles_no_candidates():
    assert "none" in build_cast_prompt(_req(candidates=[])).lower()


def test_parse_valid_reply():
    parsed = parse_cast_suggestion(_reply(), [LUNA, MILO])
    assert parsed is not None
    matches, ideas, _ = parsed
    assert [(m.character_id, m.role) for m in matches] == [("char_luna", "Lead Character")]
    assert [(i.name, i.role) for i in ideas] == [("Pip", "Sidekick")]


def test_parse_strips_code_fences():
    assert parse_cast_suggestion(f"```json\n{_reply()}\n```", [LUNA]) is not None


def test_parse_drops_unknown_and_duplicate_ids():
    reply = _reply(
        matches=[
            {"characterId": "char_ghost", "role": "Lead Character", "reason": "x"},
            {"characterId": "char_luna", "role": "Lead Character", "reason": "a"},
            {"characterId": "char_luna", "role": "Sidekick", "reason": "dup"},
        ]
    )
    matches, _, _ = parse_cast_suggestion(reply, [LUNA, MILO]) or ([], [], [])
    assert [m.character_id for m in matches] == ["char_luna"]


def test_parse_unknown_role_falls_back_to_costar():
    reply = _reply(matches=[{"characterId": "char_luna", "role": "Villain", "reason": ""}])
    matches, _, _ = parse_cast_suggestion(reply, [LUNA]) or ([], [], [])
    assert matches[0].role == "Co-Star"


def test_parse_drops_new_character_that_duplicates_an_existing_name():
    reply = _reply(
        newCharacters=[
            {"name": "luna", "role": "Lead Character", "description": ""},
            {"name": " ", "role": "x", "description": ""},
        ]
    )
    _, ideas, _ = parse_cast_suggestion(reply, [LUNA]) or ([], [], [])
    assert ideas == []


def test_parse_rejects_non_json():
    assert parse_cast_suggestion("sorry, no", [LUNA]) is None
    assert parse_cast_suggestion("[1, 2]", [LUNA]) is None


def _build(text=None, fail=False):
    gen = FakeTextGeneration(text=_reply() if text is None else text, fail=fail)
    ledger = InMemoryLedger()
    return SuggestCastUseCase(gen, ledger), gen, ledger


def test_execute_returns_suggestion_and_bills_one_credit():
    use_case, gen, ledger = _build()
    result = use_case.execute(_req(project_id="proj_1"), USER)
    assert isinstance(result, Ok)
    assert result.value.credits_used == 1
    contract = result.value.to_contract()
    assert contract["matches"][0]["characterId"] == "char_luna"  # type: ignore[index]
    assert contract["newCharacters"][0]["name"] == "Pip"  # type: ignore[index]
    assert ledger.entries[0].action == "AI Cast Suggestion"
    assert gen.last_model == "gemini-3.5-flash-lite"


def test_empty_concept_is_a_validation_error_and_bills_nothing():
    use_case, gen, ledger = _build()
    result = use_case.execute(_req(concept="  "), USER)
    assert isinstance(result, Err) and isinstance(result.failure, ValidationFailure)
    assert gen.last_prompt is None and ledger.entries == []


def test_provider_failure_and_garbage_reply_are_provider_failures_without_billing():
    for kwargs in ({"fail": True}, {"text": "not json"}):
        use_case, _, ledger = _build(**kwargs)
        result = use_case.execute(_req(), USER)
        assert isinstance(result, Err) and isinstance(result.failure, ProviderFailure)
        assert ledger.entries == []


def test_prompt_includes_script_existing_cast_and_asks_for_props():
    prompt = build_cast_prompt(
        _req(script_text="[Scene 1] Luna carries the red toy in a basket", cast_names=["Milo"])
    )
    assert "SCRIPT / LYRICS SO FAR" in prompt
    assert "red toy in a basket" in prompt
    assert "ALREADY IN THE CAST" in prompt and "Milo" in prompt
    assert '"props"' in prompt and "baskets" in prompt


def test_parse_keeps_props_without_a_role_and_drops_cast_duplicates():
    reply = _reply(
        newCharacters=[
            {
                "name": "Red toy",
                "kind": "prop",
                "role": "Sidekick",
                "description": "A red wooden car.",
            },
            {"name": "Basket", "kind": "PROP", "description": "Wicker."},
            {"name": "Pip", "kind": "character", "role": "Sidekick", "description": "Firefly."},
            {"name": "Milo", "kind": "character", "role": "Co-Star", "description": "dup of cast"},
        ]
    )
    _, ideas, _ = parse_cast_suggestion(reply, [LUNA], ["Milo"]) or ([], [], [])
    assert [(i.name, i.kind, i.role) for i in ideas] == [
        ("Red toy", "prop", ""),
        ("Basket", "prop", ""),
        ("Pip", "character", "Sidekick"),
    ]


def test_script_alone_is_enough_and_contract_carries_kind():
    use_case, _, _ = _build(
        text=_reply(newCharacters=[{"name": "Basket", "kind": "prop", "description": "Wicker"}])
    )
    result = use_case.execute(_req(concept="", script_text="Type: lyric\nLuna hugs a basket"), USER)
    assert isinstance(result, Ok)
    idea = result.value.to_contract()["newCharacters"][0]  # type: ignore[index]
    assert idea["kind"] == "prop" and idea["role"] == ""


def test_prompt_lists_existing_places_and_asks_for_new_ones():
    prompt = build_cast_prompt(
        _req(places=[KnownPlace(name="Kitchen", tag="@Kitchen", description="Yellow walls")])
    )
    assert (
        "EXISTING PLACES (already" in prompt and "@Kitchen" in prompt and "Yellow walls" in prompt
    )
    assert '"newPlaces"' in prompt
    assert "EXISTING PLACES (already" not in build_cast_prompt(_req())


def test_parse_new_places_drops_known_places_and_duplicates():
    reply = _reply(
        newPlaces=[
            {"name": "Kitchen", "description": "already have it"},
            {"name": "garden", "description": "Green lawn"},
            {"name": "Garden", "description": "dup"},
            {"name": "  ", "description": "nameless"},
            {"name": "Treehouse", "description": "Wooden"},
        ]
    )
    known = [KnownPlace(name="Kitchen", tag="@Kitchen"), KnownPlace(name="Shed", tag="@Garden")]
    parsed = parse_cast_suggestion(reply, [LUNA], None, known)
    assert parsed is not None
    # '@Garden' is the Shed's tag, so a place called Garden would clash with it.
    assert [p.name for p in parsed[2]] == ["Treehouse"]


def test_contract_carries_new_places():
    use_case, _, _ = _build(
        text=_reply(newPlaces=[{"name": "Garden", "description": "Green lawn"}])
    )
    result = use_case.execute(_req(), USER)
    assert isinstance(result, Ok)
    assert result.value.to_contract()["newPlaces"] == [  # type: ignore[index]
        {"name": "Garden", "description": "Green lawn"}
    ]


def test_prompt_makes_props_a_separate_required_list():
    prompt = build_cast_prompt(_req(concept="Luna has a red toy and a blue toy"))
    assert '"props": [' in prompt
    assert "EVERY physical object" in prompt
    assert "ONE prop per distinct item" in prompt


def test_parse_reads_the_props_list_as_roleless_props_and_dedupes():
    reply = _reply(
        newCharacters=[{"name": "Pip", "role": "Sidekick", "description": "Firefly"}],
        props=[
            {"name": "Red toy", "description": "Red wooden car"},
            {"name": "Blue toy", "description": "Blue ball"},
            {"name": "red toy", "description": "dup"},
            {"name": "Milo", "description": "already cast"},
            {"name": "  "},
        ],
    )
    parsed = parse_cast_suggestion(reply, [LUNA], ["Milo"])
    assert parsed is not None
    assert [(i.name, i.kind, i.role) for i in parsed[1]] == [
        ("Pip", "character", "Sidekick"),
        ("Red toy", "prop", ""),
        ("Blue toy", "prop", ""),
    ]
