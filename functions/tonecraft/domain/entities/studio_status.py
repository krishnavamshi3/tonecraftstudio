"""Studio health + active-model snapshot. Mirrors the client `StudioStatus`
entity and `GET /api/status` (docs/API_CONTRACT.md §1)."""

from __future__ import annotations

from dataclasses import dataclass


@dataclass(frozen=True)
class StudioModels:
    agent: str
    transcription: str
    planner: str
    draft_image: str
    image: str
    video: str

    def to_contract(self) -> dict[str, str]:
        # Keys match the API contract (camelCase on the wire).
        return {
            "agent": self.agent,
            "transcription": self.transcription,
            "planner": self.planner,
            "draftImage": self.draft_image,
            "image": self.image,
            "video": self.video,
        }


@dataclass(frozen=True)
class StudioStatus:
    gemini_configured: bool
    ffmpeg_available: bool
    models: StudioModels

    @property
    def is_operational(self) -> bool:
        return self.gemini_configured

    def to_contract(self) -> dict[str, object]:
        return {
            "geminiConfigured": self.gemini_configured,
            "ffmpegAvailable": self.ffmpeg_available,
            "models": self.models.to_contract(),
        }
