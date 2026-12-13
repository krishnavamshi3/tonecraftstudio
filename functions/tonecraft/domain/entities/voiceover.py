"""Who says what in a scene's voice-over.

A scene's voice-over script is plain text, one spoken line per row, each line
naming its speaker::

    Narrator: Wait! Let us put it in the right place!
    Mimi [excited]: Yay! Red goes in the red basket!
    Father: Well done, Mimi.

Rules (so a multi-voice scene can never be ambiguous):

* every line must name a speaker — ``Narrator`` or a character in this scene;
* an optional ``[style]`` after the name steers delivery (mood / expression);
* each speaker gets a *distinct* voice within the scene (the TTS offers 5), a
  requested voice is honoured when valid and free, otherwise the next free one.

Pure: no Firebase / SDK imports.
"""

from __future__ import annotations

import re
from dataclasses import dataclass

NARRATOR = "Narrator"
VOICES = ("Kore", "Puck", "Zephyr", "Charon", "Fenrir")
MAX_SPEAKERS_PER_SCENE = len(VOICES)
MAX_SCRIPT_CHARS = 2000

_LINE = re.compile(
    r"^\s*(?P<speaker>[^:\[\]\n]{1,40}?)\s*(?:\[(?P<style>[^\]\n]{1,80})\])?\s*:\s*(?P<text>\S.*)$"
)


@dataclass(frozen=True)
class SpeechLine:
    speaker: str
    text: str
    style: str | None = None


class VoiceoverScriptError(ValueError):
    """The script is not a valid who-says-what list (message is shown to the user)."""


def parse_voiceover_script(script: str) -> list[SpeechLine]:
    """Split a script into ordered lines. Raises if any non-blank line has no
    speaker, so nothing is ever voiced by a guessed speaker."""
    if len(script) > MAX_SCRIPT_CHARS:
        raise VoiceoverScriptError(
            f"Voice-over script is too long (max {MAX_SCRIPT_CHARS} characters)."
        )
    lines: list[SpeechLine] = []
    for number, raw in enumerate(script.splitlines(), start=1):
        if not raw.strip():
            continue
        match = _LINE.match(raw)
        if match is None:
            raise VoiceoverScriptError(
                f'Line {number} has no speaker. Write each line as "Name: what they '
                f'say" (use "{NARRATOR}" for the off-screen voice).'
            )
        style = (match.group("style") or "").strip() or None
        lines.append(
            SpeechLine(match.group("speaker").strip(), match.group("text").strip(), style)
        )
    if not lines:
        raise VoiceoverScriptError("Write at least one line of voice-over first.")
    return lines


def resolve_speakers(
    lines: list[SpeechLine], allowed: list[str]
) -> list[SpeechLine]:
    """Canonicalise each speaker against the scene's cast (+ Narrator), case-
    insensitively. An unknown speaker is rejected with the list of valid ones."""
    by_key = {NARRATOR.lower(): NARRATOR}
    for name in allowed:
        if name.strip():
            by_key.setdefault(name.strip().lower(), name.strip())
    resolved: list[SpeechLine] = []
    for line in lines:
        canonical = by_key.get(line.speaker.lower())
        if canonical is None:
            valid = ", ".join(sorted(set(by_key.values())))
            raise VoiceoverScriptError(
                f'"{line.speaker}" is not in this scene. Speakers can be: {valid}.'
            )
        resolved.append(SpeechLine(canonical, line.text, line.style))
    return resolved


def speakers_in_order(lines: list[SpeechLine]) -> list[str]:
    seen: list[str] = []
    for line in lines:
        if line.speaker not in seen:
            seen.append(line.speaker)
    return seen


def assign_voices(
    speakers: list[str], requested: dict[str, str] | None = None
) -> list[tuple[str, str]]:
    """One distinct voice per speaker. Honours a valid, still-free requested voice
    (matched case-insensitively by speaker name); Narrator prefers the first
    voice; everyone else takes the next free one."""
    if len(speakers) > MAX_SPEAKERS_PER_SCENE:
        raise VoiceoverScriptError(
            f"A scene can have at most {MAX_SPEAKERS_PER_SCENE} different voices "
            f"(there are {len(speakers)} speakers)."
        )
    wanted = {k.strip().lower(): v for k, v in (requested or {}).items()}
    taken: set[str] = set()
    chosen: dict[str, str] = {}
    # First pass: requested voices, so an explicit choice always wins.
    for speaker in speakers:
        voice = wanted.get(speaker.lower())
        if voice in VOICES and voice not in taken:
            chosen[speaker] = voice
            taken.add(voice)
    # Second pass: fill the rest with the first free voice.
    for speaker in speakers:
        if speaker in chosen:
            continue
        voice = next(v for v in VOICES if v not in taken)
        chosen[speaker] = voice
        taken.add(voice)
    return [(s, chosen[s]) for s in speakers]
