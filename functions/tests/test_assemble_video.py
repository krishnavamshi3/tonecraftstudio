"""AssembleVideoUseCase: Shorts scene selection, chorus-reuse mapping, segment
durations + audio windows, clip-vs-animatic sourcing, subtitles, target dims,
output naming/mode, and validation."""

from __future__ import annotations

from tonecraft.application.assembly.assemble_video_use_case import (
    AssembleRequest,
    AssembleVideoUseCase,
    AssemblyCharacter,
    AssemblyScene,
    build_srt,
    format_srt_time,
)
from tonecraft.domain.entities.authenticated_user import AuthenticatedUser
from tonecraft.domain.failures import ValidationFailure
from tonecraft.domain.result import Err, Ok
from tonecraft.infrastructure.media.fakes import (
    FakeMediaAssembler,
    FakeMediaProbe,
    InMemoryMediaFetch,
)
from tonecraft.infrastructure.storage.fakes import InMemoryVideoStorage

USER = AuthenticatedUser("uid-1", "creator@example.com", True)


def _build(*, ffmpeg=True, assembler=None, media=None):
    probe = FakeMediaProbe(available=ffmpeg)
    media = media or InMemoryMediaFetch(data=b"clip-bytes", mime_type="video/mp4")
    assembler = assembler or FakeMediaAssembler()
    storage = InMemoryVideoStorage()
    use_case = AssembleVideoUseCase(probe, media, assembler, storage)
    return use_case, assembler, storage


def _scene(
    idx: int,
    *,
    start: int,
    end: int,
    include_in_short: bool = False,
    clip_16x9: str | None = None,
    clip_9x16: str | None = None,
    final_frame: str | None = None,
    reuse: str | None = None,
    lyrics: str = "twinkle twinkle",
) -> AssemblyScene:
    return AssemblyScene(
        id=f"scene_{idx}",
        index=idx,
        start_sec=start,
        end_sec=end,
        lyrics=lyrics,
        include_in_short=include_in_short,
        reuse_source_scene_id=reuse,
        clip_16x9_url=clip_16x9,
        clip_9x16_url=clip_9x16,
        final_frame_url=final_frame,
    )


def _request(scenes, **kw) -> AssembleRequest:
    base = dict(
        project_id="proj_abc123",
        audio_url="https://store/song.mp3",
        aspect_ratio="16:9",
        scenes=tuple(scenes),
    )
    base.update(kw)
    return AssembleRequest(**base)  # type: ignore[arg-type]


def test_missing_audio_is_validation_error():
    use_case, assembler, storage = _build()
    result = use_case.execute(
        _request([_scene(1, start=0, end=8, clip_16x9="c.mp4")], audio_url="  "),
        USER,
    )
    assert isinstance(result, Err)
    assert isinstance(result.failure, ValidationFailure)
    assert storage.saved == []
    assert assembler.last_spec is None


def test_ffmpeg_unavailable_is_reported():
    use_case, assembler, _ = _build(ffmpeg=False)
    result = use_case.execute(
        _request([_scene(1, start=0, end=8, clip_16x9="c.mp4")]), USER
    )
    assert isinstance(result, Err)
    assert result.failure.code == "ffmpeg_unavailable"
    assert assembler.last_spec is None


def test_16x9_master_builds_one_segment_per_scene():
    use_case, assembler, storage = _build()
    scenes = [
        _scene(1, start=0, end=8, clip_16x9="s1.mp4"),
        _scene(2, start=8, end=18, clip_16x9="s2.mp4"),
    ]
    result = use_case.execute(_request(scenes), USER)
    assert isinstance(result, Ok)
    spec = assembler.last_spec
    assert spec is not None
    assert len(spec.segments) == 2
    assert spec.target_width == 1280 and spec.target_height == 720
    # Durations from end-start; audio windows from startSec.
    assert [s.duration_sec for s in spec.segments] == [8, 10]
    assert [s.audio_start_sec for s in spec.segments] == [0, 8]
    assert all(not s.is_still for s in spec.segments)
    assert result.value.scene_count == 2
    assert result.value.duration_sec == 18
    assert result.value.is_animatic_preview is False
    assert result.value.mode == "16:9 YouTube Long Master"
    assert result.value.filename.startswith("proj_abc123_youtube_long_16x9_master")
    assert storage.saved[0][1] == "video/mp4"


def test_upscale_1080p_uses_full_hd_dims():
    use_case, assembler, _ = _build()
    result = use_case.execute(
        _request([_scene(1, start=0, end=8, clip_16x9="s1.mp4")], upscale_1080p=True),
        USER,
    )
    assert isinstance(result, Ok)
    assert assembler.last_spec.target_width == 1920
    assert assembler.last_spec.target_height == 1080


def test_shorts_takes_only_highlight_scenes_and_prefers_tall_clip():
    use_case, assembler, _ = _build()
    scenes = [
        _scene(1, start=0, end=8, clip_16x9="s1w.mp4", include_in_short=False),
        _scene(
            2,
            start=8,
            end=16,
            clip_16x9="s2w.mp4",
            clip_9x16="s2t.mp4",
            include_in_short=True,
        ),
    ]
    result = use_case.execute(_request(scenes, aspect_ratio="9:16"), USER)
    assert isinstance(result, Ok)
    spec = assembler.last_spec
    assert len(spec.segments) == 1  # only the highlight
    assert spec.target_width == 1080 and spec.target_height == 1920
    assert result.value.mode.startswith("FFmpeg Smart 9:16")


def test_shorts_native_full_renders_every_scene():
    use_case, assembler, _ = _build()
    scenes = [
        _scene(1, start=0, end=8, clip_9x16="s1t.mp4", include_in_short=False),
        _scene(2, start=8, end=16, clip_9x16="s2t.mp4", include_in_short=False),
    ]
    result = use_case.execute(
        _request(scenes, aspect_ratio="9:16", shorts_mode="native_full"), USER
    )
    assert isinstance(result, Ok)
    assert len(assembler.last_spec.segments) == 2
    assert result.value.mode == "Native 9:16 AI Shorts Master"


def test_shorts_with_no_highlights_is_validation_error():
    use_case, assembler, _ = _build()
    scenes = [_scene(1, start=0, end=8, clip_9x16="s1t.mp4", include_in_short=False)]
    result = use_case.execute(_request(scenes, aspect_ratio="9:16"), USER)
    assert isinstance(result, Err)
    assert isinstance(result.failure, ValidationFailure)
    assert assembler.last_spec is None


def test_chorus_reuse_sources_the_clip_from_the_referenced_scene():
    use_case, assembler, _ = _build()
    scenes = [
        _scene(1, start=0, end=8, clip_16x9="chorus.mp4"),
        _scene(2, start=8, end=16, reuse="scene_1"),  # no own clip; reuses scene_1
    ]
    result = use_case.execute(_request(scenes), USER)
    assert isinstance(result, Ok)
    assert len(assembler.last_spec.segments) == 2
    assert result.value.is_animatic_preview is False


def test_missing_clip_without_fallback_is_validation_error():
    use_case, assembler, storage = _build()
    scenes = [_scene(1, start=0, end=8)]  # no clip, no animatic allowed
    result = use_case.execute(_request(scenes), USER)
    assert isinstance(result, Err)
    assert isinstance(result.failure, ValidationFailure)
    assert storage.saved == []


def test_animatic_fallback_uses_starting_frame_and_marks_preview():
    use_case, assembler, _ = _build(
        media=InMemoryMediaFetch(data=b"png", mime_type="image/png")
    )
    scenes = [_scene(1, start=0, end=8, final_frame="s1_final.png")]
    result = use_case.execute(_request(scenes, allow_animatic_fallback=True), USER)
    assert isinstance(result, Ok)
    assert assembler.last_spec.segments[0].is_still is True
    assert result.value.is_animatic_preview is True
    assert result.value.mode == "Synced Storyboard Animatic (0 Credits)"
    assert "animatic" in result.value.filename


def test_animatic_falls_back_to_lead_character_reference():
    use_case, assembler, _ = _build(
        media=InMemoryMediaFetch(data=b"png", mime_type="image/png")
    )
    scene = AssemblyScene(
        id="scene_1",
        index=1,
        start_sec=0,
        end_sec=8,
        character_ids=("char_luna",),
    )
    result = use_case.execute(
        _request(
            [scene],
            allow_animatic_fallback=True,
            characters=(AssemblyCharacter("char_luna", "https://store/luna.png"),),
        ),
        USER,
    )
    assert isinstance(result, Ok)
    assert assembler.last_spec.segments[0].is_still is True


def test_burn_subtitles_passes_an_srt_with_format_margins():
    use_case, assembler, _ = _build()
    scenes = [
        _scene(1, start=0, end=8, clip_9x16="s1t.mp4", include_in_short=True),
    ]
    result = use_case.execute(
        _request(scenes, aspect_ratio="9:16", burn_subtitles=True), USER
    )
    assert isinstance(result, Ok)
    spec = assembler.last_spec
    assert spec.srt is not None
    assert "twinkle twinkle" in spec.srt
    assert spec.subtitle_font_size == 20  # 9:16
    assert spec.subtitle_margin_v == 120


def test_no_subtitles_by_default():
    use_case, assembler, _ = _build()
    result = use_case.execute(
        _request([_scene(1, start=0, end=8, clip_16x9="s1.mp4")]), USER
    )
    assert isinstance(result, Ok)
    assert assembler.last_spec.srt is None


def test_assembler_failure_stores_nothing():
    use_case, assembler, storage = _build(assembler=FakeMediaAssembler(fail=True))
    result = use_case.execute(
        _request([_scene(1, start=0, end=8, clip_16x9="s1.mp4")]), USER
    )
    assert isinstance(result, Err)
    assert result.failure.code == "provider_error"
    assert storage.saved == []


def test_format_srt_time_and_build_srt():
    assert format_srt_time(0) == "00:00:00,000"
    assert format_srt_time(3661.5) == "01:01:01,500"
    srt = build_srt(
        [
            _scene(1, start=0, end=8, lyrics="line one"),
            _scene(2, start=8, end=18, lyrics="line two"),
        ]
    )
    # Cumulative timeline: 0-8, then 8-18.
    assert "00:00:00,000 --> 00:00:08,000" in srt
    assert "00:00:08,000 --> 00:00:18,000" in srt
    assert "line one" in srt and "line two" in srt


def test_clip_audio_mode_needs_no_master_track_and_passes_none():
    use_case, assembler, _ = _build()
    result = use_case.execute(
        _request(
            [_scene(1, start=0, end=8, clip_16x9="c.mp4")],
            audio_url="",
            use_clip_audio=True,
        ),
        USER,
    )
    assert isinstance(result, Ok)
    assert assembler.last_spec is not None
    assert assembler.last_spec.audio is None


def test_clip_audio_mode_rejects_animatic_stills():
    use_case, assembler, _ = _build()
    result = use_case.execute(
        _request(
            [_scene(1, start=0, end=8, final_frame="f.png")],
            audio_url="",
            use_clip_audio=True,
            allow_animatic_fallback=True,
        ),
        USER,
    )
    assert isinstance(result, Err)
    assert assembler.last_spec is None
