"""Cloud Storage implementation of ImageStoragePort (lazy Firebase import)."""

from __future__ import annotations

import os
import secrets
import time

from ...domain.ports import ImageStoragePort


class GcsImageStorage(ImageStoragePort):
    def __init__(self, bucket_name: str | None = None) -> None:
        self._bucket_name = bucket_name or os.environ.get("STORAGE_BUCKET")

    def save_image(self, data: bytes, mime_type: str, *, prefix: str) -> str:
        from firebase_admin import storage  # lazy

        ext = "png" if "png" in mime_type else "webp" if "webp" in mime_type else "jpg"
        name = f"characters/{prefix}_{int(time.time())}_{secrets.token_hex(3)}.{ext}"
        bucket = storage.bucket(self._bucket_name)
        blob = bucket.blob(name)
        blob.upload_from_string(data, content_type=mime_type)
        blob.make_public()
        return str(blob.public_url)
