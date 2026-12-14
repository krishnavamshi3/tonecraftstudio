"""Shot-to-shot transitions and loudness planning (pure; no ffmpeg needed)."""

from __future__ import annotations

import dataclasses

from tonecraft.application.assembly.assemble_video_use_case import (
    AssembleRequest,
    AssembleVideoUseCase,
    AssemblyScene,
    crossfade_before,
    scene_starts,
)
from tonecraft.domain.entities.authenticated_user import AuthenticatedUser
from tonecraft.domain.entities.media import FetchedMedia
from tonecraft.domain.ports import AssemblySegment, AssemblySpec
from tonecraft.domain.result import Ok
from tonecraft.domain.transitions import CROSSFADE_SEC
from tonecraft.infrastructure.media.assembly_wire import payload_to_spec, spec_to_payload
from tonecraft.infrastructure.media.audio_mix import (
    apply_loudness_filter,
    measure_loudness_filter,
    parse_loudnorm_json,
)
from tonecraft.infrastructure.media.fakes import (
    FakeMediaAssembler,
    FakeMediaProbe,
    InMemoryMediaFetch,
)
from tonecraft.infrastructure.media.video_join import build_join_graph, has_crossfade
from tonecraft.infrastructure.storage.fakes import InMemoryVideoStorage

USER = AuthenticatedUser("uid-1", "creator@example.com", True)


def _scene(i: int, *, start: int, end: int, extend: bool = False) -> AssemblyScene:
    return AssemblyScene(
        id=f"scene_{i}", index=i, start_sec=start, end_sec=end,
        clip_16x9_url=f"s{i}.mp4", extend_previous_scene=extend,
    )


def test_every_shot_change_dissolves_except_the_first_and_continuations():
    s1 = _scene(1, start=0, end=8)
    s2 = _scene(2, start=8, end=16, extend=True)
    s3 = _scene(3, start=16, end=24)
    assert crossfade_before(None, s1) == 0.0
    assert crossfade_before(s1, s2) == 0.0  # continues scene 1's clip: no seam
    assert crossfade_before(s2, s3) == CROSSFADE_SEC


def test_extend_only_counts_when_the_previous_scene_is_the_one_before():
    # A Shorts cut that skips scene 2: scene 3 "extends scene 2", which isn't playing.
    s1, s3 = _scene(1, start=0, end=8), _scene(3, start=16, end=24, extend=True)
    assert crossfade_before(s1, s3) == CROSSFADE_SEC


def test_dissolve_never_exceeds_half_the_incoming_scene():
    one_second = _scene(2, start=8, end=9)  # the shortest a scene can be
    assert crossfade_before(_scene(1, start=0, end=8), one_second) <= 0.5


def test_the_use_case_sets_the_dissolve_on_each_segment_and_keeps_scene_starts():
    assembler = FakeMediaAssembler()
    uc = AssembleVideoUseCase(
        FakeMediaProbe(available=True),
        InMemoryMediaFetch(data=b"x", mime_type="video/mp4"),
        assembler,
        InMemoryVideoStorage(),
    )
    scenes = (
        _scene(1, start=0, end=8),
        _scene(2, start=8, end=16, extend=True),
        _scene(3, start=16, end=24),
    )
    req = AssembleRequest(
        project_id="p", audio_url="", aspect_ratio="16:9", scenes=scenes, use_clip_audio=True
    )
    assert isinstance(uc.execute(req, USER), Ok)
    spec = assembler.last_spec
    assert spec is not None
    assert [s.crossfade_in_sec for s in spec.segments] == [0.0, 0.0, CROSSFADE_SEC]
    # The dissolve does not move anything: scenes still start where they always did.
    assert scene_starts(list(scenes)) == {"scene_1": 0.0, "scene_2": 8.0, "scene_3": 16.0}


def test_join_graph_holds_then_dissolves_at_the_scene_start():
    g = build_join_graph([8, 8, 8], [0, 0.4, 0], with_audio=True, fps=24)
    # Scene 1 -> 2 is a dissolve: scene 1 holds its last frame 0.4 s, and the blend
    # begins exactly when scene 2 starts (offset 8).
    assert "[s0]tpad=stop_mode=clone:stop_duration=0.400[p1]" in g
    assert "xfade=transition=fade:duration=0.400:offset=8.000[j1]" in g
    # Scene 2 -> 3 is a hard join.
    assert "[j1][s2]concat=n=2:v=1:a=0[j2]" in g
    assert g.endswith("[0:a][1:a][2:a]concat=n=3:v=0:a=1[aout]")
    assert "fps=24" in g and "[j2]format=yuv420p[vout]" in g


def test_join_graph_offsets_accumulate_over_the_real_timeline():
    g = build_join_graph([6, 4, 5], [0, 0.4, 0.4], with_audio=False)
    assert "offset=6.000[j1]" in g and "offset=10.000[j2]" in g
    assert "[aout]" not in g


def test_has_crossfade_ignores_the_first_segment():
    assert not has_crossfade([0.4, 0, 0])
    assert has_crossfade([0, 0, 0.4])


def test_crossfade_survives_the_wire_and_is_omitted_when_zero():
    def seg(i: int, f: float) -> AssemblySegment:
        return AssemblySegment(i, FetchedMedia(b"x", "video/mp4"), False, 4, 0, f)

    spec = AssemblySpec(segments=(seg(1, 0.0), seg(2, 0.4)), audio=None,
                        target_width=160, target_height=120)
    payload = spec_to_payload(spec)
    segs = payload["segments"]
    assert "crossfadeInSec" not in segs[0] and segs[1]["crossfadeInSec"] == 0.4  # type: ignore[index]
    back = payload_to_spec(payload)
    assert [s.crossfade_in_sec for s in back.segments] == [0.0, 0.4]
    assert dataclasses.replace(back.segments[0], crossfade_in_sec=0.0) == back.segments[0]


def test_an_old_payload_without_the_field_means_a_hard_join():
    seg = AssemblySegment(1, FetchedMedia(b"x", "video/mp4"), False, 4, 0)
    spec = AssemblySpec(segments=(seg,), audio=None, target_width=1, target_height=1)
    payload = spec_to_payload(spec)
    assert payload_to_spec(payload).segments[0].crossfade_in_sec == 0.0


LOUDNORM_OUT = """
[Parsed_loudnorm_0 @ 0x1] 
{
\t"input_i" : "-23.41",
\t"input_tp" : "-9.80",
\t"input_lra" : "1.20",
\t"input_thresh" : "-33.60",
\t"output_i" : "-14.10",
\t"target_offset" : "0.05"
}
"""


def test_loudnorm_stats_parse_and_feed_the_second_pass():
    m = parse_loudnorm_json(LOUDNORM_OUT)
    assert m == {"input_i": -23.41, "input_tp": -9.8, "input_lra": 1.2,
                 "input_thresh": -33.6, "target_offset": 0.05}
    g = apply_loudness_filter("[0:a]anull[aout]", m)
    assert "I=-14.0:TP=-1.5" in g and "measured_I=-23.41" in g and "linear=true[anorm]" in g
    assert "print_format=json[am]" in measure_loudness_filter("[0:a]anull[aout]")


def test_silent_or_unparseable_loudness_is_skipped_not_applied():
    silent = LOUDNORM_OUT.replace('"-23.41"', '"-inf"')
    assert parse_loudnorm_json(silent) is None
    assert parse_loudnorm_json("no json here") is None
    assert parse_loudnorm_json('{"input_i": "-20"}') is None
