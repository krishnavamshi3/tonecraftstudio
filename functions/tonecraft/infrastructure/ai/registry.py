"""Provider registry/factory — the mechanism that makes models swappable.

A capability (e.g. "image") maps provider name -> adapter factory. The container
registers providers; use cases ask the registry for a PORT by provider+model.
Adding a provider = register a factory here (+ adapter + catalog), nothing else.
See docs/AI_MODEL_ADAPTERS.md.
"""

from __future__ import annotations

from collections.abc import Callable
from typing import Any


class AiProviderRegistry:
    def __init__(self) -> None:
        # capability -> provider name -> factory(config) -> port instance
        self._factories: dict[str, dict[str, Callable[[dict[str, Any]], Any]]] = {}

    def register(
        self,
        capability: str,
        provider: str,
        factory: Callable[[dict[str, Any]], Any],
    ) -> None:
        self._factories.setdefault(capability, {})[provider] = factory

    def resolve(self, capability: str, provider: str, config: dict[str, Any] | None = None) -> Any:
        try:
            factory = self._factories[capability][provider]
        except KeyError as exc:
            raise KeyError(
                f"No adapter registered for capability={capability!r} provider={provider!r}"
            ) from exc
        return factory(config or {})
