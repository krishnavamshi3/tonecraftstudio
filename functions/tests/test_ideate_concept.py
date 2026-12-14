"""IdeateConceptUseCase: prompt, tolerant parsing, and the flow."""

from __future__ import annotations

import json

from tonecraft.application.cast.suggest_cast_use_case import CandidateCharacter
from tonecraft.application.ideation.ideate_concept_use_case import (
    IdeateConceptUseCase,
    IdeateRequest,
    build_ideation_prompt,
    parse_ideation,
)
from tonecraft.domain.entities.authenticated_user import AuthenticatedUser
from tonecraft.domain.failures import ProviderFailure, ValidationFailure
from tonecraft.domain.result import Err, Ok
from tonecraft.infrastructure.ai.fakes.text_fake import FakeTextGeneration
from tonecraft.infrastructure.persistence.fakes import InMemoryLedger

USER = AuthenticatedUser("uid-1", "creator@example.com", True)
LUNA = CandidateCharacter(id="char_luna", name="Luna", tag="@Luna", style_dna="teal owl")


def _req(**kw) -> IdeateRequest:
    base = dict(
        title="Midnight Feed",
        idea="A mother gently feeds her sleepy toddler at midnight",
        target_duration_sec=40,
        audio_notes="soft lullaby, rain",
        candidates=[LUNA],
    )
    base.update(kw)
    return IdeateRequest(**base)


def _reply(**kw) -> str:
    data = {
        "concept": "A quiet midnight feed that ends in sleep.",
        "look": "Pastel bedroom, dim amber lamp, blue moonlight, premium 3D film finish.",
        "outline": [
            {
                "title": "Midnight",
                "summary": "Mother feeds Mimi.",
                "durationSec": 8,
                "camera": "locked-off overhead",
                "enter": "Mimi nestled",
                "exit": "Mimi's eyes closing",
            },
            {"title": "", "summary": "dropped: no title"},
            {"title": "Sleep", "summary": "Mimi falls asleep."},
        ],
        "matches": [{"characterId": "char_luna", "role": "Lead Character", "reason": "fits"}],
        "newCharacters": [{"name": "Mimi", "role": "Co-Star", "description": "A toddler."}],
        "newPlaces": [{"name": "Bedroom", "description": "Pastel room."}],
    }
    data.update(kw)
    return json.dumps(data)


def _uc(text=None, fail=False):
    gen = FakeTextGeneration(text=_reply() if text is None else text, fail=fail)
    ledger = InMemoryLedger()
    return IdeateConceptUseCase(gen, ledger), gen, ledger


def test_prompt_carries_idea_length_audio_and_asks_for_the_bible():
    p = build_ideation_prompt(_req())
    assert "gently feeds her sleepy toddler" in p
    assert "exactly 5 scenes" in p  # 40 s / 8 s
    assert "soft lullaby, rain" in p
    assert '"look"' in p and 'id="char_luna"' in p


def test_parse_keeps_valid_scenes_and_cast():
    concept, look, outline, cast = parse_ideation(_reply(), _req())
    assert concept.startswith("A quiet")
    assert "amber lamp" in look
    assert [s.title for s in outline] == ["Midnight", "Sleep"]
    assert outline[0].duration_sec == 8 and outline[1].duration_sec is None
    matches, ideas, places = cast
    assert matches[0].character_id == "char_luna"
    assert ideas[0].name == "Mimi" and places[0].name == "Bedroom"


def test_parse_rejects_missing_essentials_and_garbage():
    assert parse_ideation("not json", _req()) is None
    assert parse_ideation(_reply(look=""), _req()) is None
    assert parse_ideation(_reply(outline=[]), _req()) is None


def test_execute_bills_and_returns_contract():
    uc, _, ledger = _uc()
    res = uc.execute(_req(), USER)
    assert isinstance(res, Ok)
    body = res.value.to_contract()
    assert body["look"] and body["outline"][0]["camera"] == "locked-off overhead"
    assert body["outlineText"].startswith("1. Midnight: Mother feeds Mimi.")
    assert body["newCharacters"][0]["name"] == "Mimi"
    assert len(ledger.entries) == 1


def test_execute_requires_an_idea_and_maps_failures():
    uc, _, ledger = _uc()
    err = uc.execute(_req(idea="  "), USER)
    assert isinstance(err, Err) and isinstance(err.failure, ValidationFailure)
    uc, _, ledger = _uc(fail=True)
    err = uc.execute(_req(), USER)
    assert isinstance(err, Err) and isinstance(err.failure, ProviderFailure)
    assert not ledger.entries
    uc, _, ledger = _uc(text="nope")
    err = uc.execute(_req(), USER)
    assert isinstance(err, Err) and isinstance(err.failure, ProviderFailure)
    assert not ledger.entries
