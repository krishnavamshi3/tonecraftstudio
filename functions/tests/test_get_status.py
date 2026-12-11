"""Unit tests for the status slice — use case + handler — using fakes.
No Firebase, no network, no keys."""

from __future__ import annotations

from tonecraft.application.status.get_status_use_case import GetStatusUseCase
from tonecraft.container import Container
from tonecraft.domain.entities.studio_status import StudioModels
from tonecraft.domain.ports import MediaProbePort, StudioConfigPort
from tonecraft.domain.result import Ok
from tonecraft.infrastructure.ai.models import default_models
from tonecraft.interface.status_handler import handle_status


class _FakeConfig(StudioConfigPort):
    def __init__(self, *, configured: bool) -> None:
        self._configured = configured

    def is_gemini_configured(self) -> bool:
        return self._configured

    def active_models(self) -> StudioModels:
        return default_models()


class _FakeProbe(MediaProbePort):
    def __init__(self, *, available: bool) -> None:
        self._available = available

    def ffmpeg_available(self) -> bool:
        return self._available


def test_use_case_builds_status_from_ports() -> None:
    use_case = GetStatusUseCase(
        _FakeConfig(configured=True), _FakeProbe(available=False)
    )
    result = use_case.execute()

    assert isinstance(result, Ok)
    status = result.value
    assert status.gemini_configured is True
    assert status.ffmpeg_available is False
    assert status.is_operational is True
    assert status.models.video == "gemini-omni-flash-preview"


def test_status_contract_shape_matches_api() -> None:
    use_case = GetStatusUseCase(
        _FakeConfig(configured=False), _FakeProbe(available=True)
    )
    contract = use_case.execute().value.to_contract()  # type: ignore[union-attr]

    assert set(contract.keys()) == {"geminiConfigured", "ffmpegAvailable", "models"}
    assert set(contract["models"].keys()) == {  # type: ignore[union-attr]
        "agent",
        "transcription",
        "planner",
        "draftImage",
        "image",
        "video",
    }
    assert contract["geminiConfigured"] is False


def test_handler_returns_200_and_payload() -> None:
    # The real Container reads env/ffmpeg; we only assert the handler envelope here.
    code, payload = handle_status(Container())
    assert code == 200
    assert "geminiConfigured" in payload
    assert "models" in payload


def test_registry_is_available_for_future_providers() -> None:
    container = Container()
    container.registry.register("image", "fake", lambda cfg: "adapter")
    assert container.registry.resolve("image", "fake") == "adapter"
