"""Generate the project's background-music bed (instrumental, loopable) with Lyria.

One track per project. The creator edits a short *prompt* (the app drafts an
engaging one from the concept and scene moods); this use case turns it into an
instrumental Lyria request, stores the audio, bills the credits, and attaches the
result to the project on the *server* so a closed app can't lose it.

Same safety net as clips and voice-overs: an identical, already-made prompt is
returned for 0 credits; a second request while one runs gets a 409; a failure
releases the claim.
"""

from __future__ import annotations

import logging
from dataclasses import dataclass

from ...domain.entities.audio import StoredAudioResult
from ...domain.entities.authenticated_user import AuthenticatedUser
from ...domain.entities.ledger import LedgerEntry
from ...domain.entities.scene_media import ClaimOutcome
from ...domain.failures import (
    ConflictFailure,
    PermissionFailure,
    ProviderFailure,
    ValidationFailure,
)
from ...domain.ports import (
    AudioProbePort,
    AudioStoragePort,
    LedgerPort,
    MusicGenerationPort,
    MusicGenerationRequest,
    ScenePersistencePort,
)
from ...domain.result import Err, Ok, Result
from ...infrastructure.ai.models import select_lyria_model, usd_for_credits
from ..credits.budget_guard import BudgetGuard
from ..ratelimit.rate_limit_guard import RateLimitGuard

_log = logging.getLogger(__name__)

MAX_PROMPT_CHARS = 1000

# Always appended: this is a *bed* under a voice-over, so it must carry no vocals
# (they'd fight the narration), stay steady (so it can loop and be ducked), and
# hook the viewer immediately.
_BED_RULES = (
    "Instrumental only: no vocals, no singing, no spoken words. "
    "Open with a catchy melodic hook in the first two seconds, then build steadily "
    "with a clear rhythm and an uplifting, engaging feel. Keep the middle range "
    "uncluttered so a narrator can speak over it. Even dynamics, no long silences, "
    "and a clean ending so it can loop."
)


@dataclass(frozen=True)
class BackgroundMusicRequest:
    project_id: str
    prompt: str
    project_title: str | None = None
    force: bool = False


@dataclass(frozen=True)
class BackgroundMusicResult:
    audio: StoredAudioResult
    already_ready: bool = False

    def to_contract(self) -> dict[str, object]:
        out = self.audio.to_contract()
        out["alreadyReady"] = self.already_ready
        return out


def canonical_prompt(prompt: str) -> str:
    """Whitespace-normalised prompt a track is made from (and compared against)."""
    return " ".join(prompt.split())


def build_music_prompt(prompt: str) -> str:
    return f"{canonical_prompt(prompt)}\n\n{_BED_RULES}"


class GenerateBackgroundMusicUseCase:
    def __init__(
        self,
        music: MusicGenerationPort,
        storage: AudioStoragePort,
        probe: AudioProbePort,
        ledger: LedgerPort,
        scenes: ScenePersistencePort,
        budget: BudgetGuard | None = None,
        rate_limiter: RateLimitGuard | None = None,
    ) -> None:
        self._music = music
        self._storage = storage
        self._probe = probe
        self._ledger = ledger
        self._scenes = scenes
        self._budget = budget
        self._rate_limiter = rate_limiter

    def execute(
        self, request: BackgroundMusicRequest, user: AuthenticatedUser
    ) -> Result[BackgroundMusicResult]:
        if not request.project_id:
            return Err(ValidationFailure("projectId is required."))
        prompt = canonical_prompt(request.prompt)
        if not prompt:
            return Err(ValidationFailure("Describe the music first."))
        if len(prompt) > MAX_PROMPT_CHARS:
            return Err(
                ValidationFailure(
                    f"Keep the music prompt under {MAX_PROMPT_CHARS} characters."
                )
            )

        claim = self._scenes.claim_music(
            user.uid, request.project_id, prompt=prompt, force=request.force
        )
        if claim.outcome in (ClaimOutcome.FORBIDDEN, ClaimOutcome.NOT_FOUND):
            return Err(PermissionFailure("This project belongs to another account."))
        if claim.outcome is ClaimOutcome.IN_PROGRESS:
            return Err(
                ConflictFailure(
                    "The music is already being generated — wait for it to finish."
                )
            )
        if claim.outcome is ClaimOutcome.ALREADY_READY and claim.existing:
            return Ok(
                BackgroundMusicResult(
                    StoredAudioResult(
                        url=claim.existing.url,
                        mime_type="audio/mpeg",
                        duration_sec=claim.existing.duration_sec,
                        model_used="",
                        credits_used=0,
                    ),
                    already_ready=True,
                )
            )

        failure = self._generate(request, prompt, user)
        if isinstance(failure, Err):
            self._safely(
                lambda: self._scenes.fail_music(
                    user.uid, request.project_id, message=failure.failure.message
                )
            )
            return Err(failure.failure)
        audio = failure.value
        self._safely(
            lambda: self._scenes.save_music(
                user.uid,
                request.project_id,
                url=audio.url,
                duration_sec=audio.duration_sec,
                text=prompt,
            )
        )
        return Ok(BackgroundMusicResult(audio))

    def _generate(
        self, request: BackgroundMusicRequest, prompt: str, user: AuthenticatedUser
    ) -> Result[StoredAudioResult]:
        selection = select_lyria_model(False)  # the 30 s clip; the mixer loops it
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
                    lyrics=build_music_prompt(prompt),
                    model=selection.model_id,
                    style="instrumental background music",
                )
            )
        except Exception:  # noqa: BLE001 - map provider error to domain failure
            _log.exception("background music generation failed")
            return Err(
                ProviderFailure(
                    "Lyria returned no music. Try describing the mood differently."
                )
            )

        duration = float(audio.duration_sec or 0.0)
        if not duration:
            try:
                duration = self._probe.probe(audio.data, audio.mime_type).duration_sec
            except Exception:  # noqa: BLE001 - duration is best-effort
                duration = 0.0

        url = self._storage.save_audio(audio.data, audio.mime_type, prefix="music")
        self._ledger.append(
            LedgerEntry(
                owner_id=user.uid,
                project_id=request.project_id,
                project_title=request.project_title or "ToneCraft Project",
                action=f"Generated Background Music ({round(duration)}s)",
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

    @staticmethod
    def _safely(action: object) -> None:
        try:
            action()  # type: ignore[operator]
        except Exception:  # noqa: BLE001 - never fail a billed generation on bookkeeping
            _log.exception("background music persistence step failed")
