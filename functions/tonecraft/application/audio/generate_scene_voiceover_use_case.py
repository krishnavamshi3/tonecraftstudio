"""Generate one scene's voice-over: who says what, each in their own voice.

The creator writes (or drafts) the scene's voice-over as ``Speaker: line`` rows.
This use case validates every speaker against the scene's cast (+ Narrator),
gives each a distinct voice, calls TTS once for the whole scene (multi-speaker
when 2+ speakers, so the order and timing of the exchange stay natural), and
attaches the audio to the scene on the *server* — so a closed app can't lose it.

Same safety net as clips: an identical, already-voiced script is returned for 0
credits; a second request while one runs gets a 409; a failure releases the
claim and never leaves a half-written scene.
"""

from __future__ import annotations

import logging
from dataclasses import dataclass

from ...domain.entities.authenticated_user import AuthenticatedUser
from ...domain.entities.scene_media import ClaimOutcome
from ...domain.entities.voiceover import (
    SpeechLine,
    VoiceoverScriptError,
    assign_voices,
    parse_voiceover_script,
    resolve_speakers,
    speakers_in_order,
)
from ...domain.failures import (
    ConflictFailure,
    PermissionFailure,
    ValidationFailure,
)
from ...domain.narration import parse_narration_mode, speaker_problem
from ...domain.ports import ScenePersistencePort
from ...domain.result import Err, Ok, Result
from .generate_voiceover_use_case import (
    GenerateVoiceoverRequest,
    GenerateVoiceoverUseCase,
    VoiceoverTurnInput,
)

_log = logging.getLogger(__name__)

# Allow a little slack before telling the creator the line overruns the clip.
_FIT_SLACK_SEC = 0.5


@dataclass(frozen=True)
class SceneVoiceoverRequest:
    project_id: str
    scene_id: str
    script: str
    cast: tuple[str, ...] = ()  # names of the characters in this scene
    voices: tuple[tuple[str, str], ...] = ()  # requested (speaker, voice) pairs
    scene_duration_sec: int = 0
    mood: str | None = None  # default delivery when a line has no [style]
    project_title: str | None = None
    force: bool = False
    narration_mode: str = "mixed"


@dataclass(frozen=True)
class SceneVoiceoverResult:
    url: str
    mime_type: str
    duration_sec: float
    model_used: str
    credits_used: int
    voices: tuple[tuple[str, str], ...]
    fits_scene: bool
    already_ready: bool = False

    def to_contract(self) -> dict[str, object]:
        return {
            "audio": {
                "url": self.url,
                "mimeType": self.mime_type,
                "durationSec": round(self.duration_sec, 3),
            },
            "voices": {speaker: voice for speaker, voice in self.voices},
            "fitsScene": self.fits_scene,
            "alreadyReady": self.already_ready,
            "modelUsed": self.model_used,
            "creditsUsed": self.credits_used,
        }


def canonical_script(lines: list[SpeechLine]) -> str:
    """Normalised text a voice-over is made from (and compared against)."""
    return "\n".join(
        f"{ln.speaker} [{ln.style}]: {ln.text}" if ln.style else f"{ln.speaker}: {ln.text}"
        for ln in lines
    )


class GenerateSceneVoiceoverUseCase:
    def __init__(
        self,
        voiceover: GenerateVoiceoverUseCase,
        scenes: ScenePersistencePort,
    ) -> None:
        self._voiceover = voiceover
        self._scenes = scenes

    def execute(
        self, request: SceneVoiceoverRequest, user: AuthenticatedUser
    ) -> Result[SceneVoiceoverResult]:
        if not request.project_id or not request.scene_id:
            return Err(ValidationFailure("projectId and sceneId are required."))
        try:
            lines = resolve_speakers(
                parse_voiceover_script(request.script), list(request.cast)
            )
            speakers = speakers_in_order(lines)
            voices = assign_voices(speakers, dict(request.voices))
        except VoiceoverScriptError as exc:
            return Err(ValidationFailure(str(exc)))

        problem = speaker_problem(
            parse_narration_mode(request.narration_mode), speakers
        )
        if problem:
            return Err(ValidationFailure(problem))

        script = canonical_script(lines)
        claim = self._scenes.claim_voiceover(
            user.uid,
            request.project_id,
            request.scene_id,
            script=script,
            force=request.force,
        )
        if claim.outcome is ClaimOutcome.FORBIDDEN:
            return Err(PermissionFailure("This scene belongs to another account."))
        if claim.outcome is ClaimOutcome.IN_PROGRESS:
            return Err(
                ConflictFailure(
                    "This scene's voice-over is already being generated — wait for it."
                )
            )
        if claim.outcome is ClaimOutcome.ALREADY_READY and claim.existing:
            return Ok(
                SceneVoiceoverResult(
                    url=claim.existing.url,
                    mime_type="audio/mpeg",
                    duration_sec=claim.existing.duration_sec,
                    model_used="",
                    credits_used=0,
                    voices=tuple(voices),
                    fits_scene=self._fits(
                        claim.existing.duration_sec, request.scene_duration_sec
                    ),
                    already_ready=True,
                )
            )
        claimed = claim.outcome is ClaimOutcome.CLAIMED

        result = self._voiceover.execute(
            self._tts_request(request, lines, voices), user
        )
        if isinstance(result, Err):
            if claimed:
                self._safely(
                    lambda: self._scenes.fail_voiceover(
                        user.uid,
                        request.project_id,
                        request.scene_id,
                        message=result.failure.message,
                    )
                )
            return Err(result.failure)

        audio = result.value
        # Attach to the scene on the server; a persistence hiccup must not lose
        # the (already billed, already stored) audio — the client can still write it.
        if claimed:
            self._safely(
                lambda: self._scenes.save_voiceover(
                    user.uid,
                    request.project_id,
                    request.scene_id,
                    url=audio.url,
                    duration_sec=audio.duration_sec,
                    text=script,
                )
            )
        return Ok(
            SceneVoiceoverResult(
                url=audio.url,
                mime_type=audio.mime_type,
                duration_sec=audio.duration_sec,
                model_used=audio.model_used,
                credits_used=audio.credits_used,
                voices=tuple(voices),
                fits_scene=self._fits(audio.duration_sec, request.scene_duration_sec),
            )
        )

    @staticmethod
    def _fits(duration: float, scene_duration: int) -> bool:
        return scene_duration <= 0 or duration <= scene_duration + _FIT_SLACK_SEC

    @staticmethod
    def _tts_request(
        request: SceneVoiceoverRequest,
        lines: list[SpeechLine],
        voices: list[tuple[str, str]],
    ) -> GenerateVoiceoverRequest:
        mood = (request.mood or "").strip() or None
        common = {
            "project_id": request.project_id,
            "project_title": request.project_title,
        }
        if len(voices) >= 2:
            return GenerateVoiceoverRequest(
                script_text=canonical_script(lines),
                multi_speaker=True,
                turns=tuple(
                    VoiceoverTurnInput(
                        text=ln.text, speaker=ln.speaker, style=ln.style or mood
                    )
                    for ln in lines
                ),
                speaker_voices=tuple(voices),
                **common,  # type: ignore[arg-type]
            )
        style = next((ln.style for ln in lines if ln.style), None) or mood
        return GenerateVoiceoverRequest(
            script_text=" ".join(ln.text for ln in lines),
            voice_name=voices[0][1],
            style=style,
            **common,  # type: ignore[arg-type]
        )

    @staticmethod
    def _safely(action: object) -> None:
        try:
            action()  # type: ignore[operator]
        except Exception:  # noqa: BLE001 - never fail a billed generation on bookkeeping
            _log.exception("scene voice-over persistence step failed")
