"""Generate a story voice-over via TTS, store it, and bill credits.
Ported from legacy POST /api/projects/:id/generate-voiceover."""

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
    VoiceoverPort,
    VoiceoverRequest,
)
from ...domain.result import Err, Ok, Result
from ...infrastructure.ai.models import (
    normalize_voice,
    select_tts_model,
    usd_for_credits,
)
from ..credits.budget_guard import BudgetGuard
from .generate_song_use_case import _duration_of


@dataclass(frozen=True)
class GenerateVoiceoverRequest:
    script_text: str
    voice_name: str = "Kore"
    multi_speaker: bool = False
    project_id: str | None = None
    project_title: str | None = None


class GenerateVoiceoverUseCase:
    def __init__(
        self,
        voiceover: VoiceoverPort,
        storage: AudioStoragePort,
        probe: AudioProbePort,
        ledger: LedgerPort,
        budget: BudgetGuard | None = None,
    ) -> None:
        self._voiceover = voiceover
        self._storage = storage
        self._probe = probe
        self._ledger = ledger
        self._budget = budget

    def execute(
        self, request: GenerateVoiceoverRequest, user: AuthenticatedUser
    ) -> Result[StoredAudioResult]:
        if not request.script_text.strip():
            return Err(
                ValidationFailure(
                    "Provide a story script first before generating a voice-over."
                )
            )

        selection = select_tts_model(request.multi_speaker)
        voice = normalize_voice(request.voice_name)

        if self._budget is not None:
            denied = self._budget.check(
                owner_id=user.uid,
                project_id=request.project_id,
                planned_credits=selection.credits,
            )
            if denied is not None:
                return Err(denied)

        try:
            audio = self._voiceover.synthesize(
                VoiceoverRequest(
                    text=request.script_text.strip(),
                    model=selection.model_id,
                    voice=voice,
                )
            )
        except Exception:  # noqa: BLE001 - map provider error to domain failure
            return Err(
                ProviderFailure(
                    "Voice-over TTS returned no audio. Check the script and retry."
                )
            )

        url = self._storage.save_audio(audio.data, audio.mime_type, prefix="voiceover")
        duration = _duration_of(audio, self._probe)

        label = "Multi-Speaker" if request.multi_speaker else voice
        self._ledger.append(
            LedgerEntry(
                owner_id=user.uid,
                project_id=request.project_id or "project",
                project_title=request.project_title or "ToneCraft Project",
                action=f"Generated Story Voice-Over ({label}, {round(duration)}s)",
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
