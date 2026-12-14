"""ffmpeg graph that joins the timeline's segments (pure, no I/O).

Hard joins use ``concat``. A soft join (a *crossfade*) keeps the timeline exactly
as long as the clips add up to: the outgoing clip holds its last frame for the
dissolve and ``xfade`` blends that held frame into the first ``fade`` seconds of
the incoming clip, which still starts exactly when its scene does. So scene
starts, voice-over placement and captions never move, whether or not a join is
soft. (Overlapping the clips instead would pull every later scene earlier by the
overlap.)

A scene that continues the previous clip natively (``continuous``) has no seam to
hide, so it is joined hard.
"""

from __future__ import annotations

from collections.abc import Sequence


def build_join_graph(
    durations: Sequence[float],
    fades: Sequence[float],
    *,
    with_audio: bool,
    fps: int = 24,
) -> str:
    """``-filter_complex`` joining inputs 0..n-1 in order; ends in ``[vout]`` (and
    ``[aout]`` when ``with_audio``). ``fades[i]`` is the dissolve into segment i
    (``fades[0]`` is ignored); 0 means a hard join."""
    n = len(durations)
    if n == 0:
        raise ValueError("nothing to join")
    # xfade needs every input at one constant frame rate and timebase.
    parts = [f"[{i}:v]setpts=PTS-STARTPTS,fps={fps},settb=AVTB[s{i}]" for i in range(n)]
    cur, cur_len = "s0", float(durations[0])
    for i in range(1, n):
        out = f"j{i}"
        fade = fades[i] if i < len(fades) else 0.0
        if fade > 0:
            parts.append(f"[{cur}]tpad=stop_mode=clone:stop_duration={fade:.3f}[p{i}]")
            parts.append(
                f"[p{i}][s{i}]xfade=transition=fade:duration={fade:.3f}"
                f":offset={cur_len:.3f}[{out}]"
            )
        else:
            parts.append(f"[{cur}][s{i}]concat=n=2:v=1:a=0[{out}]")
        cur = out
        cur_len += float(durations[i])
    parts.append(f"[{cur}]format=yuv420p[vout]")
    if with_audio:
        ins = "".join(f"[{i}:a]" for i in range(n))
        parts.append(f"{ins}concat=n={n}:v=0:a=1[aout]")
    return ";".join(parts)


def has_crossfade(fades: Sequence[float]) -> bool:
    return any(f > 0 for f in list(fades)[1:])
