"""Character reference-image policy (server side).

Mirrors the client validator (`CharacterImagePolicy` in tonecraft_domain) and
`infra/firebase/storage.rules`. The image bytes are handed to the image/video
models verbatim, so only formats those models accept may be used as references.
"""

from __future__ import annotations

from .entities.media import FetchedMedia

ALLOWED_MIME_TYPES: frozenset[str] = frozenset({"image/png", "image/jpeg", "image/webp"})
MAX_BYTES = 5 * 1024 * 1024
MIN_SHORT_SIDE_PX = 512
MAX_LONG_SIDE_PX = 2048


def sniff_image_mime(data: bytes) -> str | None:
    """Detect png/jpeg/webp from magic bytes; None for anything else."""
    if data[:8] == b"\x89PNG\r\n\x1a\n":
        return "image/png"
    if data[:3] == b"\xff\xd8\xff":
        return "image/jpeg"
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "image/webp"
    return None


def usable_reference(media: FetchedMedia) -> FetchedMedia | None:
    """Return [media] with a trustworthy mime type, or None if the model can't
    take it (unsupported format such as GIF/HEIC/SVG, or over the size cap).

    The detected format wins over the stored content type (which can be wrong,
    e.g. a mislabeled upload); an undetectable payload is accepted only when it
    is declared as one of the allowed types.
    """
    if len(media.data) > MAX_BYTES:
        return None
    detected = sniff_image_mime(media.data)
    if detected is not None:
        if detected == media.mime_type:
            return media
        return FetchedMedia(data=media.data, mime_type=detected)
    if media.mime_type in ALLOWED_MIME_TYPES:
        return media
    return None
