"""In-memory media fetch (tests)."""

from __future__ import annotations

from ...domain.entities.audio import AudioMetadata
from ...domain.entities.media import FetchedMedia
from ...domain.ports import AudioProbePort, MediaFetchPort


class InMemoryMediaFetch(MediaFetchPort):
    def __init__(
        self,
        *,
        data: bytes = b"fake-audio-bytes",
        mime_type: str = "audio/mpeg",
        fail: bool = False,
    ) -> None:
        self._data = data
        self._mime_type = mime_type
        self._fail = fail
        self.last_url: str | None = None

    def fetch(self, url: str) -> FetchedMedia:
        self.last_url = url
        if self._fail:
            raise FileNotFoundError(url)
        return FetchedMedia(data=self._data, mime_type=self._mime_type)


class FakeAudioProbe(AudioProbePort):
    def __init__(
        self,
        *,
        metadata: AudioMetadata | None = None,
        fail: bool = False,
    ) -> None:
        self._metadata = metadata or AudioMetadata(
            duration_sec=42.0, mime_type="audio/mpeg", sample_rate=44100, channels=2
        )
        self._fail = fail

    def probe(self, data: bytes, mime_type: str) -> AudioMetadata:
        if self._fail:
            raise RuntimeError("ffprobe unavailable")
        return self._metadata
