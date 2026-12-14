"""Generate a song from lyrics via Lyria, store it, and bill credits.
Ported from legacy POST /api/projects/:id/generate-song."""

from __future__ import annotations

from dataclasses import dataclass

from ...domain.entities.audio import StoredAudioResult
from ...domain.entities.authenticated_user import AuthenticatedUser
from ...domain.entities.ledger import LedgerEntry
from ...domain.failures import ProviderFailure, ValidationFailure
from ...domain.ports import (
    AudioProbePort,
    AudioStoragePort,
    LedgerPort,
    MusicGenerationPort,
    MusicGenerationRequest,
)
from ...domain.result import Err, Ok, Result
from ...domain.shorts import is_shorts, shorts_duration_message
from ...infrastructure.ai.models import select_lyria_model, usd_for_credits
from ..credits.budget_guard import BudgetGuard
from ..ratelimit.rate_limit_guard import RateLimitGuard

_FULL_TRACK = "full_track"


@dataclass(frozen=True)
class GenerateSongRequest:
    lyrics: str
    song_length: str = "clip"  # 'clip' | 'full_track'
    style: str = ""
    project_id: str | None = None
    project_title: str | None = None
    project_type: str | None = None


def build_song_prompt(lyrics: str, style: str) -> str:
    style_line = style.strip() or "cheerful toddler nursery rhyme, warm and gentle"
    return (
        f"Compose and perform a joyful children's song in this style: {style_line}.\n"
        f"Sing these exact lyrics clearly and in order:\n{lyrics.strip()}"
    )


class GenerateSongUseCase:
    def __init__(
        self,
        music: MusicGenerationPort,
        storage: AudioStoragePort,
        probe: AudioProbePort,
        ledger: LedgerPort,
        budget: BudgetGuard | None = None,
        rate_limiter: RateLimitGuard | None = None,
    ) -> None:
        self._music = music
        self._storage = storage
        self._probe = probe
        self._ledger = ledger
        self._budget = budget
        self._rate_limiter = rate_limiter

    def execute(
        self, request: GenerateSongRequest, user: AuthenticatedUser
    ) -> Result[StoredAudioResult]:
        if not request.lyrics.strip():
            return Err(
                ValidationFailure("Provide song lyrics first before generating a song.")
            )

        full_track = request.song_length == _FULL_TRACK
        shorts = is_shorts(request.project_type)
        if shorts and full_track:
            return Err(
                ValidationFailure(
                    "A YouTube Short must run 20-120 seconds; "
                    "use the 30s clip, not a full track."
                )
            )
        selection = select_lyria_model(full_track)

        if self._budget is not None:
            denied = self._budget.check(
                owner_id=user.uid,
                project_id=request.project_id,
                planned_credits=selection.credits,
            )
            if denied is not None:
                return Err(denied)

        if self._rate_limiter is not None:
            denied = self._rate_limiter.check_and_reserve(
                owner_id=user.uid, model=selection.model_id
            )
            if denied is not None:
                return Err(denied)

        try:
            audio = self._music.generate(
                MusicGenerationRequest(
                    lyrics=build_song_prompt(request.lyrics, request.style),
                    model=selection.model_id,
                    style=request.style,
                )
            )
        except Exception:  # noqa: BLE001 - map provider error to domain failure
            return Err(
                ProviderFailure(
                    "Lyria returned no audio. Try simplifying the lyrics or style."
                )
            )

        duration = _duration_of(audio, self._probe)
        if shorts and duration > 0:
            # Reject before storing or billing a clip the Short cannot use.
            reason = shorts_duration_message(duration, "song")
            if reason:
                return Err(ValidationFailure(reason))

        url = self._storage.save_audio(audio.data, audio.mime_type, prefix="lyria")

        self._ledger.append(
            LedgerEntry(
                owner_id=user.uid,
                project_id=request.project_id or "project",
                project_title=request.project_title or "ToneCraft Project",
                action=(
                    f"Generated Song from Lyrics "
                    f"({'Full Track' if full_track else '30s Clip'}, {round(duration)}s)"
                ),
                model=selection.model_id,
                credits=selection.credits,
                estimated_usd=usd_for_credits(selection.credits),
            )
        )

        return Ok(
            StoredAudioResult(
                url=url,
                mime_type=audio.mime_type,
                duration_sec=duration,
                model_used=selection.model_id,
                credits_used=selection.credits,
            )
        )


def _duration_of(audio, probe: AudioProbePort) -> float:  # type: ignore[no-untyped-def]
    if audio.duration_sec:
        return float(audio.duration_sec)
    try:
        return probe.probe(audio.data, audio.mime_type).duration_sec
    except Exception:  # noqa: BLE001 - duration is best-effort
        return 0.0
