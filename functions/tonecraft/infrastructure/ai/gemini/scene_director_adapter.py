"""Gemini scene-timeline director (SceneDirectorPort). Structured JSON output
mapped to domain RawScene/RawSceneRecommendation — no SDK type escapes.
Ported from legacy /recommend-scenes."""

from __future__ import annotations

import base64
import json

from ....domain.entities.scene import RawScene, RawSceneRecommendation
from ....domain.ports import SceneDirectorPort, SceneDirectorRequest
from .client import GeminiClient

_SCENE_SCHEMA = {
    "type": "OBJECT",
    "properties": {
        "worldBible": {"type": "STRING"},
        "characterContinuity": {"type": "STRING"},
        "storyArcSummary": {"type": "STRING"},
        "scenes": {
            "type": "ARRAY",
            "items": {
                "type": "OBJECT",
                "properties": {
                    "title": {"type": "STRING"},
                    "startSec": {"type": "INTEGER"},
                    "endSec": {"type": "INTEGER"},
                    "lyrics": {"type": "STRING"},
                    "sectionType": {"type": "STRING"},
                    "characterIds": {"type": "ARRAY", "items": {"type": "STRING"}},
                    "singingCharacterId": {"type": "STRING"},
                    "lipSyncIntensity": {"type": "STRING"},
                    "visualPrompt": {"type": "STRING"},
                    "cameraMotion": {"type": "STRING"},
                    "extendPreviousScene": {"type": "BOOLEAN"},
                    "isRecommendedShort": {"type": "BOOLEAN"},
                    "shortReason": {"type": "STRING"},
                    "reuseSourceSceneIndex": {"type": "INTEGER"},
                    "locationTag": {"type": "STRING"},
                },
                "required": [
                    "title",
                    "startSec",
                    "endSec",
                    "lyrics",
                    "sectionType",
                    "visualPrompt",
                    "cameraMotion",
                ],
            },
        },
    },
    "required": [
        "worldBible",
        "characterContinuity",
        "storyArcSummary",
        "scenes",
    ],
}


def _clean_json(text: str) -> str:
    out = text.strip()
    for fence in ("```json", "```"):
        if out.startswith(fence):
            out = out[len(fence) :].strip()
    if out.endswith("```"):
        out = out[:-3].strip()
    return out or "{}"


def _num(value: object) -> float:
    return value if isinstance(value, (int, float)) else 0.0


def _to_raw_scene(item: dict[str, object]) -> RawScene:
    character_ids = item.get("characterIds")
    return RawScene(
        title=str(item.get("title") or ""),
        start_sec=_num(item.get("startSec")),
        end_sec=_num(item.get("endSec")),
        lyrics=str(item.get("lyrics") or ""),
        section_type=str(item.get("sectionType") or ""),
        character_ids=[str(c) for c in character_ids]
        if isinstance(character_ids, list)
        else [],
        singing_character_id=str(item.get("singingCharacterId") or ""),
        lip_sync_intensity=str(item.get("lipSyncIntensity") or ""),
        visual_prompt=str(item.get("visualPrompt") or ""),
        camera_motion=str(item.get("cameraMotion") or ""),
        extend_previous_scene=bool(item.get("extendPreviousScene") or False),
        is_recommended_short=bool(item.get("isRecommendedShort") or False),
        short_reason=str(item.get("shortReason") or ""),
        reuse_source_scene_index=int(_num(item.get("reuseSourceSceneIndex"))),
        location_tag=str(item.get("locationTag") or ""),
    )


class GeminiSceneDirectorAdapter(SceneDirectorPort):
    def __init__(self, client: GeminiClient) -> None:
        self._client = client

    def recommend(self, request: SceneDirectorRequest) -> RawSceneRecommendation:
        sdk = self._client.sdk()

        if request.audio is not None:
            audio_part = {
                "inlineData": {
                    "mimeType": request.audio.mime_type,
                    "data": base64.b64encode(request.audio.data).decode("ascii"),
                }
            }
            contents: object = {"parts": [audio_part, {"text": request.prompt}]}
        else:
            contents = request.prompt

        resp = sdk.models.generate_content(  # type: ignore[attr-defined]
            model=request.model,
            contents=contents,
            config={
                "maxOutputTokens": 16384,
                "responseMimeType": "application/json",
                "responseSchema": _SCENE_SCHEMA,
            },
        )

        parsed = json.loads(_clean_json(getattr(resp, "text", None) or "{}"))
        raw_scenes = parsed.get("scenes")
        scenes = (
            [_to_raw_scene(s) for s in raw_scenes if isinstance(s, dict)]
            if isinstance(raw_scenes, list)
            else []
        )
        return RawSceneRecommendation(
            world_bible=str(parsed.get("worldBible") or ""),
            character_continuity=str(parsed.get("characterContinuity") or ""),
            story_arc_summary=str(parsed.get("storyArcSummary") or ""),
            scenes=scenes,
        )
