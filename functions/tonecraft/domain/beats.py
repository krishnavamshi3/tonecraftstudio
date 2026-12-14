"""Timing sanity checks for a beat script (pure, no I/O).

A scene is a fixed-length clip. If the narration written for it takes longer to
say than the clip lasts, the voice-over and the picture drift apart, which is the
root of most sync problems. These checks run on a *valid* script and return
human-readable warnings; they never make a script invalid, so older scripts keep
working.
"""

from __future__ import annotations

from .formats.script_format import TcsDocument, TcsScene

# Calm child-directed narration runs about 2.2 words a second (≈130 wpm), with
# a short breath between sentences.
WORDS_PER_SEC = 2.2
SENTENCE_PAUSE_SEC = 0.25
MAX_BEAT_GAP_SEC = 1.5


def estimate_speech_sec(text: str) -> float:
    """Rough spoken length of [text] in seconds (0 for blank text)."""
    words = len(text.split())
    if not words:
        return 0.0
    sentences = max(1, sum(text.count(c) for c in ".!?"))
    return words / WORDS_PER_SEC + sentences * SENTENCE_PAUSE_SEC


def scene_speech_sec(scene: TcsScene) -> float:
    return sum(estimate_speech_sec(d.text) for d in scene.dialogue)


def scene_warnings(scene: TcsScene) -> list[str]:
    out: list[str] = []
    spoken = scene_speech_sec(scene)
    if spoken > scene.duration_sec:
        out.append(
            f"Scene {scene.number}: the dialogue needs about {spoken:.0f}s to say but the "
            f"scene is {scene.duration_sec:g}s — shorten the lines or lengthen the scene."
        )
    timed = sorted(
        ((a.start_sec, a.end_sec) for a in scene.actions if a.start_sec is not None),
        key=lambda r: r[0] or 0.0,
    )
    if timed:
        cursor = 0.0
        for start, end in timed:
            if (start or 0.0) - cursor > MAX_BEAT_GAP_SEC:
                out.append(
                    f"Scene {scene.number}: nothing happens from {cursor:g}s to "
                    f"{start:g}s — add an action so the motion is continuous."
                )
            cursor = max(cursor, end or 0.0)
        if scene.duration_sec - cursor > MAX_BEAT_GAP_SEC:
            out.append(
                f"Scene {scene.number}: actions stop at {cursor:g}s of {scene.duration_sec:g}s "
                "— extend the last action to the end of the scene."
            )
    return out


def script_warnings(doc: TcsDocument) -> list[str]:
    out: list[str] = []
    for scene in doc.scenes:
        out.extend(scene_warnings(scene))
    return out
