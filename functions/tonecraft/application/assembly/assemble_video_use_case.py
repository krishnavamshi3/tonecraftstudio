"""Assemble a project's approved scene clips + master audio into one finished
MP4 (16:9 YouTube long or 9:16 Shorts), with optional burned-in karaoke
subtitles. Ported from legacy POST /api/projects/:id/assemble.

The ffmpeg pipeline itself lives in the MediaAssemblyPort adapter (runs on the
Cloud Run render image); this use case does the pure planning — scene selection
for Shorts, chorus-reuse source mapping, per-scene duration, the subtitle
timeline, output naming + mode label — and the orchestration (fetch media, call
the assembler, store the result).

Assembly adds no extra credits (the ffmpeg reframe + animatic paths are free),
so it writes no ledger entry — matching the legacy behavior."""

from __future__ import annotations

import math
from dataclasses import dataclass
from datetime import UTC, datetime

from ...domain.entities.authenticated_user import AuthenticatedUser
from ...domain.entities.media import FetchedMedia
from ...domain.failures import ProviderFailure, ValidationFailure
from ...domain.ports import (
    AssemblySegment,
    AssemblySpec,
    AssemblyVoiceover,
    MediaAssemblyPort,
    MediaFetchPort,
    MediaProbePort,
    VideoStoragePort,
)
from ...domain.result import Err, Ok, Result
from ...domain.transitions import CROSSFADE_SEC

_NATIVE_FULL = "native_full"


@dataclass(frozen=True)
class AssemblyCharacter:
    id: str
    reference_image_url: str = ""


@dataclass(frozen=True)
class AssemblyScene:
    id: str
    index: int
    start_sec: int
    end_sec: int
    duration_sec: int = 0
    lyrics: str = ""
    title: str = ""
    include_in_short: bool = False
    reuse_source_scene_id: str | None = None
    clip_16x9_url: str | None = None
    clip_9x16_url: str | None = None
    final_frame_url: str | None = None
    draft_frame_url: str | None = None
    singing_character_id: str | None = None
    character_ids: tuple[str, ...] = ()
    # The clip continues the previous scene's clip natively (one unbroken motion).
    extend_previous_scene: bool = False


@dataclass(frozen=True)
class AssemblyVoiceoverInput:
    """A scene's generated voice-over to lay on the timeline (by scene id)."""

    scene_id: str
    url: str
    duration_sec: float = 0.0  # real audio length; 0 = unknown (no speed-up)


@dataclass(frozen=True)
class AssembleRequest:
    project_id: str
    audio_url: str
    aspect_ratio: str  # '16:9' | '9:16'
    scenes: tuple[AssemblyScene, ...]
    characters: tuple[AssemblyCharacter, ...] = ()
    burn_subtitles: bool = False
    upscale_1080p: bool = False
    allow_animatic_fallback: bool = False
    shorts_mode: str = "reframe_highlights"
    project_title: str = "Nursery Rhyme Project"
    # Story flow: each clip already carries its generated speech, so there is no
    # master track — keep the clips' own audio instead.
    use_clip_audio: bool = False
    # Optional extras mixed over the video's own audio: each scene's voice-over
    # (the music and the clips' sound duck while it speaks) and a music bed.
    voiceovers: tuple[AssemblyVoiceoverInput, ...] = ()
    music_url: str = ""


@dataclass(frozen=True)
class AssemblyResult:
    aspect_ratio: str
    mode: str
    url: str
    filename: str
    duration_sec: int
    scene_count: int
    is_animatic_preview: bool
    rendered_at: str

    def to_contract(self) -> dict[str, object]:
        return {
            "output": {
                "format": self.aspect_ratio,
                "mode": self.mode,
                "url": self.url,
                "filename": self.filename,
                "durationSec": self.duration_sec,
                "sceneCount": self.scene_count,
                "renderedAt": self.rendered_at,
                "isAnimaticPreview": self.is_animatic_preview,
            }
        }


# --- Pure planning helpers ----------------------------------------------------
def format_srt_time(sec: float) -> str:
    safe = max(0.0, sec)
    h = int(safe // 3600)
    m = int((safe % 3600) // 60)
    s = int(safe % 60)
    ms = round((safe - math.floor(safe)) * 1000)
    return f"{h:02d}:{m:02d}:{s:02d},{ms:03d}"


def segment_duration(scene: AssemblyScene) -> int:
    span = scene.end_sec - scene.start_sec
    best = span if span > 0 else (scene.duration_sec or 8)
    return max(1, int(round(best)))


def select_target_scenes(request: AssembleRequest) -> list[AssemblyScene]:
    """9:16 Shorts take only highlight scenes (unless native_full renders the
    whole timeline vertically); 16:9 always takes every scene, in order."""
    if request.aspect_ratio == "9:16" and request.shorts_mode != _NATIVE_FULL:
        return [s for s in request.scenes if s.include_in_short]
    return list(request.scenes)


def target_dimensions(request: AssembleRequest) -> tuple[int, int]:
    if request.aspect_ratio == "9:16":
        return 1080, 1920
    if request.upscale_1080p:
        return 1920, 1080
    return 1280, 720


def build_srt(scenes: list[AssemblyScene]) -> str:
    blocks: list[str] = []
    cursor = 0.0
    for idx, scene in enumerate(scenes):
        dur = segment_duration(scene)
        start, end = cursor, cursor + dur
        cursor = end
        text = " ".join((scene.lyrics or scene.title).split()).strip()
        blocks.append(
            f"{idx + 1}\n{format_srt_time(start)} --> {format_srt_time(end)}\n{text}\n"
        )
    return "\n".join(blocks)


def crossfade_before(previous: AssemblyScene | None, scene: AssemblyScene) -> float:
    """Seconds of dissolve into [scene] from [previous] (0 = hard join).

    No dissolve for the first shot, or when the scene continues the immediately
    preceding scene's clip (no seam to hide). Every other shot change gets a
    short dissolve; it never lasts more than half the incoming scene."""
    if previous is None:
        return 0.0
    if scene.extend_previous_scene and previous.index == scene.index - 1:
        return 0.0
    return min(CROSSFADE_SEC, segment_duration(scene) / 2)


def scene_starts(scenes: list[AssemblyScene]) -> dict[str, float]:
    """Where each selected scene begins in the final video (they play back to
    back, so a scene starts when the previous ones' segments end)."""
    starts: dict[str, float] = {}
    cursor = 0.0
    for scene in scenes:
        starts[scene.id] = cursor
        cursor += segment_duration(scene)
    return starts


def mode_label(aspect_ratio: str, shorts_mode: str, *, is_animatic: bool) -> str:
    if is_animatic:
        return "Synced Storyboard Animatic (0 Credits)"
    if aspect_ratio == "9:16":
        if shorts_mode == "reframe_highlights":
            return "FFmpeg Smart 9:16 Highlight Reframe (0 Extra Credits)"
        return "Native 9:16 AI Shorts Master"
    return "16:9 YouTube Long Master"


def output_prefix(project_id: str, aspect_ratio: str, *, is_animatic: bool) -> str:
    ratio_tag = "youtube_shorts_9x16" if aspect_ratio == "9:16" else "youtube_long_16x9"
    mode_tag = "animatic" if is_animatic else "master"
    pid = project_id or "project"
    return f"{pid}_{ratio_tag}_{mode_tag}"


class AssembleVideoUseCase:
    def __init__(
        self,
        probe: MediaProbePort,
        media_fetch: MediaFetchPort,
        assembler: MediaAssemblyPort,
        storage: VideoStoragePort,
    ) -> None:
        self._probe = probe
        self._media = media_fetch
        self._assembler = assembler
        self._storage = storage

    def execute(
        self, request: AssembleRequest, user: AuthenticatedUser
    ) -> Result[AssemblyResult]:
        if not request.use_clip_audio and not request.audio_url.strip():
            return Err(
                ValidationFailure("Project audio file is required for assembly.")
            )
        if not self._probe.ffmpeg_available():
            return Err(
                ValidationFailure(
                    "Video assembly needs ffmpeg, which runs on the Cloud Run "
                    "render image (not the Functions runtime). Export is deferred "
                    "until that image is deployed.",
                    code="ffmpeg_unavailable",
                )
            )

        target_scenes = select_target_scenes(request)
        if not target_scenes:
            return Err(
                ValidationFailure(
                    "Select at least one highlight scene for 9:16 YouTube Shorts "
                    "before exporting."
                    if request.aspect_ratio == "9:16"
                    else "No scenes found in timeline."
                )
            )

        scene_by_id = {s.id: s for s in request.scenes}
        segments: list[AssemblySegment] = []
        is_animatic = False

        for position, scene in enumerate(target_scenes):
            source = (
                scene_by_id.get(scene.reuse_source_scene_id, scene)
                if scene.reuse_source_scene_id
                else scene
            )
            dur = segment_duration(scene)
            clip_url = self._pick_clip(source, request.aspect_ratio)

            if clip_url:
                media = self._fetch(clip_url)
                if media is None:
                    return Err(
                        ProviderFailure(
                            f"Scene {scene.index}'s video clip could not be read."
                        )
                    )
                still = False
            elif request.allow_animatic_fallback:
                image_url = self._animatic_image(source, scene, request, position)
                if not image_url:
                    return Err(
                        ValidationFailure(
                            f"Scene {scene.index} has no clip or starting frame to "
                            "animate — generate a frame first."
                        )
                    )
                media = self._fetch(image_url)
                if media is None:
                    return Err(
                        ProviderFailure(
                            f"Scene {scene.index}'s starting frame could not be read."
                        )
                    )
                still = True
                is_animatic = True
            else:
                return Err(
                    ValidationFailure(
                        f"Scene {scene.index} does not have a generated AI video clip "
                        "yet. Generate all scenes first, or enable the synced animatic "
                        "preview (0 credits)."
                    )
                )

            segments.append(
                AssemblySegment(
                    index=scene.index,
                    media=media,
                    is_still=still,
                    duration_sec=dur,
                    audio_start_sec=max(0, scene.start_sec),
                    crossfade_in_sec=crossfade_before(
                        target_scenes[position - 1] if position else None, scene
                    ),
                )
            )

        audio: FetchedMedia | None = None
        if not request.use_clip_audio:
            audio = self._fetch(request.audio_url)
            if audio is None:
                return Err(ValidationFailure("Master audio file could not be read."))
        if request.use_clip_audio and is_animatic:
            return Err(
                ValidationFailure(
                    "Animatic stills have no speech audio — generate every scene's "
                    "video clip first."
                )
            )

        placed = self._place_voiceovers(request, target_scenes)
        if isinstance(placed, Err):
            return Err(placed.failure)
        music: FetchedMedia | None = None
        if request.music_url.strip():
            music = self._fetch(request.music_url)
            if music is None:
                return Err(ProviderFailure("The background music could not be read."))

        width, height = target_dimensions(request)
        srt = build_srt(target_scenes) if request.burn_subtitles else None
        tall = request.aspect_ratio == "9:16"

        try:
            master = self._assembler.assemble(
                AssemblySpec(
                    segments=tuple(segments),
                    audio=audio,
                    target_width=width,
                    target_height=height,
                    srt=srt,
                    subtitle_font_size=20 if tall else 22,
                    subtitle_margin_v=120 if tall else 42,
                    voiceovers=placed.value,
                    music=music,
                )
            )
        except Exception:  # noqa: BLE001 - map assembler error to domain failure
            return Err(ProviderFailure("Video assembly failed during rendering."))

        prefix = output_prefix(
            request.project_id, request.aspect_ratio, is_animatic=is_animatic
        )
        url = self._storage.save_video(master.data, master.mime_type, prefix=prefix)
        total_duration = sum(seg.duration_sec for seg in segments)

        return Ok(
            AssemblyResult(
                aspect_ratio=request.aspect_ratio,
                mode=mode_label(
                    request.aspect_ratio,
                    request.shorts_mode,
                    is_animatic=is_animatic,
                ),
                url=url,
                filename=url.rsplit("/", 1)[-1],
                duration_sec=total_duration,
                scene_count=len(segments),
                is_animatic_preview=is_animatic,
                rendered_at=datetime.now(UTC).isoformat(),
            )
        )

    def _place_voiceovers(
        self, request: AssembleRequest, target_scenes: list[AssemblyScene]
    ) -> Result[tuple[AssemblyVoiceover, ...]]:
        """Fetch each voice-over and put it at its scene's start, fitted to the
        scene's length. Voice-overs for scenes that aren't in this cut (e.g. a
        Shorts highlight selection) are simply left out."""
        if not request.voiceovers:
            return Ok(())
        starts = scene_starts(target_scenes)
        by_id = {s.id: s for s in target_scenes}
        placed: list[AssemblyVoiceover] = []
        for vo in request.voiceovers:
            scene = by_id.get(vo.scene_id)
            if scene is None:
                continue
            media = self._fetch(vo.url)
            if media is None:
                return Err(
                    ProviderFailure(
                        f"Scene {scene.index}'s voice-over could not be read."
                    )
                )
            slot = float(segment_duration(scene))
            placed.append(
                AssemblyVoiceover(
                    media=media,
                    start_sec=starts[scene.id],
                    slot_sec=slot,
                    duration_sec=vo.duration_sec if vo.duration_sec > 0 else slot,
                )
            )
        return Ok(tuple(placed))

    @staticmethod
    def _pick_clip(scene: AssemblyScene, aspect_ratio: str) -> str | None:
        """9:16 prefers a native tall clip, else smart-crops the wide clip; 16:9
        uses the wide clip only."""
        if aspect_ratio == "9:16":
            return scene.clip_9x16_url or scene.clip_16x9_url or None
        return scene.clip_16x9_url or None

    def _animatic_image(
        self,
        source: AssemblyScene,
        scene: AssemblyScene,
        request: AssembleRequest,
        position: int,
    ) -> str | None:
        if source.final_frame_url:
            return source.final_frame_url
        if source.draft_frame_url:
            return source.draft_frame_url
        lead_id = scene.singing_character_id or (
            scene.character_ids[0] if scene.character_ids else None
        )
        for ch in request.characters:
            if ch.id == lead_id and ch.reference_image_url:
                return ch.reference_image_url
        return None

    def _fetch(self, url: str) -> FetchedMedia | None:
        try:
            return self._media.fetch(url)
        except Exception:  # noqa: BLE001 - a missing asset is a handled failure
            return None
