"""GenerateSceneUseCase last-frame extension fallback (Phase G).

When a scene extends the previous one but no native ``previous_interaction_id``
is available, the use case extracts the previous clip's final frame (via a
``VideoFrameExtractorPort``) and seeds a fresh image-conditioned shot from it,
instead of refusing. Native chaining stays preferred; with neither continuity
source the legacy "render the previous scene first" guard still fires.
"""

from __future__ import annotations

from tonecraft.application.scenes.generate_scene_use_case import (
    GenerateSceneRequest,
    GenerateSceneUseCase,
    SceneCharacter,
)
from tonecraft.domain.entities.authenticated_user import AuthenticatedUser
from tonecraft.domain.entities.media import FetchedMedia
from tonecraft.domain.failures import ValidationFailure
from tonecraft.domain.ports import MediaFetchPort
from tonecraft.domain.result import Err, Ok
from tonecraft.infrastructure.ai.fakes.video_fake import FakeVideoGenerator
from tonecraft.infrastructure.media.fakes import (
    FakeVideoFrameExtractor,
    InMemoryMediaFetch,
)
from tonecraft.infrastructure.persistence.fakes import InMemoryLedger
from tonecraft.infrastructure.storage.fakes import InMemoryVideoStorage


class _RecordingMediaFetch(MediaFetchPort):
    """Captures every fetched URL (InMemoryMediaFetch keeps only the last)."""

    def __init__(self, *, data: bytes = b"clip-bytes", mime_type: str = "video/mp4") -> None:
        self._data = data
        self._mime_type = mime_type
        self.urls: list[str] = []

    def fetch(self, url: str) -> FetchedMedia:
        self.urls.append(url)
        return FetchedMedia(data=self._data, mime_type=self._mime_type)

USER = AuthenticatedUser("uid-1", "creator@example.com", True)
LUNA = SceneCharacter(
    id="char_luna",
    name="Luna",
    role="Lead Singer",
    style_dna="starry owl girl",
    lip_sync_style="soft open-mouth vowels",
    reference_image_url="https://store/luna.png",
)


def _build(*, extractor=None, media=None, video=None):
    video = video or FakeVideoGenerator()
    storage = InMemoryVideoStorage()
    media = media or InMemoryMediaFetch(data=b"clip-bytes", mime_type="video/mp4")
    ledger = InMemoryLedger()
    use_case = GenerateSceneUseCase(
        video, storage, media, ledger, frame_extractor=extractor
    )
    return use_case, video, storage, ledger


def _ext_request(**kw) -> GenerateSceneRequest:
    base = dict(
        scene_id="scene_2",
        scene_index=2,
        visual_prompt="Luna floats onward.",
        lyrics="twinkle twinkle",
        final_frame_url="https://store/scene2_final.png",
        character_ids=("char_luna",),
        characters=(LUNA,),
        extend_previous_scene=True,
    )
    base.update(kw)
    return GenerateSceneRequest(**base)


def test_extension_extracts_last_frame_of_previous_clip():
    extractor = FakeVideoFrameExtractor()
    use_case, video, storage, ledger = _build(extractor=extractor)

    result = use_case.execute(
        _ext_request(prev_clip_url_16x9="https://store/scene1_16x9.mp4"), USER
    )

    assert isinstance(result, Ok)
    assert result.value.extended_from_previous is True
    # The previous clip was fetched and handed to the extractor.
    assert extractor.last_video is not None
    assert extractor.last_video.data == b"clip-bytes"
    # The extracted still leads the reference list; no native chaining id is sent.
    assert video.last_request is not None
    assert video.last_request.reference_media[0].data == b"\x89PNG\r\n\x1a\n-fake-last-frame"
    assert video.last_request.previous_interaction_id is None
    # Previous last frame + this scene's starting keyframe, no character sheets.
    assert len(video.last_request.reference_media) == 2
    assert "STARTING FRAME" in video.last_request.prompt
    assert len(storage.saved) == 1
    assert ledger.entries[0].credits == result.value.credits_used


def test_fallback_uses_aspect_specific_clip_url():
    extractor = FakeVideoFrameExtractor()
    media = _RecordingMediaFetch()
    use_case, _, _, _ = _build(extractor=extractor, media=media)

    result = use_case.execute(
        _ext_request(
            aspect_ratio="9:16",
            prev_clip_url_16x9="https://store/scene1_16x9.mp4",
            prev_clip_url_9x16="https://store/scene1_9x16.mp4",
        ),
        USER,
    )

    assert isinstance(result, Ok)
    # The vertical clip (not the wide one) is fetched for extraction.
    assert "https://store/scene1_9x16.mp4" in media.urls
    assert "https://store/scene1_16x9.mp4" not in media.urls


def test_native_chaining_and_last_frame_are_both_sent():
    extractor = FakeVideoFrameExtractor()
    use_case, video, _, _ = _build(extractor=extractor)

    result = use_case.execute(
        _ext_request(
            prev_interaction_id_16x9="int_prev",
            prev_clip_url_16x9="https://store/scene1_16x9.mp4",
        ),
        USER,
    )

    assert isinstance(result, Ok)
    assert video.last_request is not None
    assert video.last_request.previous_interaction_id == "int_prev"
    assert len(video.last_request.reference_media) == 2  # last frame + start frame


def test_native_chaining_alone_is_enough_without_an_extractor():
    use_case, video, _, _ = _build(extractor=None)
    result = use_case.execute(_ext_request(prev_interaction_id_16x9="int_prev"), USER)
    assert isinstance(result, Ok)
    assert video.last_request is not None
    assert video.last_request.previous_interaction_id == "int_prev"
    assert len(video.last_request.reference_media) == 1  # start frame only


def test_prompt_uses_animation_prompt_and_director_notes():
    use_case, video, _, _ = _build()
    from tonecraft.application.scenes.generate_scene_use_case import GenerateSceneRequest
    result = use_case.execute(
        GenerateSceneRequest(
            scene_id="s", scene_index=1, visual_prompt="VISUAL-ONLY",
            animation_prompt="Luna hops twice", ideation_notes="keep it gentle",
            final_frame_url="https://store/f.png",
        ),
        USER,
    )
    assert isinstance(result, Ok)
    assert video.last_request is not None
    p = video.last_request.prompt
    assert "Luna hops twice" in p and "Director Notes: keep it gentle" in p
    assert "VISUAL-ONLY" not in p  # animation prompt wins over the scene action


def test_no_extractor_configured_keeps_the_guard():
    # Default wiring (no extractor) still refuses when no interaction id exists.
    use_case, _, storage, ledger = _build(extractor=None)
    result = use_case.execute(
        _ext_request(prev_clip_url_16x9="https://store/scene1_16x9.mp4"), USER
    )
    assert isinstance(result, Err)
    assert isinstance(result.failure, ValidationFailure)
    assert storage.saved == []
    assert ledger.entries == []


def test_no_previous_clip_url_keeps_the_guard():
    extractor = FakeVideoFrameExtractor()
    use_case, _, storage, _ = _build(extractor=extractor)
    result = use_case.execute(_ext_request(), USER)  # no prev clip url
    assert isinstance(result, Err)
    assert isinstance(result.failure, ValidationFailure)
    assert extractor.last_video is None
    assert storage.saved == []


def test_extractor_failure_degrades_to_the_guard():
    extractor = FakeVideoFrameExtractor(fail=True)
    use_case, _, storage, ledger = _build(extractor=extractor)
    result = use_case.execute(
        _ext_request(prev_clip_url_16x9="https://store/scene1_16x9.mp4"), USER
    )
    assert isinstance(result, Err)
    assert isinstance(result.failure, ValidationFailure)
    assert storage.saved == []
    assert ledger.entries == []
