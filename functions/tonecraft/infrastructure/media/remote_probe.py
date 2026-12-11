"""MediaProbePort for the remote-assembly path.

When ``ASSEMBLY_SERVICE_URL`` is set, ffmpeg runs on the Cloud Run render image
(ADR-0002), not in the Functions runtime, so the local ``shutil.which("ffmpeg")``
check (``FfmpegMediaProbe``) would wrongly report assembly as unavailable. This
probe reports available because the render pipeline lives behind the service;
a render that still fails surfaces as a ``ProviderFailure`` from the assembler,
not as a pre-flight "ffmpeg missing" validation error.
"""

from __future__ import annotations

from ...domain.ports import MediaProbePort


class RemoteMediaProbe(MediaProbePort):
    def ffmpeg_available(self) -> bool:
        return True
