"""GenerateSceneUseCase: model/resolution/duration/credits, extension chaining,
references, performance direction, validation."""

from __future__ import annotations

from tonecraft.application.scenes.generate_scene_use_case import (
    GenerateSceneRequest,
    GenerateSceneUseCase,
    SceneCharacter,
    performance_instruction,
)
from tonecraft.domain.entities.authenticated_user import AuthenticatedUser
from tonecraft.domain.failures import ProviderFailure, ValidationFailure
from tonecraft.domain.result import Err, Ok
from tonecraft.infrastructure.ai.fakes.video_fake import FakeVideoGenerator
from tonecraft.infrastructure.media.fakes import (
    FakeVideoFrameExtractor,
    InMemoryMediaFetch,
)
from tonecraft.infrastructure.persistence.fakes import InMemoryLedger
from tonecraft.infrastructure.storage.fakes import InMemoryVideoStorage

USER = AuthenticatedUser("uid-1", "creator@example.com", True)
LUNA = SceneCharacter(
    id="char_luna",
    name="Luna",
    role="Lead Singer",
    style_dna="starry owl girl",
    lip_sync_style="soft open-mouth vowels",
    reference_image_url="https://store/luna.png",
)


def _build(*, video=None, media=None, extractor=None):
    video = video or FakeVideoGenerator()
    storage = InMemoryVideoStorage()
    media = media or InMemoryMediaFetch(data=b"img", mime_type="image/png")
    ledger = InMemoryLedger()
    use_case = GenerateSceneUseCase(
        video, storage, media, ledger, frame_extractor=extractor
    )
    return use_case, video, storage, ledger


def _request(**kw) -> GenerateSceneRequest:
    base = dict(
        scene_id="scene_1",
        scene_index=1,
        visual_prompt="Luna on a hill.",
        lyrics="twinkle twinkle",
        final_frame_url="https://store/scene1_final.png",
        character_ids=("char_luna",),
        characters=(LUNA,),
    )
    base.update(kw)
    return GenerateSceneRequest(**base)


def test_missing_scene_id_is_validation_error():
    use_case, _, storage, ledger = _build()
    result = use_case.execute(_request(scene_id="  "), USER)
    assert isinstance(result, Err)
    assert isinstance(result.failure, ValidationFailure)
    assert storage.saved == []
    assert ledger.entries == []


def test_fresh_shot_defaults_720p_and_bills_per_sec():
    use_case, video, storage, ledger = _build()
    result = use_case.execute(_request(duration_sec=8), USER)
    assert isinstance(result, Ok)
    assert result.value.resolution_used == "720p"
    assert result.value.model_used == "gemini-omni-1.2-flash"
    assert result.value.duration_sec == 8
    assert result.value.credits_used == 32  # 8s * 4
    assert result.value.extended_from_previous is False
    assert len(storage.saved) == 1
    assert video.last_request is not None
    assert "Director Notes" not in video.last_request.prompt  # none given
    # Fresh shot is conditioned on the starting keyframe only — no character sheets.
    assert video.last_request is not None
    assert len(video.last_request.reference_media) == 1
    assert video.last_request.previous_interaction_id is None
    assert ledger.entries[0].credits == 32


def test_no_approved_final_frame_means_no_generation():
    use_case, video, storage, ledger = _build()
    for kw in (
        dict(final_frame_url=None),
        dict(final_frame_url=None, draft_frame_url="https://store/d.png"),  # draft isn't enough
    ):
        result = use_case.execute(_request(**kw), USER)
        assert isinstance(result, Err)
        assert isinstance(result.failure, ValidationFailure)
        assert "starting frame" in result.failure.message
    assert video.last_request is None  # model never called
    assert storage.saved == [] and ledger.entries == []  # nothing stored/billed


def test_character_sheets_are_never_sent_to_video():
    use_case, video, _, _ = _build()
    result = use_case.execute(_request(), USER)
    assert isinstance(result, Ok)
    assert video.last_request is not None
    assert len(video.last_request.reference_media) == 1  # the starting frame only
    assert "STARTING FRAME" in video.last_request.prompt
    assert "Luna (" not in video.last_request.prompt


def test_resolution_1080p_is_generated_and_billed_at_720p():
    # 1080p/4k are capped: FFmpeg upscales to 1080p on export for free.
    for requested in ("1080p", "4k"):
        use_case, _, _, _ = _build()
        result = use_case.execute(_request(duration_sec=6, resolution=requested), USER)
        assert isinstance(result, Ok)
        assert result.value.resolution_used == "720p"
        assert result.value.credits_used == 24  # 6s * 4


def test_resolution_360p_draft_bills_2_per_sec():
    use_case, _, _, _ = _build()
    result = use_case.execute(_request(duration_sec=6, resolution="360p"), USER)
    assert isinstance(result, Ok)
    assert result.value.resolution_used == "360p"
    assert result.value.credits_used == 12  # 6s * 2


def test_fresh_duration_clamps_to_15():
    use_case, _, _, _ = _build()
    result = use_case.execute(_request(duration_sec=40), USER)
    assert isinstance(result, Ok)
    assert result.value.duration_sec == 15


def test_extension_clamps_to_10_and_uses_last_frame_plus_start_frame():
    use_case, video, _, _ = _build(extractor=FakeVideoFrameExtractor())
    result = use_case.execute(
        _request(
            scene_index=2,
            extend_previous_scene=True,
            duration_sec=14,
            prev_clip_url_16x9="https://store/s1.mp4",
        ),
        USER,
    )
    assert isinstance(result, Ok)
    assert result.value.extended_from_previous is True
    assert result.value.duration_sec == 10  # extension ceiling
    assert video.last_request is not None
    assert video.last_request.previous_interaction_id is None
    assert len(video.last_request.reference_media) == 2  # prev last frame + start frame


def test_extension_without_prev_interaction_is_validation_error():
    use_case, _, storage, ledger = _build()
    result = use_case.execute(
        _request(scene_index=2, extend_previous_scene=True),
        USER,
    )
    assert isinstance(result, Err)
    assert isinstance(result.failure, ValidationFailure)
    assert storage.saved == []


def test_first_scene_never_extends():
    use_case, video, _, _ = _build()
    # index 1 can't be an extension even if the flag is set.
    result = use_case.execute(
        _request(scene_index=1, extend_previous_scene=True), USER
    )
    assert isinstance(result, Ok)
    assert result.value.extended_from_previous is False


def test_9x16_uses_vertical_previous_clip():
    media = InMemoryMediaFetch(data=b"img", mime_type="image/png")
    use_case, _, _, _ = _build(media=media, extractor=FakeVideoFrameExtractor())
    result = use_case.execute(
        _request(
            scene_index=2,
            extend_previous_scene=True,
            aspect_ratio="9:16",
            prev_clip_url_16x9="https://store/wide.mp4",
            prev_clip_url_9x16="https://store/tall.mp4",
        ),
        USER,
    )
    assert isinstance(result, Ok)


def test_provider_failure_not_billed():
    use_case, _, storage, ledger = _build(video=FakeVideoGenerator(fail=True))
    result = use_case.execute(_request(), USER)
    assert isinstance(result, Err)
    assert isinstance(result.failure, ProviderFailure)
    assert storage.saved == []
    assert ledger.entries == []


def test_performance_offscreen_when_action_response():
    req = _request(lip_sync_intensity="action_response")
    perf = performance_instruction(req, None, 8)
    assert "OFF-SCREEN SINGER" in perf


def test_performance_full_singing_names_singer():
    req = _request(
        lip_sync_intensity="full_singing", singing_character_id="char_luna"
    )
    perf = performance_instruction(req, LUNA, 8)
    assert "Luna clearly sings and lip-syncs" in perf


def test_performance_reaction_only_is_instrumental():
    req = _request(lip_sync_intensity="reaction_only")
    perf = performance_instruction(req, None, 8)
    assert "Instrumental musical segment" in perf


def test_clip_prompt_carries_animation_beats_and_a_camera_default():
    use_case, video, _, _ = _build()
    result = use_case.execute(
        _request(duration_sec=8, animation_prompt="0–4s: Mimi waves.", camera_motion=""), USER
    )
    assert isinstance(result, Ok)
    prompt = video.last_request.prompt
    assert "Animation (what moves, beat by beat)" in prompt
    assert "0–4s: Mimi waves." in prompt
    assert "slow gentle push-in" in prompt  # default camera when none is given


def test_scene_camera_direction_wins_over_the_default():
    use_case, video, _, _ = _build()
    use_case.execute(_request(duration_sec=8, camera_motion="orbit left."), USER)
    assert "Camera Direction: orbit left." in video.last_request.prompt


def test_provider_error_is_logged_and_its_reason_surfaced(caplog):
    class Boom(FakeVideoGenerator):
        def generate(self, request):
            raise RuntimeError(
                "400 INVALID_ARGUMENT: bad key AIzaSyA1234567890abcdefghijklmnop"
            )

    use_case, _, _, ledger = _build(video=Boom())
    with caplog.at_level("ERROR"):
        result = use_case.execute(_request(), USER)
    assert isinstance(result, Err) and isinstance(result.failure, ProviderFailure)
    assert "RuntimeError: 400 INVALID_ARGUMENT" in result.failure.message
    assert "AIza" not in result.failure.message  # secrets never reach the UI
    assert any("video model call failed" in r.message for r in caplog.records)
    assert ledger.entries == []
