"""ffprobe-based AudioProbePort. Writes bytes to a temp file and parses
`ffprobe -show_format -show_streams`. Requires ffprobe on PATH (Cloud Run /
container image); unavailable in the default Functions runtime — deferred live."""

from __future__ import annotations

import json
import subprocess  # noqa: S404 - trusted ffprobe invocation, no shell
import tempfile

from ...domain.entities.audio import AudioMetadata
from ...domain.ports import AudioProbePort

_EXT = {
    "audio/mpeg": ".mp3",
    "audio/wav": ".wav",
    "audio/mp4": ".m4a",
    "audio/ogg": ".ogg",
    "audio/webm": ".webm",
}


class FfprobeAudioAdapter(AudioProbePort):
    def probe(self, data: bytes, mime_type: str) -> AudioMetadata:
        suffix = _EXT.get(mime_type, ".bin")
        with tempfile.NamedTemporaryFile(suffix=suffix) as tmp:
            tmp.write(data)
            tmp.flush()
            raw = subprocess.run(  # noqa: S603 - fixed args, no shell
                [
                    "ffprobe",
                    "-v",
                    "quiet",
                    "-print_format",
                    "json",
                    "-show_format",
                    "-show_streams",
                    tmp.name,
                ],
                capture_output=True,
                text=True,
                check=True,
                timeout=30,
            )
        parsed = json.loads(raw.stdout or "{}")
        fmt = parsed.get("format", {}) if isinstance(parsed, dict) else {}
        streams = parsed.get("streams", []) if isinstance(parsed, dict) else []

        duration = float(fmt.get("duration") or 0.0)
        sample_rate: int | None = None
        channels: int | None = None
        for stream in streams:
            if isinstance(stream, dict) and stream.get("codec_type") == "audio":
                if stream.get("sample_rate"):
                    sample_rate = int(stream["sample_rate"])
                if stream.get("channels") is not None:
                    channels = int(stream["channels"])
                break

        return AudioMetadata(
            duration_sec=duration,
            mime_type=mime_type,
            sample_rate=sample_rate,
            channels=channels,
        )
