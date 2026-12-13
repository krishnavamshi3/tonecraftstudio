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

import os
import subprocess  # noqa: S404 - ffmpeg is a trusted, fixed-arg local binary
import tempfile
from pathlib import Path

from ...domain.entities.media import GeneratedVideo
from ...domain.ports import AssemblySegment, AssemblySpec, MediaAssemblyPort
from .audio_mix import MixVoice, build_mix_filter

_MODEL = "ffmpeg"


class FfmpegMediaAssembler(MediaAssemblyPort):  # pragma: no cover - needs ffmpeg
    def assemble(self, spec: AssemblySpec) -> GeneratedVideo:
        video = self._assemble_base(spec)
        if not spec.voiceovers and spec.music is None:
            return video
        return self._mix_extras(spec, video)

    def _mix_extras(self, spec: AssemblySpec, video: GeneratedVideo) -> GeneratedVideo:
        """Second, cheap pass: the finished video is stream-copied and only its
        audio is re-mixed (voice-overs on top, music + clip sound ducked)."""
        total = float(sum(seg.duration_sec for seg in spec.segments))
        voices = [
            MixVoice(v.start_sec, v.slot_sec, v.duration_sec) for v in spec.voiceovers
        ]
        graph = build_mix_filter(
            voices, total_sec=total, has_music=spec.music is not None
        )
        if graph is None:
            return video
        with tempfile.TemporaryDirectory(prefix="tonecraft_mix_") as work:
            root = Path(work)
            base = root / "base.mp4"
            base.write_bytes(video.data)
            args = ["ffmpeg", "-y", "-i", str(base)]
            for i, vo in enumerate(spec.voiceovers, start=1):
                path = root / f"vo_{i}.bin"
                path.write_bytes(vo.media.data)
                args += ["-i", str(path)]
            if spec.music is not None:
                music = root / "music.bin"
                music.write_bytes(spec.music.data)
                args += ["-i", str(music)]
            out = root / "mixed.mp4"
            args += [
                "-filter_complex", graph,
                "-map", "0:v:0", "-map", "[aout]",
                "-c:v", "copy", "-c:a", "aac", "-b:a", "192k",
                "-movflags", "+faststart", str(out),
            ]
            self._run(args)
            return GeneratedVideo(
                data=out.read_bytes(), mime_type="video/mp4", model=_MODEL
            )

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

            concat_video = self._concat(root, "video", video_segments)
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

        joined = self._concat(root, "video", parts)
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
        args += [
            "-c:a", "aac", "-b:a", "192k",
            "-map", "0:v:0", "-map", "1:a:0",
            "-shortest", "-movflags", "+faststart", str(out_path),
        ]
        self._run(args)

    @staticmethod
    def _run(args: list[str]) -> None:
        subprocess.run(  # noqa: S603 - fixed arg vector, no shell
            args,
            check=True,
            capture_output=True,
            timeout=600,
            env={**os.environ, "AV_LOG_FORCE_NOCOLOR": "1"},
        )
