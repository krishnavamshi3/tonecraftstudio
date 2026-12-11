"""Fake transcription (tests; no network, no key)."""

from __future__ import annotations

from ....domain.entities.transcript import RawSegment, RawTranscription
from ....domain.ports import TranscriptionPort


class FakeTranscription(TranscriptionPort):
    def __init__(
        self,
        *,
        raw_text: str = "",
        segments: list[RawSegment] | None = None,
        model_used: str = "fake-transcribe",
        fail: bool = False,
    ) -> None:
        self._raw_text = raw_text
        self._segments = segments or []
        self._model_used = model_used
        self._fail = fail
        self.last_duration_hint: int | None = None

    def transcribe(
        self, audio: bytes, mime_type: str, duration_hint_sec: int
    ) -> RawTranscription:
        self.last_duration_hint = duration_hint_sec
        if self._fail:
            raise RuntimeError("transcription model unavailable")
        return RawTranscription(
            raw_text=self._raw_text,
            segments=self._segments,
            model_used=self._model_used,
        )
