"""Audio metadata + generated-audio domain types (provider-agnostic)."""

from __future__ import annotations

from dataclasses import dataclass


@dataclass(frozen=True)
class AudioMetadata:
    """Probed metadata for an audio asset (ffprobe-derived)."""

    duration_sec: float
    mime_type: str
    sample_rate: int | None = None
    channels: int | None = None

    def to_contract(self) -> dict[str, object]:
        return {
            "durationSec": round(self.duration_sec, 3),
            "mimeType": self.mime_type,
            "sampleRate": self.sample_rate,
            "channels": self.channels,
        }


@dataclass(frozen=True)
class GeneratedAudio:
    """Raw audio bytes from a music/voiceover model, mapped out of any SDK type."""

    data: bytes
    mime_type: str
    model: str
    duration_sec: float | None = None


@dataclass(frozen=True)
class StoredAudioResult:
    """A generated-and-stored audio asset returned to the client (song/voiceover)."""

    url: str
    mime_type: str
    duration_sec: float
    model_used: str
    credits_used: int
    lyrics: str | None = None

    def to_contract(self) -> dict[str, object]:
        out: dict[str, object] = {
            "audio": {
                "url": self.url,
                "mimeType": self.mime_type,
                "durationSec": round(self.duration_sec, 3),
            },
            "modelUsed": self.model_used,
            "creditsUsed": self.credits_used,
        }
        if self.lyrics is not None:
            out["lyriaLyrics"] = self.lyrics
        return out
