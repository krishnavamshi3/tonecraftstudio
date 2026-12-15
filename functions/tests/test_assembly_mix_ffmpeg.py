"""Runs the real ffmpeg mix (skipped when ffmpeg isn't installed, e.g. CI).

Builds tiny synthetic media, assembles it with voice-overs + music, and checks
the facts a listener would care about: the video is still the right length, the
audio is there, and the clips' own sound really ducks while the voice speaks."""

from __future__ import annotations

import re
import shutil
import subprocess
from pathlib import Path

import pytest

from tonecraft.domain.entities.media import FetchedMedia
from tonecraft.domain.ports import AssemblySegment, AssemblySpec, AssemblyVoiceover
from tonecraft.infrastructure.media.ffmpeg_assembler import FfmpegMediaAssembler

pytestmark = pytest.mark.skipif(
    shutil.which("ffmpeg") is None or shutil.which("ffprobe") is None,
    reason="ffmpeg/ffprobe not installed",
)

BASE_HZ = 220  # the clips' own sound
VOICE_HZ = 1000
MUSIC_HZ = 330


def _ff(*args: str) -> bytes:
    done = subprocess.run(  # noqa: S603, S607 - fixed test args
        ["ffmpeg", "-y", "-loglevel", "error", *args], capture_output=True, check=True
    )
    return done.stdout


def _clip(tmp: Path, name: str) -> FetchedMedia:
    out = tmp / name
    _ff(
        "-f", "lavfi", "-i", "testsrc=size=160x120:rate=24",
        "-f", "lavfi", "-i", f"sine=frequency={BASE_HZ}:sample_rate=44100",
        "-t", "2", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", str(out),
    )
    return FetchedMedia(out.read_bytes(), "video/mp4")


def _tone(tmp: Path, name: str, hz: int, seconds: float) -> FetchedMedia:
    out = tmp / name
    _ff("-f", "lavfi", "-i", f"sine=frequency={hz}:sample_rate=44100", "-t", str(seconds), str(out))
    return FetchedMedia(out.read_bytes(), "audio/wav")


def _probe(path: Path, entries: str, select: str | None = None) -> str:
    cmd = ["ffprobe", "-v", "error"]
    if select:
        cmd += ["-select_streams", select]
    cmd += ["-show_entries", entries, "-of", "csv=p=0", str(path)]
    return subprocess.run(cmd, capture_output=True, text=True, check=True).stdout.strip()  # noqa: S603


def _level_db(path: Path, hz: int, start: float, length: float) -> float:
    """Mean level of one frequency inside a time window."""
    done = subprocess.run(  # noqa: S603, S607
        [
            "ffmpeg", "-hide_banner", "-ss", str(start), "-t", str(length), "-i", str(path),
            "-af", f"bandpass=f={hz}:width_type=h:w=30,volumedetect", "-f", "null", "-",
        ],
        capture_output=True, text=True, check=True,
    )
    m = re.search(r"mean_volume: (-?[\d.]+|-inf) dB", done.stderr)
    assert m, done.stderr
    return -120.0 if m.group(1) == "-inf" else float(m.group(1))


def _spec(tmp: Path, *, voice: bool, music: bool) -> AssemblySpec:
    segs = tuple(
        AssemblySegment(index=i, media=_clip(tmp, f"c{i}.mp4"), is_still=False,
                        duration_sec=2, audio_start_sec=0)
        for i in (1, 2)
    )
    voices = (
        (AssemblyVoiceover(_tone(tmp, "vo.wav", VOICE_HZ, 1.2), 2.0, 2.0, 1.2),)
        if voice else ()
    )
    return AssemblySpec(
        segments=segs, audio=None, target_width=160, target_height=120, fps=24,
        voiceovers=voices,
        music=_tone(tmp, "music.wav", MUSIC_HZ, 1.0) if music else None,
    )


def _render(tmp: Path, name: str, spec: AssemblySpec) -> Path:
    out = tmp / name
    out.write_bytes(FfmpegMediaAssembler().assemble(spec).data)
    return out


def test_voiceover_and_music_keep_the_length_and_add_audio(tmp_path: Path):
    out = _render(tmp_path, "mix.mp4", _spec(tmp_path, voice=True, music=True))
    assert abs(float(_probe(out, "format=duration")) - 4.0) < 0.3
    # The AUDIO track itself must span the whole video, not stop when the last
    # voice-over (which ends at 3.2 s here) does.
    assert abs(float(_probe(out, "stream=duration", "a")) - 4.0) < 0.15
    assert _probe(out, "stream=codec_type", "a") == "audio"
    assert _probe(out, "stream=codec_type", "v") == "video"


def test_voiceover_sits_in_its_scene_and_ducks_the_clip_sound(tmp_path: Path):
    plain = _render(tmp_path, "plain.mp4", _spec(tmp_path, voice=False, music=False))
    mixed = _render(tmp_path, "mixed.mp4", _spec(tmp_path, voice=True, music=False))

    # Scene 1 (0-2 s) has no voice-over: its clip sound is untouched.
    assert abs(_level_db(mixed, BASE_HZ, 0.1, 1.5) - _level_db(plain, BASE_HZ, 0.1, 1.5)) < 1.5
    # The voice is only heard in scene 2 (2-3.2 s).
    # (Levels are relative: the finished mix is loudness-normalised, so absolute
    # dB values depend on the gain it was given.)
    voice_in_scene_2 = _level_db(mixed, VOICE_HZ, 2.3, 0.8)
    assert _level_db(mixed, VOICE_HZ, 0.1, 1.5) < voice_in_scene_2 - 40
    assert voice_in_scene_2 > -30
    # While it speaks, the clip's own sound drops clearly (sidechain ducking).
    assert _level_db(mixed, BASE_HZ, 2.4, 0.7) < _level_db(plain, BASE_HZ, 2.4, 0.7) - 4


def test_clip_sound_and_music_continue_after_the_last_voiceover(tmp_path: Path):
    # The only voice-over ends at 3.2 s of a 4 s video: the rest must not go silent.
    out = _render(tmp_path, "tail.mp4", _spec(tmp_path, voice=True, music=True))
    assert _level_db(out, BASE_HZ, 3.3, 0.5) > -40  # clip sound still there
    assert _level_db(out, MUSIC_HZ, 3.3, 0.5) > -70  # music still there (fading)


def test_music_bed_loops_to_the_video_length_and_fades_out(tmp_path: Path):
    # The music is only 1 s long but the video is 4 s: it must keep playing.
    out = _render(tmp_path, "music.mp4", _spec(tmp_path, voice=False, music=True))
    assert _level_db(out, MUSIC_HZ, 2.2, 1.0) > -70  # still audible after 1 s
    assert _level_db(out, MUSIC_HZ, 3.6, 0.4) < _level_db(out, MUSIC_HZ, 1.0, 0.4)  # fading
    assert abs(float(_probe(out, "format=duration")) - 4.0) < 0.3


def test_without_extras_the_video_still_has_its_own_sound(tmp_path: Path):
    out = _render(tmp_path, "plain.mp4", _spec(tmp_path, voice=False, music=False))
    assert abs(_level_db(out, BASE_HZ, 0.1, 3.5)) < 40  # base tone present
