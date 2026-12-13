"""AssembleVideoUseCase: laying voice-overs on the timeline and attaching music."""

from __future__ import annotations

from tonecraft.application.assembly.assemble_video_use_case import (
    AssembleRequest,
    AssembleVideoUseCase,
    AssemblyScene,
    AssemblyVoiceoverInput,
    scene_starts,
)
from tonecraft.domain.entities.authenticated_user import AuthenticatedUser
from tonecraft.domain.entities.media import FetchedMedia
from tonecraft.domain.failures import ProviderFailure
from tonecraft.domain.ports import MediaFetchPort
from tonecraft.domain.result import Err, Ok
from tonecraft.infrastructure.media.fakes import FakeMediaAssembler, FakeMediaProbe
from tonecraft.infrastructure.storage.fakes import InMemoryVideoStorage

USER = AuthenticatedUser("uid-1", "creator@example.com", True)


class _Fetch(MediaFetchPort):
    """url -> bytes; a url listed in `missing` can't be read."""

    def __init__(self, missing: set[str] | None = None) -> None:
        self.missing = missing or set()
        self.fetched: list[str] = []

    def fetch(self, url: str) -> FetchedMedia:
        self.fetched.append(url)
        if url in self.missing:
            raise FileNotFoundError(url)
        return FetchedMedia(url.encode(), "video/mp4" if url.endswith(".mp4") else "audio/mpeg")


def _scene(idx: int, start: int, end: int, *, short: bool = True) -> AssemblyScene:
    return AssemblyScene(
        id=f"scene_{idx}", index=idx, start_sec=start, end_sec=end,
        include_in_short=short, clip_9x16_url=f"clip{idx}.mp4",
    )


def _run(request: AssembleRequest, fetch: _Fetch | None = None):
    fetch = fetch or _Fetch()
    assembler = FakeMediaAssembler()
    use_case = AssembleVideoUseCase(
        FakeMediaProbe(available=True), fetch, assembler, InMemoryVideoStorage()
    )
    return use_case.execute(request, USER), assembler


def _req(scenes, **kw) -> AssembleRequest:
    base = dict(
        project_id="p1", audio_url="", aspect_ratio="9:16", scenes=tuple(scenes),
        use_clip_audio=True,
    )
    base.update(kw)
    return AssembleRequest(**base)  # type: ignore[arg-type]


def test_scene_starts_are_cumulative_segment_lengths():
    assert scene_starts([_scene(1, 0, 8), _scene(2, 8, 18), _scene(3, 18, 24)]) == {
        "scene_1": 0.0, "scene_2": 8.0, "scene_3": 18.0,
    }


def test_voiceovers_are_placed_at_their_scene_and_fitted_to_its_length():
    scenes = [_scene(1, 0, 8), _scene(2, 8, 18)]
    result, assembler = _run(
        _req(
            scenes,
            voiceovers=(
                AssemblyVoiceoverInput("scene_1", "vo1.mp3", 6.5),
                AssemblyVoiceoverInput("scene_2", "vo2.mp3", 12.0),
            ),
        )
    )
    assert isinstance(result, Ok)
    spec = assembler.last_spec
    assert spec is not None and spec.music is None
    first, second = spec.voiceovers
    assert (first.start_sec, first.slot_sec, first.duration_sec) == (0.0, 8.0, 6.5)
    assert (second.start_sec, second.slot_sec, second.duration_sec) == (8.0, 10.0, 12.0)
    assert first.media.data == b"vo1.mp3"


def test_an_unknown_duration_means_no_speed_up():
    result, assembler = _run(
        _req([_scene(1, 0, 8)], voiceovers=(AssemblyVoiceoverInput("scene_1", "vo.mp3", 0.0),))
    )
    assert isinstance(result, Ok)
    assert assembler.last_spec is not None
    vo = assembler.last_spec.voiceovers[0]
    assert vo.duration_sec == vo.slot_sec == 8.0


def test_a_voiceover_for_a_scene_outside_the_cut_is_left_out():
    # 9:16 highlights only: scene_2 isn't selected, so its voice-over isn't mixed.
    scenes = [_scene(1, 0, 8), _scene(2, 8, 16, short=False)]
    result, assembler = _run(
        _req(
            scenes,
            voiceovers=(
                AssemblyVoiceoverInput("scene_1", "vo1.mp3", 5),
                AssemblyVoiceoverInput("scene_2", "vo2.mp3", 5),
            ),
        ),
    )
    assert isinstance(result, Ok)
    assert assembler.last_spec is not None
    assert [v.media.data for v in assembler.last_spec.voiceovers] == [b"vo1.mp3"]


def test_a_skipped_scene_shifts_later_voiceovers_to_the_cut_timeline():
    scenes = [_scene(1, 0, 8), _scene(2, 8, 16, short=False), _scene(3, 16, 24)]
    result, assembler = _run(
        _req(scenes, voiceovers=(AssemblyVoiceoverInput("scene_3", "vo3.mp3", 5),))
    )
    assert isinstance(result, Ok)
    assert assembler.last_spec is not None
    # scene_3 plays right after scene_1 in the cut (at 8 s), not at 16 s.
    assert assembler.last_spec.voiceovers[0].start_sec == 8.0


def test_music_is_fetched_and_attached():
    result, assembler = _run(_req([_scene(1, 0, 8)], music_url="bed.mp3"))
    assert isinstance(result, Ok)
    assert assembler.last_spec is not None
    assert assembler.last_spec.music == FetchedMedia(b"bed.mp3", "audio/mpeg")


def test_an_unreadable_voiceover_fails_naming_the_scene_before_rendering():
    result, assembler = _run(
        _req([_scene(1, 0, 8)], voiceovers=(AssemblyVoiceoverInput("scene_1", "gone.mp3", 5),)),
        _Fetch(missing={"gone.mp3"}),
    )
    assert isinstance(result, Err) and isinstance(result.failure, ProviderFailure)
    assert "Scene 1's voice-over could not be read" in result.failure.message
    assert assembler.last_spec is None


def test_unreadable_music_fails_before_rendering():
    result, assembler = _run(
        _req([_scene(1, 0, 8)], music_url="gone.mp3"), _Fetch(missing={"gone.mp3"})
    )
    assert isinstance(result, Err) and "background music" in result.failure.message
    assert assembler.last_spec is None


def test_no_extras_leaves_the_spec_unchanged():
    result, assembler = _run(_req([_scene(1, 0, 8)]))
    assert isinstance(result, Ok)
    assert assembler.last_spec is not None
    assert assembler.last_spec.voiceovers == () and assembler.last_spec.music is None
