"""Fake Project Director Agent (tests; no network, no key)."""

from __future__ import annotations

from ....domain.entities.scene import RawDirectorResult
from ....domain.ports import SceneRedirectorPort, SceneRedirectRequest


class FakeSceneRedirector(SceneRedirectorPort):
    def __init__(
        self,
        result: RawDirectorResult | None = None,
        *,
        fail: bool = False,
    ) -> None:
        self._result = result
        self._fail = fail
        self.last_request: SceneRedirectRequest | None = None

    def direct(self, request: SceneRedirectRequest) -> RawDirectorResult:
        self.last_request = request
        if self._fail:
            raise RuntimeError("director unavailable")
        if self._result is not None:
            return self._result
        return RawDirectorResult(
            agent_notes="Tightened the cast and continuity.",
            world_bible="A cozy felt world, lit warm.",
            character_continuity="Luna: starry owl girl, teal cloak.",
            story_arc_summary="Luna sings the stars to sleep.",
            scene_continuity_log="S1 opening; S2 chorus.",
            scenes=[],
        )
