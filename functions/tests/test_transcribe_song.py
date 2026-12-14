"""TranscribeSongUseCase: pure segment normalization + the end-to-end flow."""

from __future__ import annotations

from tonecraft.application.transcription.transcribe_song_use_case import (
    TranscribeSongRequest,
    TranscribeSongUseCase,
    format_transcript,
    normalize_segments,
    resolve_total_duration,
)
from tonecraft.domain.entities.authenticated_user import AuthenticatedUser
from tonecraft.domain.entities.transcript import RawSegment
from tonecraft.domain.failures import (
    NotFoundFailure,
    ProviderFailure,
    ValidationFailure,
)
from tonecraft.domain.result import Err, Ok
from tonecraft.infrastructure.ai.fakes.transcription_fake import FakeTranscription
from tonecraft.infrastructure.media.fakes import InMemoryMediaFetch
from tonecraft.infrastructure.persistence.fakes import InMemoryLedger

USER = AuthenticatedUser("uid-1", "creator@example.com", True)


# --- pure helpers -------------------------------------------------------------
def test_resolve_total_duration_defaults_and_floor():
    assert resolve_total_duration(0) == 32
    assert resolve_total_duration(-5) == 32
    assert resolve_total_duration(40) == 40
    assert resolve_total_duration(3) == 6  # floored to 6


def test_normalize_empty_yields_single_verse_spanning_total():
    segs = normalize_segments([], 30, "la la la")
    assert len(segs) == 1
    assert segs[0].start_sec == 0
    assert segs[0].end_sec == 30
    assert segs[0].section == "Verse"
    assert segs[0].text == "la la la"


def test_normalize_is_contiguous_and_ends_at_total():
    raw = [
        RawSegment(start_sec=0, end_sec=5, section="Opening Music", text=""),
        RawSegment(start_sec=5, end_sec=18, section="Verse", text="twinkle star"),
        RawSegment(start_sec=18, end_sec=40, section="Chorus", text="how I wonder"),
    ]
    segs = normalize_segments(raw, 30, "")
    # contiguous, non-overlapping
    for prev, nxt in zip(segs, segs[1:], strict=False):
        assert nxt.start_sec == prev.end_sec
    assert segs[0].start_sec == 0
    assert segs[-1].end_sec == 30  # last clamped to total
    # every segment at least 3s and within bounds
    assert all(s.duration_sec >= 3 for s in segs)
    assert all(s.end_sec <= 30 for s in segs)


def test_normalize_drops_segments_starting_beyond_total():
    raw = [
        RawSegment(start_sec=0, end_sec=6, section="Verse", text="a"),
        RawSegment(start_sec=6, end_sec=50, section="Verse", text="b"),
        RawSegment(start_sec=50, end_sec=60, section="Outro", text="c"),
    ]
    segs = normalize_segments(raw, 10, "")
    assert segs[-1].end_sec == 10
    assert all(s.start_sec < 10 for s in segs)


def test_format_transcript_marks_instrumentals():
    segs = normalize_segments(
        [
            RawSegment(start_sec=0, end_sec=6, section="Opening Music", text=""),
            RawSegment(start_sec=6, end_sec=12, section="Verse", text="hello"),
        ],
        12,
        "",
    )
    text = format_transcript(segs)
    assert "(Instrumental)" in text
    assert "Verse: hello" in text
    assert text.startswith("[00:00 - 00:06]")


# --- use case -----------------------------------------------------------------
def _build(*, media_fail=False, transcribe_fail=False, segments=None, raw="hi"):
    media = InMemoryMediaFetch(fail=media_fail)
    transcription = FakeTranscription(
        raw_text=raw, segments=segments or [], fail=transcribe_fail
    )
    ledger = InMemoryLedger()
    return (
        TranscribeSongUseCase(media, transcription, ledger),
        media,
        transcription,
        ledger,
    )


def _req(url="https://cdn/song.mp3", duration=30.0):
    return TranscribeSongRequest(
        audio_url=url,
        mime_type="audio/mpeg",
        duration_sec=duration,
        title="Twinkle",
        project_id="proj_1",
    )


def test_blank_audio_url_is_validation_error():
    use_case, _, _, ledger = _build()
    result = use_case.execute(_req(url="  "), USER)
    assert isinstance(result, Err)
    assert isinstance(result.failure, ValidationFailure)
    assert ledger.entries == []


def test_missing_audio_is_not_found():
    use_case, _, _, ledger = _build(media_fail=True)
    result = use_case.execute(_req(), USER)
    assert isinstance(result, Err)
    assert isinstance(result.failure, NotFoundFailure)
    assert ledger.entries == []


def test_provider_failure_is_mapped_and_not_billed():
    use_case, _, _, ledger = _build(transcribe_fail=True)
    result = use_case.execute(_req(), USER)
    assert isinstance(result, Err)
    assert isinstance(result.failure, ProviderFailure)
    assert ledger.entries == []


def test_successful_transcription_bills_two_credits():
    segments = [
        RawSegment(start_sec=0, end_sec=15, section="Verse", text="twinkle"),
        RawSegment(start_sec=15, end_sec=30, section="Chorus", text="how I wonder"),
    ]
    use_case, media, transcription, ledger = _build(segments=segments, raw="twinkle")
    result = use_case.execute(_req(duration=30.0), USER)
    assert isinstance(result, Ok)
    out = result.value
    assert out.credits_used == 2
    assert len(out.segments) == 2
    assert out.segments[-1].end_sec == 30
    assert "Verse: twinkle" in out.transcript_text
    assert transcription.last_duration_hint == 30
    assert media.last_url == "https://cdn/song.mp3"
    assert len(ledger.entries) == 1
    entry = ledger.entries[0]
    assert entry.owner_id == "uid-1"
    assert entry.credits == 2
    assert entry.estimated_usd == 0.03  # 2 * 0.015


def test_rhyme_short_rejects_audio_outside_20_to_120s_before_billing():
    for duration in (12.0, 135.0):
        use_case, media, _, ledger = _build()
        req = TranscribeSongRequest(
            audio_url="https://cdn/song.mp3",
            mime_type="audio/mpeg",
            duration_sec=duration,
            project_type="rhyme_short",
        )
        result = use_case.execute(req, USER)
        assert isinstance(result, Err)
        assert "20-120" in result.failure.message
        assert media.last_url is None and ledger.entries == []


def test_rhyme_short_accepts_audio_inside_the_window():
    use_case, _, _, _ = _build()
    req = TranscribeSongRequest(
        audio_url="https://cdn/song.mp3",
        mime_type="audio/mpeg",
        duration_sec=45.0,
        project_type="rhyme_short",
    )
    assert isinstance(use_case.execute(req, USER), Ok)
