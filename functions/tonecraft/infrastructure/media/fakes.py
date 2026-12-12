"""In-memory media fetch (tests)."""

from __future__ import annotations

from ...domain.entities.audio import AudioMetadata
from ...domain.entities.media import FetchedMedia, GeneratedImage, GeneratedVideo
from ...domain.ports import (
    AssemblySpec,
    AudioProbePort,
    MediaAssemblyPort,
    MediaFetchPort,
    MediaProbePort,
    VideoFrameExtractorPort,
)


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


class FakeMediaProbe(MediaProbePort):
    def __init__(self, *, available: bool = True) -> None:
        self._available = available

    def ffmpeg_available(self) -> bool:
        return self._available


class FakeMediaAssembler(MediaAssemblyPort):
    def __init__(self, *, fail: bool = False) -> None:
        self._fail = fail
        self.last_spec: AssemblySpec | None = None

    def assemble(self, spec: AssemblySpec) -> GeneratedVideo:
        self.last_spec = spec
        if self._fail:
            raise RuntimeError("ffmpeg assembly failed")
        return GeneratedVideo(
            data=b"\x00\x00\x00\x18ftypmp42-fake-master",
            mime_type="video/mp4",
            model="ffmpeg",
        )


class FakeVideoFrameExtractor(VideoFrameExtractorPort):
    def __init__(self, *, fail: bool = False) -> None:
        self._fail = fail
        self.last_video: FetchedMedia | None = None

    def extract_last_frame(self, video: FetchedMedia) -> GeneratedImage:
        self.last_video = video
        if self._fail:
            raise RuntimeError("ffmpeg frame extraction failed")
        return GeneratedImage(
            data=b"\x89PNG\r\n\x1a\n-fake-last-frame",
            mime_type="image/png",
            model="ffmpeg-lastframe",
        )
