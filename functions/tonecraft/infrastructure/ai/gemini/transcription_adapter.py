"""Gemini two-step song transcription (TranscriptionPort): verbatim transcribe
then multimodal timestamp alignment. Ported from legacy /transcribe-song.
Maps the SDK response to domain RawTranscription — no SDK type escapes."""

from __future__ import annotations

import base64
import json

from ....domain.entities.transcript import RawSegment, RawTranscription
from ....domain.ports import TranscriptionPort
from .client import GeminiClient

# Live-verified (Phase C, 2026-12-11): `gemini-3.5-transcribe` is NOT in the live
# model catalog (404 NOT_FOUND). `gemini-3.8-flash` transcribes audio input via
# generate_content and decodes correctly; `gemini-4-hydrogen` is a valid align model.
_TRANSCRIBE_MODEL = "gemini-3.8-flash"
_ALIGN_MODEL = "gemini-4-hydrogen"
_MODEL_LABEL = f"{_TRANSCRIBE_MODEL} + {_ALIGN_MODEL}"

_ALIGN_SCHEMA = {
    "type": "OBJECT",
    "properties": {
        "segments": {
            "type": "ARRAY",
            "items": {
                "type": "OBJECT",
                "properties": {
                    "startSec": {"type": "INTEGER"},
                    "endSec": {"type": "INTEGER"},
                    "section": {"type": "STRING"},
                    "text": {"type": "STRING"},
                },
                "required": ["startSec", "endSec", "section", "text"],
            },
        }
    },
    "required": ["segments"],
}


class GeminiTranscriptionAdapter(TranscriptionPort):
    def __init__(self, client: GeminiClient) -> None:
        self._client = client

    def transcribe(
        self, audio: bytes, mime_type: str, duration_hint_sec: int
    ) -> RawTranscription:
        sdk = self._client.sdk()
        audio_part = {
            "inlineData": {
                "mimeType": mime_type,
                "data": base64.b64encode(audio).decode("ascii"),
            }
        }

        transcribe_resp = sdk.models.generate_content(  # type: ignore[attr-defined]
            model=_TRANSCRIBE_MODEL,
            contents={
                "parts": [
                    audio_part,
                    {
                        "text": (
                            "Transcribe all sung lyrics in this song accurately line "
                            "by line, noting instrumental openings, interludes, or outros."
                        )
                    },
                ]
            },
        )
        raw_text = (getattr(transcribe_resp, "text", "") or "").strip()

        align_resp = sdk.models.generate_content(  # type: ignore[attr-defined]
            model=_ALIGN_MODEL,
            contents={
                "parts": [
                    audio_part,
                    {
                        "text": (
                            "You are an audio-to-lyrics timing aligner.\n"
                            f"Total audio duration is EXACTLY {duration_hint_sec} "
                            f"seconds (0 to {duration_hint_sec}).\n"
                            "Verbatim transcript:\n"
                            f"{raw_text or '(Instrumental or faint vocal song)'}\n\n"
                            f"Segment the entire 0s to {duration_hint_sec}s song into "
                            "contiguous, non-overlapping timed lyric sections (each 3 to "
                            "14 seconds) with exact startSec and endSec. Include "
                            "instrumental sections like Opening Music or Outro with empty "
                            "text if present."
                        )
                    },
                ]
            },
            config={
                "responseMimeType": "application/json",
                "responseSchema": _ALIGN_SCHEMA,
            },
        )

        segments = _parse_segments(getattr(align_resp, "text", "") or "{}")
        return RawTranscription(
            raw_text=raw_text, segments=segments, model_used=_MODEL_LABEL
        )


def _parse_segments(text: str) -> list[RawSegment]:
    cleaned = text.strip()
    for fence in ("```json", "```"):
        if cleaned.startswith(fence):
            cleaned = cleaned[len(fence) :]
    if cleaned.endswith("```"):
        cleaned = cleaned[:-3]
    cleaned = cleaned.strip()
    try:
        parsed = json.loads(cleaned or "{}")
    except (ValueError, TypeError):
        return []

    rows = parsed if isinstance(parsed, list) else parsed.get("segments", [])
    if not isinstance(rows, list):
        return []

    out: list[RawSegment] = []
    for row in rows:
        if not isinstance(row, dict):
            continue
        out.append(
            RawSegment(
                start_sec=_as_int(row.get("startSec")),
                end_sec=_as_int(row.get("endSec")),
                section=row.get("section"),
                text=row.get("text"),
            )
        )
    return out


def _as_int(value: object) -> int | None:
    if isinstance(value, bool):
        return None
    if isinstance(value, (int, float)):
        return int(value)
    return None
