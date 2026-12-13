from tonecraft.domain.character_images import MAX_BYTES, sniff_image_mime, usable_reference
from tonecraft.domain.entities.media import FetchedMedia

PNG = b"\x89PNG\r\n\x1a\n" + b"0" * 8
JPG = b"\xff\xd8\xff\xe0" + b"0" * 8
WEBP = b"RIFF\x00\x00\x00\x00WEBP" + b"0" * 4
GIF = b"GIF89a" + b"0" * 8


def test_sniff_detects_supported_formats_only():
    assert sniff_image_mime(PNG) == "image/png"
    assert sniff_image_mime(JPG) == "image/jpeg"
    assert sniff_image_mime(WEBP) == "image/webp"
    assert sniff_image_mime(GIF) is None


def test_mislabeled_mime_is_corrected_from_bytes():
    out = usable_reference(FetchedMedia(data=JPG, mime_type="image/png"))
    assert out is not None and out.mime_type == "image/jpeg"


def test_unsupported_formats_are_dropped():
    assert usable_reference(FetchedMedia(data=GIF, mime_type="image/gif")) is None
    assert usable_reference(FetchedMedia(data=b"x", mime_type="application/octet-stream")) is None


def test_oversized_is_dropped():
    big = PNG + b"0" * MAX_BYTES
    assert usable_reference(FetchedMedia(data=big, mime_type="image/png")) is None


def test_undetectable_bytes_accepted_when_declared_allowed():
    assert usable_reference(FetchedMedia(data=b"img", mime_type="image/png")) is not None
