"""Transcribe an uploaded song into timestamped lyric segments.
Ported from legacy POST /api/projects/:id/transcribe-song.

The segment normalization + transcript formatting are pure functions (unit
tested directly); the two-step Gemini flow lives in the adapter behind
TranscriptionPort, and the audio bytes are read via MediaFetchPort.
"""

from __future__ import annotations

from dataclasses import dataclass

from ...domain.entities.authenticated_user import AuthenticatedUser
from ...domain.entities.ledger import LedgerEntry
from ...domain.entities.transcript import (
    RawSegment,
    TranscriptResult,
    TranscriptSegment,
)
from ...domain.failures import NotFoundFailure, ProviderFailure, ValidationFailure
from ...domain.formats.transcript_format import (
    SegmentKind,
    TctDocument,
    TctSegment,
    serialize_transcript,
)
from ...domain.ports import LedgerPort, MediaFetchPort, TranscriptionPort
from ...domain.result import Err, Ok, Result
from ...domain.shorts import is_shorts, shorts_duration_message
from ...infrastructure.ai.models import usd_for_credits
from ..credits.budget_guard import BudgetGuard
from ..ratelimit.rate_limit_guard import RateLimitGuard

_TRANSCRIBE_CREDITS = 2
_DEFAULT_DURATION_SEC = 32.0


@dataclass(frozen=True)
class TranscribeSongRequest:
    audio_url: str
    mime_type: str
    duration_sec: float = 0.0
    title: str | None = None
    project_id: str | None = None
    project_title: str | None = None
    project_type: str | None = None


def resolve_total_duration(duration_hint_sec: float) -> int:
    """Clamp the measured/hinted duration the way the legacy flow does."""
    measured = duration_hint_sec if duration_hint_sec > 0 else _DEFAULT_DURATION_SEC
    return max(6, round(measured))


def normalize_segments(
    raw_segments: list[RawSegment], total_dur: int, raw_text: str
) -> list[TranscriptSegment]:
    """Collapse model-proposed segments into contiguous, non-overlapping,
    clamped segments spanning 0..total_dur. Mirrors the legacy cursor walk."""
    out: list[TranscriptSegment] = []
    cursor = 0
    n = len(raw_segments)
    for i, item in enumerate(raw_segments):
        start = 0 if i == 0 else cursor
        end = round(item.end_sec) if item.end_sec is not None else start + 6
        if i == n - 1:
            end = total_dur
        end = max(start + 3, min(total_dur, end))
        if start >= total_dur:
            break
        cursor = end
        section = item.section or ("Opening Music" if i == 0 else "Verse")
        out.append(
            TranscriptSegment(
                start_sec=start,
                end_sec=end,
                section=str(section),
                text=(item.text or "").strip(),
            )
        )
    if not out:
        out.append(
            TranscriptSegment(
                start_sec=0, end_sec=total_dur, section="Verse", text=raw_text.strip()
            )
        )
    return out


_VOCABLES = {
    "hmm", "mm", "mmm", "hm", "ooh", "oh", "ah", "aah", "ooo", "la", "na", "da",
    "lullaby", "(humming)", "humming", "[humming]",
}  # fmt: skip


def infer_kind(text: str) -> SegmentKind:
    """Classify a raw segment: empty -> instrumental, wordless vocables ->
    humming, otherwise sung lyrics."""
    words = [w.strip(".,!?-~()[]").lower() for w in text.split()]
    words = [w for w in words if w]
    if not words:
        return SegmentKind.instrumental
    if all(w in _VOCABLES or set(w) <= set("hmoa") for w in words):
        return SegmentKind.humming
    return SegmentKind.lullaby


def to_tct(segments: list[TranscriptSegment], total_dur: int, language: str = "en") -> str:
    """Render segments in the ToneCraft Transcript Format (docs/FORMATS.md)."""
    tct = []
    for seg in segments:
        kind = infer_kind(seg.text)
        text = seg.text.replace("\n", " ").replace("|", "/").strip() if kind.needs_text else ""
        tct.append(TctSegment(seg.start_sec, seg.end_sec, kind, seg.section, text))
    return serialize_transcript(TctDocument(float(total_dur), language, tuple(tct)))


def _fmt_mmss(sec: int) -> str:
    s = max(0, round(sec))
    return f"{s // 60:02d}:{s % 60:02d}"


def format_transcript(segments: list[TranscriptSegment]) -> str:
    lines = []
    for seg in segments:
        label = f": {seg.text}" if seg.text else " (Instrumental)"
        lines.append(
            f"[{_fmt_mmss(seg.start_sec)} - {_fmt_mmss(seg.end_sec)}] "
            f"({seg.duration_sec}s) {seg.section}{label}"
        )
    return "\n".join(lines)


class TranscribeSongUseCase:
    def __init__(
        self,
        media: MediaFetchPort,
        transcription: TranscriptionPort,
        ledger: LedgerPort,
        budget: BudgetGuard | None = None,
        rate_limiter: RateLimitGuard | None = None,
    ) -> None:
        self._media = media
        self._transcription = transcription
        self._ledger = ledger
        self._budget = budget
        self._rate_limiter = rate_limiter

    def execute(
        self, request: TranscribeSongRequest, user: AuthenticatedUser
    ) -> Result[TranscriptResult]:
        if not request.audio_url.strip():
            return Err(ValidationFailure("Upload a song audio file first before transcribing."))

        if is_shorts(request.project_type) and request.duration_sec > 0:
            reason = shorts_duration_message(request.duration_sec, "song")
            if reason:
                return Err(ValidationFailure(reason))

        if self._budget is not None:
            denied = self._budget.check(
                owner_id=user.uid,
                project_id=request.project_id,
                planned_credits=_TRANSCRIBE_CREDITS,
            )
            if denied is not None:
                return Err(denied)

        if self._rate_limiter is not None:
            denied = self._rate_limiter.check_and_reserve(owner_id=user.uid, model="transcription")
            if denied is not None:
                return Err(denied)

        try:
            media = self._media.fetch(request.audio_url)
        except Exception:  # noqa: BLE001 - missing/unreadable asset
            return Err(NotFoundFailure("Uploaded song file could not be located."))

        total_dur = resolve_total_duration(request.duration_sec)
        safe_mime = media.mime_type if media.mime_type.startswith("audio/") else request.mime_type

        try:
            raw = self._transcription.transcribe(media.data, safe_mime, total_dur)
        except Exception:  # noqa: BLE001 - map provider error to domain failure
            return Err(ProviderFailure("Song transcription failed. Please try again."))

        segments = normalize_segments(raw.segments, total_dur, raw.raw_text)
        transcript_text = format_transcript(segments)

        self._ledger.append(
            LedgerEntry(
                owner_id=user.uid,
                project_id=request.project_id or "project",
                project_title=request.title or request.project_title or "Uploaded Song",
                action=(
                    f"Transcribed Song with Timestamps "
                    f"({len(segments)} timed segments, {total_dur}s)"
                ),
                model=raw.model_used or "transcription",
                credits=_TRANSCRIBE_CREDITS,
                estimated_usd=usd_for_credits(_TRANSCRIBE_CREDITS),
            )
        )

        return Ok(
            TranscriptResult(
                transcript_text=transcript_text,
                tct_text=to_tct(segments, total_dur),
                segments=segments,
                raw_transcript=raw.raw_text,
                model_used=raw.model_used or "transcription",
                credits_used=_TRANSCRIBE_CREDITS,
            )
        )
