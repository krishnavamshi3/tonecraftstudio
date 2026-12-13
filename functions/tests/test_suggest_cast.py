"""SuggestCastUseCase: prompt building, tolerant reply parsing, and the flow."""

from __future__ import annotations

import json

from tonecraft.application.cast.suggest_cast_use_case import (
    CandidateCharacter,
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
    matches, ideas = parsed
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
    matches, _ = parse_cast_suggestion(reply, [LUNA, MILO]) or ([], [])
    assert [m.character_id for m in matches] == ["char_luna"]


def test_parse_unknown_role_falls_back_to_costar():
    reply = _reply(matches=[{"characterId": "char_luna", "role": "Villain", "reason": ""}])
    matches, _ = parse_cast_suggestion(reply, [LUNA]) or ([], [])
    assert matches[0].role == "Co-Star"


def test_parse_drops_new_character_that_duplicates_an_existing_name():
    reply = _reply(
        newCharacters=[
            {"name": "luna", "role": "Lead Character", "description": ""},
            {"name": " ", "role": "x", "description": ""},
        ]
    )
    _, ideas = parse_cast_suggestion(reply, [LUNA]) or ([], [])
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
