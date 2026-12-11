"""In-memory media fetch (tests)."""

from __future__ import annotations

from ...domain.entities.media import FetchedMedia
from ...domain.ports import MediaFetchPort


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
