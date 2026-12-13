"""The video model is only served on the v1beta API surface (live 404 otherwise)."""

import inspect

from tonecraft.infrastructure.ai.gemini import video_adapter


def test_video_adapter_requests_v1beta():
    src = inspect.getsource(video_adapter.GeminiOmniVideoAdapter.generate)
    assert 'sdk(api_version="v1beta")' in src
