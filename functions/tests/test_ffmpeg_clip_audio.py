"""Real-ffmpeg check of the story-flow (clip audio) assembly path."""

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


def _clip(path: Path, *, audio: bool) -> bytes:
    args = ["ffmpeg", "-y", "-f", "lavfi", "-i", "color=c=blue:s=320x180:d=2:r=24"]
    if audio:
        args += ["-f", "lavfi", "-i", "sine=frequency=440:duration=2"]
    args += ["-c:v", "libx264", "-pix_fmt", "yuv420p"]
    if audio:
        args += ["-c:a", "aac"]
    args += [str(path)]
    subprocess.run(args, check=True, capture_output=True)
    return path.read_bytes()


def test_clip_audio_assembly_keeps_speech_and_pads_silent_clips(tmp_path: Path) -> None:
    with_audio = _clip(tmp_path / "a.mp4", audio=True)
    silent = _clip(tmp_path / "b.mp4", audio=False)
    spec = AssemblySpec(
        segments=(
            AssemblySegment(1, FetchedMedia(with_audio, "video/mp4"), False, 2, 0),
            AssemblySegment(2, FetchedMedia(silent, "video/mp4"), False, 3, 2),
        ),
        audio=None,
        target_width=320,
        target_height=180,
    )
    out = FfmpegMediaAssembler().assemble(spec)
    final = tmp_path / "out.mp4"
    final.write_bytes(out.data)
    probe = subprocess.run(
        ["ffprobe", "-v", "error", "-show_entries", "stream=codec_type:format=duration",
         "-of", "json", str(final)],
        check=True, capture_output=True, text=True,
    )
    info = json.loads(probe.stdout)
    kinds = sorted(s["codec_type"] for s in info["streams"])
    assert kinds == ["audio", "video"]
    assert 4.5 <= float(info["format"]["duration"]) <= 5.6
