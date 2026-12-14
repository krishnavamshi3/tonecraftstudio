"""FFmpeg implementation of MediaAssemblyPort. Ported from the legacy
POST /api/projects/:id/assemble ffmpeg pipeline.

Pipeline: normalize each segment to the exact target WxH / fps / yuv420p (video
clips are stream-looped then trimmed, animatic stills are loop-held), slice the
matching audio window from the master track, concat both streams, then mux to
one MP4 — burning karaoke subtitles when an SRT is supplied, else stream-copying
the video. All I/O happens in a scratch dir that is removed on return.

Runs on the Cloud Run render image with ffmpeg (ADR-0002); not exercised in CI
(no ffmpeg binary), so it is covered via FakeMediaAssembler. The pure planning
that feeds it is fully unit-tested in AssembleVideoUseCase.
"""

from __future__ import annotations

import logging
import os
import subprocess  # noqa: S404 - ffmpeg is a trusted, fixed-arg local binary
import tempfile
from pathlib import Path

from ...domain.entities.media import GeneratedVideo
from ...domain.ports import AssemblySegment, AssemblySpec, MediaAssemblyPort
from .audio_mix import (
    MixVoice,
    apply_loudness_filter,
    base_audio_filter,
    build_mix_filter,
    measure_loudness_filter,
    parse_loudnorm_json,
)
from .video_join import build_join_graph, has_crossfade

_MODEL = "ffmpeg"
_log = logging.getLogger(__name__)


class FfmpegMediaAssembler(MediaAssemblyPort):  # pragma: no cover - needs ffmpeg
    def assemble(self, spec: AssemblySpec) -> GeneratedVideo:
        video = self._assemble_base(spec)
        return self._master_audio(spec, video)

    def _master_audio(self, spec: AssemblySpec, video: GeneratedVideo) -> GeneratedVideo:
        """Last, cheap pass: the finished video is stream-copied and only its audio
        is rebuilt — voice-overs on top, music + clip sound ducked under them — and
        then normalised to -14 LUFS (two passes: measure, then one straight gain)."""
        total = float(sum(seg.duration_sec for seg in spec.segments))
        voices = [
            MixVoice(v.start_sec, v.slot_sec, v.duration_sec) for v in spec.voiceovers
        ]
        graph = (
            build_mix_filter(voices, total_sec=total, has_music=spec.music is not None)
            or base_audio_filter()
        )
        with tempfile.TemporaryDirectory(prefix="tonecraft_mix_") as work:
            root = Path(work)
            base = root / "base.mp4"
            base.write_bytes(video.data)
            inputs = ["-i", str(base)]
            for i, vo in enumerate(spec.voiceovers, start=1):
                path = root / f"vo_{i}.bin"
                path.write_bytes(vo.media.data)
                inputs += ["-i", str(path)]
            if spec.music is not None:
                music = root / "music.bin"
                music.write_bytes(spec.music.data)
                inputs += ["-i", str(music)]

            measured = self._measure_loudness(inputs, graph)
            label = "[aout]"
            if measured is not None:
                graph = apply_loudness_filter(graph, measured)
                label = "[anorm]"
            out = root / "mastered.mp4"
            self._run(
                [
                    "ffmpeg", "-y", *inputs,
                    "-filter_complex", graph,
                    "-map", "0:v:0", "-map", label,
                    "-c:v", "copy", "-c:a", "aac", "-b:a", "192k",
                    "-movflags", "+faststart", str(out),
                ]
            )
            return GeneratedVideo(
                data=out.read_bytes(), mime_type="video/mp4", model=_MODEL
            )

    def _measure_loudness(self, inputs: list[str], graph: str) -> dict[str, float] | None:
        """loudnorm analysis pass; None (leave the audio alone) when it can't be
        measured, e.g. a silent track."""
        done = subprocess.run(  # noqa: S603, S607 - fixed arg vector, no shell
            [
                "ffmpeg", "-y", "-hide_banner", *inputs,
                "-filter_complex", measure_loudness_filter(graph),
                "-map", "[am]", "-f", "null", "-",
            ],
            capture_output=True,
            text=True,
            timeout=600,
            check=False,
        )
        if done.returncode != 0:
            _log.warning("loudness measure failed: %s", done.stderr[-600:])
            return None
        return parse_loudnorm_json(done.stderr)

    def _assemble_base(self, spec: AssemblySpec) -> GeneratedVideo:
        with tempfile.TemporaryDirectory(prefix="tonecraft_assemble_") as work:
            root = Path(work)
            audio_path = root / "master_audio.bin"
            if spec.audio is not None:
                audio_path.write_bytes(spec.audio.data)

            video_segments: list[Path] = []
            audio_segments: list[Path] = []
            vf = (
                f"scale={spec.target_width}:{spec.target_height}:"
                "force_original_aspect_ratio=increase,"
                f"crop={spec.target_width}:{spec.target_height},"
                f"fps={spec.fps},format=yuv420p"
            )

            if spec.audio is None:
                return self._assemble_clip_audio(spec, root, vf)

            for seg in spec.segments:
                seg_video = self._prepare_video(root, seg, vf)
                seg_audio = self._slice_audio(root, audio_path, seg)
                video_segments.append(seg_video)
                audio_segments.append(seg_audio)

            concat_video = self._join(root, spec, video_segments, with_audio=False)
            concat_audio = self._concat(root, "audio", audio_segments)

            out_path = root / "final_master.mp4"
            self._mux(spec, root, concat_video, concat_audio, out_path)
            return GeneratedVideo(
                data=out_path.read_bytes(), mime_type="video/mp4", model=_MODEL
            )

    def _assemble_clip_audio(
        self, spec: AssemblySpec, root: Path, vf: str
    ) -> GeneratedVideo:
        """Story flow: keep each clip's own generated speech/sound. Every
        segment is normalized to video + 44.1k stereo AAC (silence is padded in
        when a clip is short or has no audio track) so the concat is seamless."""
        parts: list[Path] = []
        for seg in spec.segments:
            src = root / f"src_{seg.index}.bin"
            src.write_bytes(seg.media.data)
            out = root / f"seg_av_{seg.index}.mp4"
            loop = ["-loop", "1"] if seg.is_still else ["-stream_loop", "-1"]
            has_audio = (not seg.is_still) and self._has_audio(src)
            args = ["ffmpeg", "-y", *loop, "-i", str(src)]
            if has_audio:
                args += ["-af", "apad", "-map", "0:v:0", "-map", "0:a:0"]
            else:
                args += [
                    "-f", "lavfi", "-i", "anullsrc=r=44100:cl=stereo",
                    "-map", "0:v:0", "-map", "1:a:0",
                ]
            args += [
                "-t", str(seg.duration_sec), "-vf", vf,
                "-c:v", "libx264", "-preset", "veryfast", "-crf", "20",
                "-c:a", "aac", "-ar", "44100", "-ac", "2", "-b:a", "192k",
                str(out),
            ]
            self._run(args)
            parts.append(out)

        joined = self._join(root, spec, parts, with_audio=True)
        out_path = root / "final_master.mp4"
        args = ["ffmpeg", "-y", "-i", str(joined)]
        if spec.srt:
            srt_path = root / "subtitles.srt"
            srt_path.write_text(spec.srt, encoding="utf-8")
            escaped = str(srt_path).replace("\\", "/").replace(":", "\\:")
            style = (
                "FontName=DejaVu Sans,"
                f"FontSize={spec.subtitle_font_size},"
                "PrimaryColour=&H00FFFFFF,OutlineColour=&H00000000,"
                f"BorderStyle=1,Outline=2,Shadow=1,Alignment=2,"
                f"MarginV={spec.subtitle_margin_v}"
            )
            args += [
                "-vf", f"subtitles='{escaped}':force_style='{style}'",
                "-c:v", "libx264", "-preset", "veryfast", "-crf", "20",
            ]
        else:
            args += ["-c:v", "copy"]
        args += ["-c:a", "copy", "-movflags", "+faststart", str(out_path)]
        self._run(args)
        return GeneratedVideo(
            data=out_path.read_bytes(), mime_type="video/mp4", model=_MODEL
        )

    @staticmethod
    def _has_audio(path: Path) -> bool:
        probe = subprocess.run(  # noqa: S603, S607 - fixed arg vector, no shell
            [
                "ffprobe", "-v", "error", "-select_streams", "a",
                "-show_entries", "stream=index", "-of", "csv=p=0", str(path),
            ],
            capture_output=True,
            timeout=60,
            check=False,
        )
        return bool(probe.stdout.strip())

    def _prepare_video(
        self, root: Path, seg: AssemblySegment, vf: str
    ) -> Path:
        src = root / f"src_{seg.index}.bin"
        src.write_bytes(seg.media.data)
        out = root / f"seg_v_{seg.index}.mp4"
        if seg.is_still:
            args = [
                "ffmpeg", "-y", "-loop", "1", "-i", str(src),
                "-t", str(seg.duration_sec), "-vf", vf, "-an",
                "-c:v", "libx264", "-preset", "ultrafast", "-crf", "23", str(out),
            ]
        else:
            args = [
                "ffmpeg", "-y", "-stream_loop", "-1", "-i", str(src),
                "-t", str(seg.duration_sec), "-vf", vf, "-an",
                "-c:v", "libx264", "-preset", "veryfast", "-crf", "20", str(out),
            ]
        self._run(args)
        return out

    def _slice_audio(
        self, root: Path, audio_path: Path, seg: AssemblySegment
    ) -> Path:
        out = root / f"seg_a_{seg.index}.aac"
        self._run(
            [
                "ffmpeg", "-y",
                "-ss", str(seg.audio_start_sec),
                "-t", str(seg.duration_sec),
                "-i", str(audio_path),
                "-vn", "-c:a", "aac", "-ar", "44100", "-ac", "2", "-b:a", "192k",
                str(out),
            ]
        )
        return out

    def _join(
        self, root: Path, spec: AssemblySpec, parts: list[Path], *, with_audio: bool
    ) -> Path:
        """Join the prepared segments: a plain stream-copy concat when every join
        is hard, otherwise one re-encode through the crossfade graph."""
        fades = [seg.crossfade_in_sec for seg in spec.segments]
        if not has_crossfade(fades):
            return self._concat(root, "video", parts)
        out = root / "joined.mp4"
        args = ["ffmpeg", "-y"]
        for p in parts:
            args += ["-i", str(p)]
        graph = build_join_graph(
            [seg.duration_sec for seg in spec.segments],
            fades,
            with_audio=with_audio,
            fps=spec.fps,
        )
        args += ["-filter_complex", graph, "-map", "[vout]"]
        if with_audio:
            args += ["-map", "[aout]", "-c:a", "aac", "-ar", "44100", "-ac", "2", "-b:a", "192k"]
        else:
            args += ["-an"]
        args += ["-c:v", "libx264", "-preset", "veryfast", "-crf", "20", str(out)]
        self._run(args)
        return out

    def _concat(self, root: Path, kind: str, segments: list[Path]) -> Path:
        list_path = root / f"{kind}_list.txt"
        list_path.write_text(
            "\n".join(f"file '{p}'" for p in segments), encoding="utf-8"
        )
        ext = "mp4" if kind == "video" else "m4a"
        out = root / f"concat_{kind}.{ext}"
        self._run(
            [
                "ffmpeg", "-y", "-f", "concat", "-safe", "0",
                "-i", str(list_path), "-c", "copy", str(out),
            ]
        )
        return out

    def _mux(
        self,
        spec: AssemblySpec,
        root: Path,
        concat_video: Path,
        concat_audio: Path,
        out_path: Path,
    ) -> None:
        total = sum(seg.duration_sec for seg in spec.segments)
        args = ["ffmpeg", "-y", "-i", str(concat_video), "-i", str(concat_audio)]
        if spec.srt:
            srt_path = root / "subtitles.srt"
            srt_path.write_text(spec.srt, encoding="utf-8")
            escaped = str(srt_path).replace("\\", "/").replace(":", "\\:")
            style = (
                "FontName=DejaVu Sans,"
                f"FontSize={spec.subtitle_font_size},"
                "PrimaryColour=&H00FFFFFF,OutlineColour=&H00000000,"
                f"BorderStyle=1,Outline=2,Shadow=1,Alignment=2,"
                f"MarginV={spec.subtitle_margin_v}"
            )
            args += [
                "-vf", f"subtitles='{escaped}':force_style='{style}'",
                "-c:v", "libx264", "-preset", "veryfast", "-crf", "20",
            ]
        else:
            args += ["-c:v", "copy"]
        # The video is the timeline. Rather than `-shortest` (which would cut the
        # video if the audio ran out first), pad the audio with silence and stop
        # at exactly the video's length.
        args += [
            "-af", "apad", "-c:a", "aac", "-b:a", "192k",
            "-map", "0:v:0", "-map", "1:a:0",
            "-t", str(total), "-movflags", "+faststart", str(out_path),
        ]
        self._run(args)

    @staticmethod
    def _run(args: list[str]) -> None:
        try:
            subprocess.run(  # noqa: S603 - fixed arg vector, no shell
                args,
                check=True,
                capture_output=True,
                timeout=600,
                env={**os.environ, "AV_LOG_FORCE_NOCOLOR": "1"},
            )
        except subprocess.CalledProcessError as exc:
            # Say why ffmpeg failed (its stderr tail), not just "exit status 1".
            tail = (exc.stderr or b"").decode("utf-8", "replace")[-2000:]
            _log.error("ffmpeg failed (%s): %s", args[1:4], tail)
            raise RuntimeError(f"ffmpeg exited {exc.returncode}: {tail}") from exc
