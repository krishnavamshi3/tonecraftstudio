"""Probes ffmpeg/ffprobe availability. Implements MediaProbePort.

Heavy assembly runs on a dedicated Cloud Run image with ffmpeg (ADR-0002); this
probe reports whether the binaries are reachable from the current runtime.
"""

from __future__ import annotations

import shutil

from ...domain.ports import MediaProbePort


class FfmpegMediaProbe(MediaProbePort):
    def ffmpeg_available(self) -> bool:
        return shutil.which("ffmpeg") is not None and shutil.which("ffprobe") is not None
