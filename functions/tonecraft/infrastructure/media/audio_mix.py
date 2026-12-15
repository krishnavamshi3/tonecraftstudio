"""Audio mix plan for a finished video: voice-over on top, music ducked under it.

Pure (stdlib only) so it is shared by the ffmpeg adapter and unit-tested without
a binary. The adapter feeds ffmpeg the finished video (input 0, its audio is the
*base*: each clip's own sound, or the master track), then one input per
voice-over (1..n), then the music (n+1)::

    base  ──────────────────────────────────────────────┐
    voice-overs → [placed at each scene's start] → vo ─┬─┼─► amix → alimiter → out
                       sidechain key ──────────────────┤ │
    music (looped, -18 dB, faded) ─► ducked by vo ──────┘ │
    base ducked by vo ────────────────────────────────────┘

Rules, so it sounds like a produced Short rather than three stacked tracks:

* the voice-over bus is padded to the full video length (a sidechain key that
  ends early would silence everything after the last voice-over);
* a voice-over starts with its scene. Scene lengths are fitted to the measured
  narration *before* the clips are made, so this is only a safety net: a
  voice-over a little long for its slot is sped up by at most 10 % (not
  noticeable), and anything still longer is cut at the slot;
* while anyone speaks the music and the clips' own sound **duck** (sidechain);
* music loops to cover the whole video, sits well under the voice, fades in and
  out; the sum is limited so it can't clip.
"""

from __future__ import annotations

from collections.abc import Sequence
from dataclasses import dataclass

MAX_SPEEDUP = 1.1
MUSIC_DB = -18.0
_FMT = "aformat=sample_rates=44100:channel_layouts=stereo"
# Linear amplitude above which the voice-over counts as "speaking".
_DUCK_THRESHOLD = 0.02
_FADE_IN_SEC = 0.6
_FADE_OUT_SEC = 1.5


@dataclass(frozen=True)
class MixVoice:
    """One scene's voice-over: where it starts in the final video, the room the
    scene gives it, and how long the generated audio actually is."""

    start_sec: float
    slot_sec: float
    duration_sec: float


def voice_tempo(duration_sec: float, slot_sec: float) -> float:
    """Speed-up (>= 1.0) that makes a slightly-long voice-over fit its scene."""
    if slot_sec <= 0 or duration_sec <= slot_sec:
        return 1.0
    return min(MAX_SPEEDUP, duration_sec / slot_sec)


def build_mix_filter(
    voices: Sequence[MixVoice],
    *,
    total_sec: float,
    has_music: bool,
    music_db: float = MUSIC_DB,
) -> str | None:
    """The ``-filter_complex`` graph, ending in the ``[aout]`` label — or None when
    there is nothing to mix (the video is left as it is)."""
    n = len(voices)
    if n == 0 and not has_music:
        return None

    g: list[str] = [f"[0:a]{_FMT}[base]"]
    for i, v in enumerate(voices, start=1):
        tempo = voice_tempo(v.duration_sec, v.slot_sec)
        chain = f"[{i}:a]{_FMT}"
        if tempo > 1.0001:
            chain += f",atempo={tempo:.4f}"
        delay_ms = max(0, round(v.start_sec * 1000))
        slot = max(0.1, v.slot_sec)
        chain += (
            f",atrim=0:{slot:.3f},asetpts=PTS-STARTPTS,"
            f"adelay={delay_ms}|{delay_ms}[v{i}]"
        )
        g.append(chain)

    keys = (1 if n else 0) + (1 if has_music and n else 0)
    mixed = ["[base]"]
    if n:
        # Sum the voice-overs (they occupy different scenes, so they don't overlap).
        # Padded with silence to the video's full length: sidechaincompress ends
        # when its key ends, so an unpadded key would cut the clip sound and music
        # off right after the last voice-over.
        pad = f"apad=whole_dur={total_sec:.3f}"
        if n == 1:
            g.append(f"[v1]{pad}[vo]")
        else:
            ins = "".join(f"[v{i}]" for i in range(1, n + 1))
            g.append(
                f"{ins}amix=inputs={n}:normalize=0:dropout_transition=0,{pad}[vo]"
            )
        # One copy to mix in, plus one sidechain key for each thing being ducked.
        copies = 1 + keys
        labels = ["[vo_mix]"] + [f"[vo_k{k}]" for k in range(1, keys + 1)]
        g.append(f"[vo]asplit={copies}{''.join(labels)}")
        g.append(
            f"[base][vo_k1]sidechaincompress=threshold={_DUCK_THRESHOLD}:ratio=6:"
            "attack=20:release=350[base_d]"
        )
        mixed = ["[base_d]", "[vo_mix]"]

    if has_music:
        mi = n + 1
        fade_out_at = max(0.0, total_sec - _FADE_OUT_SEC)
        g.append(
            f"[{mi}:a]{_FMT},aloop=loop=-1:size=2147483647,"
            f"atrim=0:{total_sec:.3f},asetpts=PTS-STARTPTS,"
            f"volume={music_db:.1f}dB,"
            f"afade=t=in:st=0:d={_FADE_IN_SEC},"
            f"afade=t=out:st={fade_out_at:.3f}:d={_FADE_OUT_SEC}[music]"
        )
        if n:
            g.append(
                f"[music][vo_k2]sidechaincompress=threshold={_DUCK_THRESHOLD}:"
                "ratio=8:attack=15:release=500[music_d]"
            )
            mixed.append("[music_d]")
        else:
            mixed.append("[music]")

    g.append(
        f"{''.join(mixed)}amix=inputs={len(mixed)}:normalize=0:duration=first:"
        "dropout_transition=0,alimiter=limit=0.97[aout]"
    )
    return ";".join(g)


# --- Loudness: normalise the finished mix to YouTube's -14 LUFS -------------------
LOUDNESS_I = -14.0  # integrated loudness target, LUFS
LOUDNESS_TP = -1.5  # true-peak ceiling, dBTP
LOUDNESS_LRA = 11.0

_LOUDNORM_KEYS = ("input_i", "input_tp", "input_lra", "input_thresh", "target_offset")


def base_audio_filter() -> str:
    """The graph for a video that has nothing to mix in: its own sound, as ``[aout]``."""
    return f"[0:a]{_FMT}[aout]"


def measure_loudness_filter(graph: str) -> str:
    """``graph`` plus a loudnorm analysis tail that prints JSON stats to stderr,
    ending in ``[am]`` (map it to a null output)."""
    return (
        f"{graph};[aout]loudnorm=I={LOUDNESS_I}:TP={LOUDNESS_TP}:LRA={LOUDNESS_LRA}:"
        "print_format=json[am]"
    )


def parse_loudnorm_json(stderr: str) -> dict[str, float] | None:
    """The measured stats from a loudnorm analysis pass, or None when they are
    missing or not finite (silence reports ``-inf``): then the audio is left as is."""
    import json
    import math

    end = stderr.rfind("}")
    start = stderr.rfind("{", 0, end + 1) if end != -1 else -1
    if start == -1:
        return None
    try:
        raw = json.loads(stderr[start : end + 1])
        out = {k: float(raw[k]) for k in _LOUDNORM_KEYS}
    except (ValueError, KeyError, TypeError):
        return None
    return out if all(math.isfinite(v) for v in out.values()) else None


def apply_loudness_filter(graph: str, measured: dict[str, float]) -> str:
    """``graph`` plus the second loudnorm pass, which uses the measured stats to
    apply one straight gain (no pumping); ends in ``[anorm]``."""
    return (
        f"{graph};[aout]loudnorm=I={LOUDNESS_I}:TP={LOUDNESS_TP}:LRA={LOUDNESS_LRA}:"
        f"measured_I={measured['input_i']:.2f}:measured_TP={measured['input_tp']:.2f}:"
        f"measured_LRA={measured['input_lra']:.2f}:"
        f"measured_thresh={measured['input_thresh']:.2f}:"
        f"offset={measured['target_offset']:.2f}:linear=true[anorm]"
    )

