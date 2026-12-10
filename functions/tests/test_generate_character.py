"""GenerateCharacterImageUseCase: validation, model/credit selection, storage, ledger."""

from __future__ import annotations

from tonecraft.application.characters.generate_character_image_use_case import (
    GenerateCharacterImageUseCase,
    GenerateCharacterRequest,
)
from tonecraft.domain.entities.authenticated_user import AuthenticatedUser
from tonecraft.domain.failures import ProviderFailure, ValidationFailure
from tonecraft.domain.result import Err, Ok
from tonecraft.infrastructure.ai.fakes.image_fake import FakeImageGenerator
from tonecraft.infrastructure.persistence.fakes import InMemoryLedger
from tonecraft.infrastructure.storage.fakes import InMemoryImageStorage

USER = AuthenticatedUser("uid-1", "creator@example.com", True)


def _build(fail: bool = False):
    image = FakeImageGenerator(fail=fail)
    storage = InMemoryImageStorage()
    ledger = InMemoryLedger()
    return (
        GenerateCharacterImageUseCase(image, storage, ledger),
        image,
        storage,
        ledger,
    )


def test_blank_name_or_prompt_is_validation_error():
    use_case, _, storage, ledger = _build()
    result = use_case.execute(
        GenerateCharacterRequest(name="  ", prompt="an owl"), USER
    )
    assert isinstance(result, Err)
    assert isinstance(result.failure, ValidationFailure)
    assert storage.saved == []
    assert ledger.entries == []


def test_default_generation_bills_flash_lite_at_1k():
    use_case, image, storage, ledger = _build()
    result = use_case.execute(
        GenerateCharacterRequest(name="Luna", prompt="a starry owl girl"), USER
    )
    assert isinstance(result, Ok)
    assert result.value.model_used == "gemini-3.1-flash-lite-image"
    assert result.value.style_dna == "a starry owl girl"
    assert result.value.reference_image_url.startswith("/studio-files/char_ai_")
    # the full prompt (not the raw one) reached the model
    assert image.last_request is not None
    assert "a starry owl girl" in image.last_request.prompt
    assert len(storage.saved) == 1
    assert len(ledger.entries) == 1
    entry = ledger.entries[0]
    assert entry.owner_id == "uid-1"
    assert entry.project_id == "vault"
    assert entry.credits == 3
    # 3 * 0.015 rounded to cents (float repr matches legacy toFixed(2))
    assert entry.estimated_usd == 0.04


def test_pro_quality_selects_nano_banana():
    use_case, _, _, ledger = _build()
    result = use_case.execute(
        GenerateCharacterRequest(name="Luna", prompt="owl", quality="pro"), USER
    )
    assert isinstance(result, Ok)
    assert result.value.model_used == "gemini-nano-banana-3"
    assert ledger.entries[0].credits == 6


def test_explicit_pro_model_with_2k_bills_more():
    use_case, _, _, ledger = _build()
    result = use_case.execute(
        GenerateCharacterRequest(
            name="Luna",
            prompt="owl",
            image_model="gemini-3-pro-image",
            image_size="2K",
            project_id="proj_1",
            project_title="Bedtime",
        ),
        USER,
    )
    assert isinstance(result, Ok)
    assert result.value.model_used == "gemini-3-pro-image"
    entry = ledger.entries[0]
    assert entry.credits == 7
    assert entry.project_id == "proj_1"
    assert entry.project_title == "Bedtime"


def test_provider_error_maps_to_provider_failure_and_no_billing():
    use_case, _, storage, ledger = _build(fail=True)
    result = use_case.execute(
        GenerateCharacterRequest(name="Luna", prompt="owl"), USER
    )
    assert isinstance(result, Err)
    assert isinstance(result.failure, ProviderFailure)
    assert storage.saved == []
    assert ledger.entries == []
