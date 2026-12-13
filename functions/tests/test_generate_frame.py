"""GenerateFrameUseCase: model/size/credits selection, references, prompt, ledger."""

from __future__ import annotations

from tonecraft.application.frames.generate_frame_use_case import (
    FrameCharacter,
    GenerateFrameRequest,
    GenerateFrameUseCase,
    build_frame_prompt,
)
from tonecraft.domain.entities.authenticated_user import AuthenticatedUser
from tonecraft.domain.failures import ProviderFailure, ValidationFailure
from tonecraft.domain.result import Err, Ok
from tonecraft.infrastructure.ai.fakes.image_fake import FakeImageGenerator
from tonecraft.infrastructure.media.fakes import InMemoryMediaFetch
from tonecraft.infrastructure.persistence.fakes import InMemoryLedger
from tonecraft.infrastructure.storage.fakes import InMemoryImageStorage

USER = AuthenticatedUser("uid-1", "creator@example.com", True)
LUNA = FrameCharacter(
    id="char_luna",
    name="Luna",
    role="Singer",
    style_dna="starry owl girl",
    reference_image_url="https://store/luna.png",
)


def _build(*, image=None, media=None):
    image = image or FakeImageGenerator()
    storage = InMemoryImageStorage()
    media = media or InMemoryMediaFetch(data=b"img", mime_type="image/png")
    ledger = InMemoryLedger()
    return GenerateFrameUseCase(image, storage, media, ledger), image, storage, ledger


def _request(**kw) -> GenerateFrameRequest:
    base = dict(
        scene_id="scene_1",
        scene_index=1,
        scene_title="Opening",
        section_type="Intro",
        visual_prompt="Luna on a hill.",
    )
    base.update(kw)
    return GenerateFrameRequest(**base)


def test_missing_scene_id_is_validation_error():
    use_case, _, storage, ledger = _build()
    result = use_case.execute(_request(scene_id="  "), USER)
    assert isinstance(result, Err)
    assert isinstance(result.failure, ValidationFailure)
    assert storage.saved == []
    assert ledger.entries == []


def test_draft_uses_lite_model_1k_and_bills_2():
    use_case, image, storage, ledger = _build()
    result = use_case.execute(_request(tier="draft"), USER)
    assert isinstance(result, Ok)
    assert result.value.model_used == "gemini-3.1-flash-lite-image"
    assert result.value.credits_used == 2
    assert result.value.to_contract()["imageSize"] == "640px low-res"
    assert "CHARACTER PROMINENCE" in image.last_request.prompt
    # Draft never sends an image_size to the model.
    assert image.last_request is not None
    assert image.last_request.image_size is None
    assert ledger.entries[0].credits == 2
    assert len(storage.saved) == 1


def test_final_pro_2k_bills_7():
    use_case, image, _, ledger = _build()
    result = use_case.execute(
        _request(tier="final", image_model="gemini-3-pro-image", image_size="2K"),
        USER,
    )
    assert isinstance(result, Ok)
    assert result.value.model_used == "gemini-3-pro-image"
    assert result.value.image_size == "2K"
    assert result.value.credits_used == 7
    assert image.last_request is not None
    assert image.last_request.image_size == "2K"


def test_final_lite_ignores_requested_size_stays_1k():
    use_case, _, _, _ = _build()
    result = use_case.execute(
        _request(tier="final", image_model="gemini-3.1-flash-lite-image", image_size="4K"),
        USER,
    )
    assert isinstance(result, Ok)
    assert result.value.image_size == "1K"  # lite is 1K-only
    assert result.value.credits_used == 3


def test_character_sheet_reference_is_attached():
    use_case, image, _, _ = _build()
    use_case.execute(
        _request(character_ids=("char_luna",), characters=(LUNA,)),
        USER,
    )
    assert image.last_request is not None
    assert len(image.last_request.reference_images) == 1


def test_base_frame_and_prev_frame_references():
    use_case, image, _, _ = _build()
    use_case.execute(
        _request(
            character_ids=("char_luna",),
            characters=(LUNA,),
            use_current_frame_as_base=True,
            draft_frame_url="https://store/current.png",
            prev_final_frame_url="https://store/prev.png",
            prev_scene_title="Scene 0",
        ),
        USER,
    )
    assert image.last_request is not None
    # base + 1 character + previous = 3 reference images
    assert len(image.last_request.reference_images) == 3


def test_reprompt_labels_the_ledger_action():
    use_case, _, _, ledger = _build()
    use_case.execute(
        _request(tier="draft", reprompt_instruction="make it sunnier"), USER
    )
    assert "(Reprompt)" in ledger.entries[0].action


def test_provider_failure_not_billed():
    use_case, _, storage, ledger = _build(image=FakeImageGenerator(fail=True))
    result = use_case.execute(_request(), USER)
    assert isinstance(result, Err)
    assert isinstance(result.failure, ProviderFailure)
    assert storage.saved == []
    assert ledger.entries == []


def test_prompt_includes_singer_and_reprompt():
    req = _request(
        singing_character_id="char_luna",
        characters=(LUNA,),
        character_ids=("char_luna",),
        reprompt_instruction="add balloons",
        world_bible="A felt world.",
    )
    prompt = build_frame_prompt(req, ["Reference 1 is character Luna"], "Luna")
    assert "Luna is framed clearly as the on-screen singer." in prompt
    assert "add balloons" in prompt
    assert "A felt world." in prompt


def test_prompt_offscreen_singer_line_when_no_singer():
    prompt = build_frame_prompt(_request(), [], None)
    assert "Off-screen singer" in prompt


def test_all_character_views_are_attached_round_robin_and_prompt_locks_identity():
    luna = FrameCharacter(
        id="char_luna",
        name="Luna",
        role="Lead Character",
        style_dna="owl",
        reference_image_urls=("https://store/l_main.png", "https://store/l_back.png"),
    )
    milo = FrameCharacter(
        id="char_milo",
        name="Milo",
        role="Co-Star",
        style_dna="fox",
        reference_image_urls=("https://store/m_main.png",),
    )
    use_case, image, _, media = _build()
    use_case.execute(
        _request(
            character_ids=("char_luna", "char_milo"),
            characters=(luna, milo),
            prev_final_frame_url="https://store/prev.png",
            prev_scene_title="Scene 0",
        ),
        USER,
    )
    req = image.last_request
    assert req is not None
    # luna main, milo main, luna back + previous keyframe
    assert len(req.reference_images) == 4
    assert "CHARACTER CONSISTENCY" in req.prompt
    assert "The only characters in this frame are: Luna, Milo" in req.prompt
    assert "main reference of character Luna" in req.prompt
    assert "alternate view #1 of character Luna" in req.prompt
    assert "ONLY for world palette" in req.prompt


class _ScriptedImage(FakeImageGenerator):
    """Raises the scripted errors in order, then succeeds."""

    def __init__(self, errors):
        super().__init__()
        self._errors = list(errors)
        self.calls = 0

    def generate(self, request):
        self.calls += 1
        if self._errors:
            raise self._errors.pop(0)
        return super().generate(request)


def test_empty_model_reply_is_retried_once_then_succeeds():
    from tonecraft.domain.ports import ImageGenerationError

    image = _ScriptedImage([ImageGenerationError("The image model did not return an image.")])
    use_case, _, storage, ledger = _build(image=image)
    result = use_case.execute(_request(), USER)
    assert isinstance(result, Ok)
    assert image.calls == 2
    assert len(ledger.entries) == 1  # billed once, for the frame that was kept


def test_model_reason_is_surfaced_and_safety_refusal_is_not_retried():
    from tonecraft.domain.ports import ImageGenerationError

    reason = "The image model declined this request (safety filter). Try rewording it."
    image = _ScriptedImage([ImageGenerationError(reason)])
    use_case, _, storage, ledger = _build(image=image)
    result = use_case.execute(_request(), USER)
    assert isinstance(result, Err)
    assert isinstance(result.failure, ProviderFailure)
    assert result.failure.message == reason
    assert image.calls == 1
    assert ledger.entries == [] and storage.saved == []


def test_every_tagged_location_image_is_sent_not_just_one():
    from tonecraft.domain.locations import LocationRef

    rooms = (
        LocationRef(name="LivingRoom", tag="@LivingRoom", reference_image_urls=("https://store/lr.png",)),
        LocationRef(name="Garden", tag="@Garden", reference_image_urls=("https://store/g.png",)),
    )
    use_case, image, _, _ = _build()
    result = use_case.execute(
        _request(
            visual_prompt="From @LivingRoom we see out to @Garden.",
            locations=rooms,
            location_tag="@LivingRoom",
        ),
        USER,
    )
    assert isinstance(result, Ok)
    assert image.last_request is not None
    # No characters here, so the two places are the only references.
    assert len(image.last_request.reference_images) == 2


def test_sdk_rate_limit_error_is_reported_plainly_and_not_retried():
    from tonecraft.infrastructure.ai.gemini.image_adapter import _api_error_reason

    class _Quota(Exception):
        code = 429

    assert "rate-limited" in _api_error_reason(_Quota("RESOURCE_EXHAUSTED"))
    assert "busy" in _api_error_reason(type("E", (Exception,), {"code": 503})("x"))
    assert "ValueError" in _api_error_reason(ValueError("boom"))


def test_prompts_ask_for_large_prominent_characters():
    from tonecraft.domain.prominence import FRAME_PROMINENCE, VIDEO_PROMINENCE

    assert "LARGE" in FRAME_PROMINENCE and "eyes at or near the lens" in FRAME_PROMINENCE
    assert "close" in VIDEO_PROMINENCE and "never pull away" in VIDEO_PROMINENCE
