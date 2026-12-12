import pytest

from tonecraft.infrastructure.config.env_config import fake_ai_enabled


def test_off_by_default(monkeypatch):
    monkeypatch.delenv("USE_FAKE_AI", raising=False)
    assert fake_ai_enabled() is False


def test_on_in_emulator(monkeypatch):
    monkeypatch.setenv("USE_FAKE_AI", "true")
    monkeypatch.setenv("FUNCTIONS_EMULATOR", "true")
    assert fake_ai_enabled() is True


def test_refused_outside_emulator(monkeypatch):
    monkeypatch.setenv("USE_FAKE_AI", "true")
    monkeypatch.delenv("FUNCTIONS_EMULATOR", raising=False)
    with pytest.raises(RuntimeError):
        fake_ai_enabled()
