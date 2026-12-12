"""Reads stored media back as bytes. Supports http(s) public URLs and gs://
paths (via the Firebase Admin SDK). Lazy imports keep tests SDK-free."""

from __future__ import annotations

import urllib.request

from ...domain.entities.media import FetchedMedia
from ...domain.ports import MediaFetchPort


class GcsMediaFetch(MediaFetchPort):
    def __init__(self, bucket_name: str | None = None) -> None:
        self._bucket_name = bucket_name

    def fetch(self, url: str) -> FetchedMedia:
        if url.startswith("gs://"):
            return self._fetch_gs(url)
        if url.startswith("http://") or url.startswith("https://"):
            with urllib.request.urlopen(url) as resp:  # noqa: S310 - trusted storage URL
                data = resp.read()
                mime = resp.headers.get_content_type() or "application/octet-stream"
            return FetchedMedia(data=data, mime_type=mime)
        # Treat anything else as a bucket-relative object path.
        return self._fetch_gs(url, relative=True)

    def _fetch_gs(self, url: str, *, relative: bool = False) -> FetchedMedia:
        from firebase_admin import storage  # lazy

        if relative:
            bucket_name, blob_name = self._bucket_name, url.lstrip("/")
        else:
            without_scheme = url[len("gs://") :]
            bucket_name, _, blob_name = without_scheme.partition("/")
        bucket = storage.bucket(bucket_name)
        blob = bucket.blob(blob_name)
        data = blob.download_as_bytes()
        mime = blob.content_type or "application/octet-stream"
        return FetchedMedia(data=data, mime_type=mime)
