"""Gemini Project Director Agent (SceneRedirectorPort). Structured JSON output
mapped to domain RawScenePatch/RawDirectorResult — no SDK type escapes.
Ported from legacy /agent-direct."""

from __future__ import annotations

import json

from ....domain.entities.scene import RawDirectorResult, RawScenePatch
from ....domain.ports import SceneRedirectorPort, SceneRedirectRequest
from .client import GeminiClient

_DIRECTOR_SCHEMA = {
    "type": "OBJECT",
    "properties": {
        "agentNotes": {"type": "STRING"},
        "memory": {
            "type": "OBJECT",
            "properties": {
                "worldBible": {"type": "STRING"},
                "characterContinuity": {"type": "STRING"},
                "storyArcSummary": {"type": "STRING"},
                "sceneContinuityLog": {"type": "STRING"},
            },
        },
        "scenes": {
            "type": "ARRAY",
            "items": {
                "type": "OBJECT",
                "properties": {
                    "sceneId": {"type": "STRING"},
                    "title": {"type": "STRING"},
                    "sectionType": {"type": "STRING"},
                    "characterIds": {"type": "ARRAY", "items": {"type": "STRING"}},
                    "singingCharacterId": {"type": "STRING"},
                    "lipSyncIntensity": {"type": "STRING"},
                    "extendPreviousScene": {"type": "BOOLEAN"},
                    "visualPrompt": {"type": "STRING"},
                    "cameraMotion": {"type": "STRING"},
                    "shortReason": {"type": "STRING"},
                    "locationTag": {"type": "STRING"},
                },
                "required": ["sceneId"],
            },
        },
    },
    "required": ["scenes"],
}


def _clean_json(text: str) -> str:
    out = text.strip()
    for fence in ("```json", "```"):
        if out.startswith(fence):
            out = out[len(fence) :].strip()
    if out.endswith("```"):
        out = out[:-3].strip()
    return out or "{}"


def _opt_str(item: dict[str, object], key: str) -> str | None:
    value = item.get(key)
    return str(value) if isinstance(value, str) else None


def _to_patch(item: dict[str, object]) -> RawScenePatch:
    character_ids = item.get("characterIds")
    extend = item.get("extendPreviousScene")
    return RawScenePatch(
        scene_id=str(item.get("sceneId") or ""),
        title=_opt_str(item, "title"),
        section_type=_opt_str(item, "sectionType"),
        character_ids=[str(c) for c in character_ids]
        if isinstance(character_ids, list)
        else None,
        singing_character_id=_opt_str(item, "singingCharacterId"),
        lip_sync_intensity=_opt_str(item, "lipSyncIntensity"),
        extend_previous_scene=extend if isinstance(extend, bool) else None,
        visual_prompt=_opt_str(item, "visualPrompt"),
        camera_motion=_opt_str(item, "cameraMotion"),
        short_reason=_opt_str(item, "shortReason"),
        location_tag=_opt_str(item, "locationTag"),
    )


class GeminiSceneRedirectorAdapter(SceneRedirectorPort):
    def __init__(self, client: GeminiClient) -> None:
        self._client = client

    def direct(self, request: SceneRedirectRequest) -> RawDirectorResult:
        sdk = self._client.sdk()
        resp = sdk.models.generate_content(  # type: ignore[attr-defined]
            model=request.model,
            contents=request.prompt,
            config={
                "maxOutputTokens": 16384,
                "responseMimeType": "application/json",
                "responseSchema": _DIRECTOR_SCHEMA,
            },
        )

        parsed = json.loads(_clean_json(getattr(resp, "text", None) or "{}"))
        raw_scenes = parsed.get("scenes")
        patches = (
            [_to_patch(s) for s in raw_scenes if isinstance(s, dict)]
            if isinstance(raw_scenes, list)
            else []
        )
        memory = parsed.get("memory")
        memory = memory if isinstance(memory, dict) else {}
        return RawDirectorResult(
            agent_notes=str(parsed.get("agentNotes") or ""),
            world_bible=str(memory.get("worldBible") or ""),
            character_continuity=str(memory.get("characterContinuity") or ""),
            story_arc_summary=str(memory.get("storyArcSummary") or ""),
            scene_continuity_log=str(memory.get("sceneContinuityLog") or ""),
            scenes=patches,
        )
