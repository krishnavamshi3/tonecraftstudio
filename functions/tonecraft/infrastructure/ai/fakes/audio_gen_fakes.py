"""Fake music + voiceover generators (tests; no network, no key)."""

from __future__ import annotations

from ....domain.entities.audio import GeneratedAudio
from ....domain.ports import (
    MusicGenerationPort,
    MusicGenerationRequest,
    VoiceoverPort,
    VoiceoverRequest,
)


class FakeMusicGeneration(MusicGenerationPort):
    def __init__(self, *, duration_sec: float | None = 30.0, fail: bool = False) -> None:
        self._duration = duration_sec
        self._fail = fail
        self.last_request: MusicGenerationRequest | None = None

    def generate(self, request: MusicGenerationRequest) -> GeneratedAudio:
        self.last_request = request
        if self._fail:
            raise RuntimeError("lyria unavailable")
        return GeneratedAudio(
            data=b"ID3-fake-song",
            mime_type="audio/mpeg",
            model=request.model,
            duration_sec=self._duration,
        )


class FakeVoiceover(VoiceoverPort):
    def __init__(self, *, duration_sec: float | None = 12.0, fail: bool = False) -> None:
        self._duration = duration_sec
        self._fail = fail
        self.last_request: VoiceoverRequest | None = None

    def synthesize(self, request: VoiceoverRequest) -> GeneratedAudio:
        self.last_request = request
        if self._fail:
            raise RuntimeError("tts unavailable")
        return GeneratedAudio(
            data=b"RIFF-fake-wav",
            mime_type="audio/wav",
            model=request.model,
            duration_sec=self._duration,
        )
