"""Who tells a story project's tale (pure, no I/O).

Only meaningful for the story flow (the song flow uses the vocal mode). The wire
strings mirror the client's ``NarrationMode`` and firestore.rules
``narrationMode``. A project without one behaves as ``mixed`` — what every story
did before the setting existed.
"""

from __future__ import annotations

from enum import StrEnum

NARRATOR = "Narrator"


class NarrationMode(StrEnum):
    NARRATOR_ONLY = "narrator_only"  # off-screen narrator; characters never speak
    CHARACTERS_SPEAK = "characters_speak"  # on-camera speech; no narrator
    MIXED = "mixed"  # narrator + on-camera speech
    MUSIC_ONLY = "music_only"  # no spoken words at all; told through action + music

    @property
    def has_speech(self) -> bool:
        return self is not NarrationMode.MUSIC_ONLY

    @property
    def has_narrator(self) -> bool:
        return self in (NarrationMode.NARRATOR_ONLY, NarrationMode.MIXED)

    @property
    def characters_speak_on_camera(self) -> bool:
        return self in (NarrationMode.CHARACTERS_SPEAK, NarrationMode.MIXED)


def parse_narration_mode(raw: object) -> NarrationMode:
    """The mode for a wire value; anything missing or unknown is ``mixed``."""
    try:
        return NarrationMode(str(raw))
    except ValueError:
        return NarrationMode.MIXED


def script_rules(mode: NarrationMode) -> str:
    """Extra rules appended to the story-script prompt for [mode]."""
    if mode is NarrationMode.NARRATOR_ONLY:
        return (
            "- NARRATION MODE: narrator only. The ONLY Dialogue speaker is "
            '"Narrator". Characters NEVER speak: no character dialogue lines. '
            "Show what characters feel and do through concrete Action lines."
        )
    if mode is NarrationMode.CHARACTERS_SPEAK:
        return (
            "- NARRATION MODE: characters speak. There is NO narrator: never write "
            '"Narrator" lines. The story is carried by short spoken lines from the '
            "cast, backed by Action lines."
        )
    if mode is NarrationMode.MUSIC_ONLY:
        return (
            "- NARRATION MODE: music only. There is NO voice-over and NO spoken "
            "words: omit the Dialogue block from every scene entirely. The story is "
            "told only through detailed, sequential Action lines (what each "
            "character does, feels and reacts to, with timings) and an Audio line "
            "describing the background music's mood and instruments for that scene. "
            "Every scene needs at least 2 Action lines."
        )
    return (
        "- NARRATION MODE: narrator + characters. A narrator frames the story and "
        "the characters also speak short lines on camera."
    )


def speaker_problem(mode: NarrationMode, speakers: list[str]) -> str | None:
    """Why a voice-over with [speakers] doesn't fit [mode] (None when it does)."""
    if not mode.has_speech:
        return "This project is music only — it has no voice-over."
    has_narrator = any(s.lower() == NARRATOR.lower() for s in speakers)
    others = [s for s in speakers if s.lower() != NARRATOR.lower()]
    if mode is NarrationMode.NARRATOR_ONLY and others:
        return (
            "This project is narrator only — characters don't speak "
            f"(remove the lines for {', '.join(others)})."
        )
    if mode is NarrationMode.CHARACTERS_SPEAK and has_narrator:
        return "This project has no narrator — remove the Narrator lines."
    return None
