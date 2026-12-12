"""RemoteMediaAssembler: posts a serialized AssemblySpec to the configured
service endpoint and maps the response to a GeneratedVideo, raising on non-200.
Uses an injected transport so no live server is needed.

Also checks the use-case path: with RemoteMediaProbe (ffmpeg lives remotely)
AssembleVideoUseCase proceeds instead of short-circuiting on ffmpeg_unavailable.
"""

from __future__ import annotations

import json
from collections.abc import Mapping

import pytest

from tonecraft.application.assembly.assemble_video_use_case import (
    AssembleRequest,
    AssembleVideoUseCase,
    AssemblyScene,
)
from tonecraft.domain.entities.authenticated_user import AuthenticatedUser
from tonecraft.domain.ports import AssemblySegment, AssemblySpec
from tonecraft.domain.result import Ok
from tonecraft.infrastructure.media.assembly_wire import payload_to_spec
from tonecraft.infrastructure.media.fakes import InMemoryMediaFetch
from tonecraft.infrastructure.media.remote_assembler import RemoteMediaAssembler
from tonecraft.infrastructure.media.remote_probe import RemoteMediaProbe
from tonecraft.infrastructure.storage.fakes import InMemoryVideoStorage


class _RecordingTransport:
    """Captures the request and returns a canned response."""

    def __init__(self, *, status: int = 200, content: bytes = b"MP4BYTES") -> None:
        self._status = status
        self._content = content
        self.url: str | None = None
        self.headers: Mapping[str, str] | None = None
        self.sent_spec: AssemblySpec | None = None

    def __call__(
        self, url: str, body: bytes, headers: Mapping[str, str], timeout: float
    ) -> tuple[int, bytes, str]:
        self.url = url
        self.headers = headers
        self.sent_spec = payload_to_spec(json.loads(body.decode("utf-8")))
        return self._status, self._content, "video/mp4"


def _spec() -> AssemblySpec:
    from tonecraft.domain.entities.media import FetchedMedia

    return AssemblySpec(
        segments=(
            AssemblySegment(
                index=1,
                media=FetchedMedia(data=b"clip", mime_type="video/mp4"),
                is_still=False,
                duration_sec=8,
                audio_start_sec=0,
            ),
        ),
        audio=FetchedMedia(data=b"song", mime_type="audio/mpeg"),
        target_width=1280,
        target_height=720,
    )


def test_posts_spec_to_assemble_endpoint_and_returns_video():
    transport = _RecordingTransport(content=b"RENDERED-MP4")
    assembler = RemoteMediaAssembler(
        "https://render-xyz.run.app/", transport=transport
    )

    spec = _spec()
    video = assembler.assemble(spec)

    assert transport.url == "https://render-xyz.run.app/assemble"
    assert transport.headers is not None
    assert transport.headers["Accept"] == "video/mp4"
    # The spec survived the wire exactly.
    assert transport.sent_spec == spec
    assert video.data == b"RENDERED-MP4"
    assert video.mime_type == "video/mp4"
    assert video.model == "ffmpeg-cloudrun"


def test_non_200_raises():
    transport = _RecordingTransport(status=500, content=b"boom")
    assembler = RemoteMediaAssembler("https://render.run.app", transport=transport)
    with pytest.raises(RuntimeError, match="HTTP 500"):
        assembler.assemble(_spec())


def test_token_provider_sets_authorization_header():
    transport = _RecordingTransport()
    assembler = RemoteMediaAssembler(
        "https://render.run.app",
        transport=transport,
        token_provider=lambda audience: f"id-token-for-{audience}",
    )
    assembler.assemble(_spec())
    assert transport.headers is not None
    assert (
        transport.headers["Authorization"]
        == "Bearer id-token-for-https://render.run.app"
    )


def test_use_case_proceeds_with_remote_probe():
    """RemoteMediaProbe reports ffmpeg available (it lives on Cloud Run), so the
    use case renders through the remote assembler instead of the deferral error."""
    transport = _RecordingTransport(content=b"REMOTE-MASTER")
    use_case = AssembleVideoUseCase(
        RemoteMediaProbe(),
        InMemoryMediaFetch(data=b"clip-bytes", mime_type="video/mp4"),
        RemoteMediaAssembler("https://render.run.app", transport=transport),
        InMemoryVideoStorage(),
    )
    request = AssembleRequest(
        project_id="proj_1",
        audio_url="https://store/song.mp3",
        aspect_ratio="16:9",
        scenes=(
            AssemblyScene(id="s1", index=1, start_sec=0, end_sec=8, clip_16x9_url="c.mp4"),
        ),
    )
    result = use_case.execute(request, AuthenticatedUser("uid", "c@example.com", True))
    assert isinstance(result, Ok)
    assert transport.sent_spec is not None
    assert result.value.scene_count == 1
