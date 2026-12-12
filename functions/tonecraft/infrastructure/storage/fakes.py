"""In-memory image storage (tests)."""

from __future__ import annotations

from ...domain.ports import AudioStoragePort, ImageStoragePort, VideoStoragePort


class InMemoryImageStorage(ImageStoragePort):
    def __init__(self) -> None:
        self.saved: list[tuple[bytes, str]] = []

    def save_image(self, data: bytes, mime_type: str, *, prefix: str) -> str:
        self.saved.append((data, mime_type))
        ext = "png" if "png" in mime_type else "jpg"
        return f"/studio-files/{prefix}_{len(self.saved)}.{ext}"


class InMemoryAudioStorage(AudioStoragePort):
    def __init__(self) -> None:
        self.saved: list[tuple[bytes, str]] = []

    def save_audio(self, data: bytes, mime_type: str, *, prefix: str) -> str:
        self.saved.append((data, mime_type))
        ext = "wav" if "wav" in mime_type else "mp3"
        return f"/studio-files/{prefix}_{len(self.saved)}.{ext}"


class InMemoryVideoStorage(VideoStoragePort):
    def __init__(self) -> None:
        self.saved: list[tuple[bytes, str]] = []

    def save_video(self, data: bytes, mime_type: str, *, prefix: str) -> str:
        self.saved.append((data, mime_type))
        return f"/studio-files/outputs/{prefix}_{len(self.saved)}.mp4"
