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
    result = use_case.execute(GenerateCharacterRequest(name="  ", prompt="an owl"), USER)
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
    result = use_case.execute(GenerateCharacterRequest(name="Luna", prompt="owl"), USER)
    assert isinstance(result, Err)
    assert isinstance(result.failure, ProviderFailure)
    assert storage.saved == []
    assert ledger.entries == []


def test_location_kind_uses_location_template_and_16x9():
    use_case, image, _, ledger = _build()
    result = use_case.execute(
        GenerateCharacterRequest(name="Lawn", prompt="green lawn, picket fence", kind="location"),
        USER,
    )
    assert isinstance(result, Ok)
    assert "LOCATION reference" in image.last_request.prompt
    assert image.last_request.aspect_ratio == "16:9"
    assert 'location "Lawn"' in ledger.entries[0].action


def test_prop_kind_uses_prop_template_square_and_prop_ledger_label():
    use_case, image, _, ledger = _build()
    result = use_case.execute(
        GenerateCharacterRequest(name="Red toy", prompt="red wooden toy car", kind="prop"),
        USER,
    )
    assert isinstance(result, Ok)
    assert "PROP reference" in image.last_request.prompt
    assert "red wooden toy car" in image.last_request.prompt
    assert image.last_request.aspect_ratio == "1:1"
    assert 'prop "Red toy"' in ledger.entries[0].action


STORAGE = "https://firebasestorage.googleapis.com/v0/b/x/o/characters%2Fu%2Fc%2Fmain_1?alt=media"


def _build_with_media(fail_media: bool = False):
    from tonecraft.infrastructure.media.fakes import InMemoryMediaFetch

    image = FakeImageGenerator()
    media = InMemoryMediaFetch(data=b"ref-bytes", mime_type="image/png", fail=fail_media)
    use_case, _, storage, ledger = _build()
    use_case = GenerateCharacterImageUseCase(
        image, storage, ledger, media_fetch=media
    )
    return use_case, image, ledger


def test_reference_images_are_attached_and_prompt_says_how_to_use_them():
    use_case, image, _ = _build_with_media()
    result = use_case.execute(
        GenerateCharacterRequest(
            name="Mimi",
            prompt="a cat girl",
            reference_image_urls=(STORAGE, STORAGE, STORAGE, STORAGE),
        ),
        USER,
    )
    assert isinstance(result, Ok)
    sent = image.last_request
    assert sent is not None
    assert len(sent.reference_images) == 3  # capped
    assert "attached reference image" in sent.prompt
    assert "a cat girl" in sent.prompt


def test_no_reference_images_means_no_reference_wording():
    use_case, image, _ = _build_with_media()
    use_case.execute(GenerateCharacterRequest(name="Mimi", prompt="a cat girl"), USER)
    assert image.last_request is not None
    assert image.last_request.reference_images == ()
    assert "reference image(s)" not in image.last_request.prompt


def test_reference_urls_must_be_our_storage_not_arbitrary_hosts():
    use_case, image, ledger = _build_with_media()
    result = use_case.execute(
        GenerateCharacterRequest(
            name="Mimi",
            prompt="a cat girl",
            reference_image_urls=("http://169.254.169.254/computeMetadata/v1/",),
        ),
        USER,
    )
    assert isinstance(result, Err)
    assert isinstance(result.failure, ValidationFailure)
    assert image.last_request is None and ledger.entries == []


def test_unloadable_reference_is_a_validation_error_and_costs_nothing():
    use_case, image, ledger = _build_with_media(fail_media=True)
    result = use_case.execute(
        GenerateCharacterRequest(name="Mimi", prompt="x", reference_image_urls=(STORAGE,)),
        USER,
    )
    assert isinstance(result, Err)
    assert isinstance(result.failure, ValidationFailure)
    assert image.last_request is None and ledger.entries == []


def test_model_returning_no_image_surfaces_its_reason_and_bills_nothing():
    from tonecraft.domain.ports import ImageGenerationError

    class Declining(FakeImageGenerator):
        def generate(self, request):  # type: ignore[no-untyped-def]
            raise ImageGenerationError("The image model declined this request (safety filter).")

    _, _, storage, ledger = _build()
    use_case = GenerateCharacterImageUseCase(Declining(), storage, ledger)
    result = use_case.execute(GenerateCharacterRequest(name="Mimi", prompt="x"), USER)
    assert isinstance(result, Err)
    assert isinstance(result.failure, ProviderFailure)
    assert "safety filter" in result.failure.message
    assert ledger.entries == []


def test_edit_mode_attaches_base_image_and_allows_blank_prompt():
    from tonecraft.infrastructure.media.fakes import InMemoryMediaFetch

    image, storage, ledger = FakeImageGenerator(), InMemoryImageStorage(), InMemoryLedger()
    media = InMemoryMediaFetch(data=b"png", mime_type="image/png")
    use_case = GenerateCharacterImageUseCase(image, storage, ledger, media_fetch=media)
    result = use_case.execute(
        GenerateCharacterRequest(
            name="Mimi",
            prompt="",
            base_image_url="https://x/mimi.png",
            edit_instruction="change the eyes to grey",
        ),
        USER,
    )
    assert isinstance(result, Ok)
    assert media.last_url == "https://x/mimi.png"
    assert len(image.last_request.reference_images) == 1
    assert "change the eyes to grey" in image.last_request.prompt
    assert ledger.entries[0].action.startswith("Edited")


def test_edit_without_base_image_or_fetch_fails_validation():
    use_case, *_ = _build()
    no_base = use_case.execute(
        GenerateCharacterRequest(name="Mimi", prompt="", edit_instruction="x"), USER
    )
    assert isinstance(no_base.failure, ValidationFailure)
    no_fetch = use_case.execute(
        GenerateCharacterRequest(
            name="Mimi", prompt="", edit_instruction="x", base_image_url="https://x/a.png"
        ),
        USER,
    )
    assert isinstance(no_fetch.failure, ValidationFailure)


def test_group_kind_sends_every_member_reference_and_group_prompt():
    use_case, image, _ = _build_with_media()
    result = use_case.execute(
        GenerateCharacterRequest(
            name="Mimi & Mum",
            prompt="Mimi and Mum together",
            kind="group",
            reference_image_urls=(STORAGE,) * 6,
        ),
        USER,
    )
    assert isinstance(result, Ok)
    sent = image.last_request
    assert sent is not None
    assert len(sent.reference_images) == 5  # group cap, not the 3 of a normal look
    assert "GROUP character reference" in sent.prompt
    assert "Mimi and Mum together" in sent.prompt
    assert sent.aspect_ratio == "1:1"
