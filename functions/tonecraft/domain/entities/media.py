"""Media domain types produced by AI adapters (provider-agnostic)."""

from __future__ import annotations

from dataclasses import dataclass


@dataclass(frozen=True)
class GeneratedImage:
    """Raw image bytes from an image model, mapped out of any SDK type."""

    data: bytes
    mime_type: str
    model: str


@dataclass(frozen=True)
class FetchedMedia:
    """Bytes read back from storage (e.g. an uploaded song)."""

    data: bytes
    mime_type: str


@dataclass(frozen=True)
class GeneratedVideo:
    """Raw video bytes from a video model, mapped out of any SDK type. The
    `interaction_id` chains multi-turn extensions (gemini-omni)."""

    data: bytes
    mime_type: str
    model: str
    interaction_id: str | None = None


@dataclass(frozen=True)
class GeneratedCharacterResult:
    """What the character generator returns to the client (post-storage)."""

    reference_image_url: str
    model_used: str
    style_dna: str

    def to_contract(self) -> dict[str, str]:
        return {
            "referenceImageUrl": self.reference_image_url,
            "modelUsed": self.model_used,
            "styleDna": self.style_dna,
        }
