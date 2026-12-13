"""Song transcription domain types (provider-agnostic).

The adapter returns a RawTranscription (verbatim text + loosely-timed raw
segments from the model); the use case normalizes it into contiguous,
non-overlapping TranscriptSegments. See the legacy /transcribe-song flow.
"""

from __future__ import annotations

from dataclasses import dataclass, field


@dataclass(frozen=True)
class RawSegment:
    """A model-proposed segment before normalization (fields may be missing)."""

    start_sec: int | None = None
    end_sec: int | None = None
    section: str | None = None
    text: str | None = None


@dataclass(frozen=True)
class RawTranscription:
    """What a TranscriptionPort returns: verbatim text + raw timed segments."""

    raw_text: str
    segments: list[RawSegment] = field(default_factory=list)
    model_used: str = ""


@dataclass(frozen=True)
class TranscriptSegment:
    """A normalized, clamped lyric segment with exact timing."""

    start_sec: int
    end_sec: int
    section: str
    text: str

    @property
    def duration_sec(self) -> int:
        return self.end_sec - self.start_sec

    def to_contract(self) -> dict[str, object]:
        return {
            "startSec": self.start_sec,
            "endSec": self.end_sec,
            "section": self.section,
            "text": self.text,
        }


@dataclass(frozen=True)
class TranscriptResult:
    transcript_text: str
    segments: list[TranscriptSegment]
    raw_transcript: str
    model_used: str
    credits_used: int
    tct_text: str = ""

    def to_contract(self) -> dict[str, object]:
        return {
            "transcriptText": self.transcript_text,
            "tctText": self.tct_text,
            "segments": [s.to_contract() for s in self.segments],
            "rawTranscript": self.raw_transcript,
            "modelUsed": self.model_used,
            "creditsUsed": self.credits_used,
        }
