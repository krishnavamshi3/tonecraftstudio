"""Real-ffmpeg checks for the final video: crossfades keep the timeline exact,
the audio is normalised to -14 LUFS, and the audio no longer decides the length.

Skipped when ffmpeg isn't installed (e.g. CI)."""

from __future__ import annotations

import json
import shutil
import subprocess
from pathlib import Path

import pytest

from tonecraft.domain.entities.media import FetchedMedia
from tonecraft.domain.ports import AssemblySegment, AssemblySpec
from tonecraft.infrastructure.media.ffmpeg_assembler import FfmpegMediaAssembler

pytestmark = pytest.mark.skipif(
    shutil.which("ffmpeg") is None or shutil.which("ffprobe") is None,
    reason="ffmpeg/ffprobe not installed",
)


def _ff(*args: str) -> bytes:
    return subprocess.run(  # noqa: S603, S607 - fixed test args
        ["ffmpeg", "-y", "-loglevel", "error", *args], capture_output=True, check=True
    ).stdout


def _clip(
    tmp: Path, name: str, color: str, seconds: int = 2, *, audio: bool = True
) -> FetchedMedia:
    out = tmp / name
    args = ["-f", "lavfi", "-i", f"color=c={color}:size=160x120:rate=24"]
    if audio:
        args += ["-f", "lavfi", "-i", "sine=frequency=220:sample_rate=44100"]
    args += ["-t", str(seconds), "-c:v", "libx264", "-pix_fmt", "yuv420p"]
    args += ["-c:a", "aac"] if audio else ["-an"]
    _ff(*args, str(out))
    return FetchedMedia(out.read_bytes(), "video/mp4")


def _probe(path: Path, entries: str, select: str | None = None) -> float:
    cmd = ["ffprobe", "-v", "error"]
    if select:
        cmd += ["-select_streams", select]
    cmd += ["-show_entries", entries, "-of", "csv=p=0", str(path)]
    done = subprocess.run(cmd, capture_output=True, text=True, check=True)  # noqa: S603
    return float(done.stdout.strip())


def _rgb_at(path: Path, t: float) -> tuple[int, int, int]:
    raw = subprocess.run(  # noqa: S603, S607
        [
            "ffmpeg", "-loglevel", "error", "-ss", str(t), "-i", str(path),
            "-frames:v", "1", "-vf", "scale=1:1", "-f", "rawvideo", "-pix_fmt", "rgb24", "-",
        ],
        capture_output=True, check=True,
    ).stdout
    return raw[0], raw[1], raw[2]


def _integrated_lufs(path: Path) -> float:
    done = subprocess.run(  # noqa: S603, S607
        [
            "ffmpeg", "-hide_banner", "-i", str(path), "-af",
            "loudnorm=I=-14:TP=-1.5:LRA=11:print_format=json", "-f", "null", "-",
        ],
        capture_output=True, text=True, check=True,
    )
    blob = done.stderr[done.stderr.rfind("{") : done.stderr.rfind("}") + 1]
    return float(json.loads(blob)["input_i"])


def _two_shots(tmp: Path, *, fade: float, audio: bool = True) -> AssemblySpec:
    return AssemblySpec(
        segments=(
            AssemblySegment(1, _clip(tmp, "a.mp4", "red", audio=audio), False, 2, 0),
            AssemblySegment(2, _clip(tmp, "b.mp4", "blue", audio=audio), False, 2, 2,
                            crossfade_in_sec=fade),
        ),
        audio=None, target_width=160, target_height=120, fps=24,
    )


def _render(tmp: Path, spec: AssemblySpec) -> Path:
    out = tmp / "out.mp4"
    out.write_bytes(FfmpegMediaAssembler().assemble(spec).data)
    return out


def test_a_crossfade_keeps_the_timeline_length_and_blends_at_the_seam(tmp_path: Path):
    out = _render(tmp_path, _two_shots(tmp_path, fade=0.4))
    # Four seconds of clips stay four seconds: nothing overlaps.
    assert abs(_probe(out, "format=duration") - 4.0) < 0.15
    assert abs(_probe(out, "stream=duration", "a") - 4.0) < 0.15
    r, _, b = _rgb_at(out, 1.8)
    assert r > 150 and b < 60  # still the outgoing shot (red)
    r, _, b = _rgb_at(out, 2.2)
    assert r > 40 and b > 40  # mid-dissolve: both colours present
    r, _, b = _rgb_at(out, 3.5)
    assert b > 150 and r < 60  # fully the incoming shot (blue)


def test_a_hard_join_has_no_dissolve(tmp_path: Path):
    out = _render(tmp_path, _two_shots(tmp_path, fade=0.0))
    r, _, b = _rgb_at(out, 2.2)
    assert b > 150 and r < 60  # straight to blue right after the cut
    assert abs(_probe(out, "format=duration") - 4.0) < 0.15


def test_the_mix_is_normalised_to_minus_14_lufs(tmp_path: Path):
    out = _render(tmp_path, _two_shots(tmp_path, fade=0.0))
    assert abs(_integrated_lufs(out) - (-14.0)) < 1.0


def test_a_silent_video_is_left_alone_not_broken(tmp_path: Path):
    # Clips with no sound at all: the loudness measure is -inf, so skip the gain.
    out = _render(tmp_path, _two_shots(tmp_path, fade=0.0, audio=False))
    assert abs(_probe(out, "format=duration") - 4.0) < 0.15


def test_short_master_audio_no_longer_cuts_the_video(tmp_path: Path):
    # Song flow: a master track SHORTER than the video used to trim the video
    # (-shortest). The video is the timeline now; the audio is padded to it.
    audio = tmp_path / "song.wav"
    _ff("-f", "lavfi", "-i", "sine=frequency=330:sample_rate=44100", "-t", "1.5", str(audio))
    spec = AssemblySpec(
        segments=(
            AssemblySegment(1, _clip(tmp_path, "a.mp4", "red", audio=False), False, 2, 0),
            AssemblySegment(2, _clip(tmp_path, "b.mp4", "blue", audio=False), False, 2, 2),
        ),
        audio=FetchedMedia(audio.read_bytes(), "audio/wav"),
        target_width=160, target_height=120, fps=24,
    )
    out = _render(tmp_path, spec)
    assert abs(_probe(out, "format=duration") - 4.0) < 0.15
    assert abs(_probe(out, "stream=duration", "a") - 4.0) < 0.2
