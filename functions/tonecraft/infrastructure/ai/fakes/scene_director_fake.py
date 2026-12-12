"""Fake scene director (tests; no network, no key)."""

from __future__ import annotations

from ....domain.entities.scene import RawScene, RawSceneRecommendation
from ....domain.ports import SceneDirectorPort, SceneDirectorRequest


class FakeSceneDirector(SceneDirectorPort):
    def __init__(
        self,
        recommendation: RawSceneRecommendation | None = None,
        *,
        fail: bool = False,
    ) -> None:
        self._recommendation = recommendation
        self._fail = fail
        self.last_request: SceneDirectorRequest | None = None

    def recommend(self, request: SceneDirectorRequest) -> RawSceneRecommendation:
        self.last_request = request
        if self._fail:
            raise RuntimeError("director unavailable")
        if self._recommendation is not None:
            return self._recommendation
        return RawSceneRecommendation(
            world_bible="A cozy felt world.",
            character_continuity="Luna: starry owl girl.",
            story_arc_summary="Luna sings the stars to sleep.",
            scenes=[
                RawScene(
                    title="Opening",
                    start_sec=0,
                    end_sec=8,
                    lyrics="Twinkle twinkle",
                    section_type="Intro",
                    character_ids=["char_luna"],
                    visual_prompt="Luna on a hill.",
                    camera_motion="Slow push in.",
                ),
                RawScene(
                    title="Chorus",
                    start_sec=8,
                    end_sec=16,
                    lyrics="How I wonder",
                    section_type="Chorus",
                    character_ids=["char_luna"],
                    singing_character_id="char_luna",
                    lip_sync_intensity="full_singing",
                    visual_prompt="Luna looks up.",
                    camera_motion="Gentle orbit.",
                    is_recommended_short=True,
                    short_reason="Catchy hook.",
                ),
            ],
        )
