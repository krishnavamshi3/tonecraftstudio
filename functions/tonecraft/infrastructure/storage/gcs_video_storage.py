"""Cloud Storage implementation of VideoStoragePort (lazy Firebase import)."""

from __future__ import annotations

import os
import secrets
import time

from ...domain.ports import VideoStoragePort


class GcsVideoStorage(VideoStoragePort):
    def __init__(self, bucket_name: str | None = None) -> None:
        self._bucket_name = bucket_name or os.environ.get("STORAGE_BUCKET")

    def save_video(self, data: bytes, mime_type: str, *, prefix: str) -> str:
        from firebase_admin import storage  # lazy

        name = f"outputs/{prefix}_{int(time.time())}_{secrets.token_hex(3)}.mp4"
        bucket = storage.bucket(self._bucket_name)
        blob = bucket.blob(name)
        blob.upload_from_string(data, content_type=mime_type or "video/mp4")
        blob.make_public()
        return str(blob.public_url)
