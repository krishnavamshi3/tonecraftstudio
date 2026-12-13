"""Scene-planning domain types for the AI director (provider-agnostic).

The director port returns a RawSceneRecommendation (verbatim model output); the
use case normalizes the raw scenes into a contiguous, validated ScenePlan list
and a ProjectMemory. The ScenePlan contract mirrors firestore.rules isValidScene
(planning fields only — ownerId/projectId/timestamps are added by the client on
write).
"""

from __future__ import annotations

from dataclasses import dataclass, field
from enum import StrEnum

from ..tags import make_tag


class SectionType(StrEnum):
    OPENING_MUSIC = "Opening Music"
    HOOK = "Hook"
    INTRO = "Intro"
    VERSE = "Verse"
    CHORUS = "Chorus"
    BRIDGE = "Bridge"
    OUTRO = "Outro"


class LipSyncIntensity(StrEnum):
    ACTION_RESPONSE = "action_response"
    FULL_SINGING = "full_singing"
    GENTLE_HUM = "gentle_hum"
    REACTION_ONLY = "reaction_only"
    SPEAKING = "speaking"  # story flow: on-camera dialogue with lip sync


@dataclass(frozen=True)
class CastMember:
    """A cast character available to the director."""

    id: str
    name: str
    role: str
    style_dna: str = ""
    tag: str = ""  # '@Mimi'; derived from the name when absent

    @property
    def handle(self) -> str:
        return self.tag or make_tag(self.name)


@dataclass(frozen=True)
class RawScene:
    """One scene as the model emitted it, before normalization."""

    title: str = ""
    start_sec: float = 0.0
    end_sec: float = 0.0
    lyrics: str = ""
    section_type: str = ""
    character_ids: list[str] = field(default_factory=list)
    singing_character_id: str = ""
    lip_sync_intensity: str = ""
    visual_prompt: str = ""
    camera_motion: str = ""
    extend_previous_scene: bool = False
    is_recommended_short: bool = False
    short_reason: str = ""
    reuse_source_scene_index: int = 0
    location_tag: str = ""


@dataclass(frozen=True)
class RawSceneRecommendation:
    """What a SceneDirectorPort returns: memory seeds + raw scenes."""

    world_bible: str
    character_continuity: str
    story_arc_summary: str
    scenes: list[RawScene]


@dataclass(frozen=True)
class ScenePlan:
    """A normalized, contiguous scene. Mirrors firestore.rules isValidScene
    (planning fields; the client adds ownerId/projectId/timestamps on write)."""

    id: str
    index: int
    title: str
    start_sec: int
    end_sec: int
    duration_sec: int
    lyrics: str
    section_type: SectionType
    character_ids: list[str]
    singing_character_id: str | None
    lip_sync_intensity: LipSyncIntensity
    visual_prompt: str
    camera_motion: str
    extend_previous_scene: bool
    is_recommended_short: bool
    short_reason: str
    include_in_short: bool
    reuse_source_scene_id: str | None
    ideation_notes: str = ""
    location_tag: str | None = None
    draft_frame_status: str = "idle"
    final_frame_status: str = "idle"
    reprompt_history_count: int = 0
    scene_approved: bool = False
    status_16x9: str = "pending"
    status_9x16: str = "pending"

    def to_contract(self) -> dict[str, object]:
        return {
            "id": self.id,
            "index": self.index,
            "title": self.title,
            "startSec": self.start_sec,
            "endSec": self.end_sec,
            "durationSec": self.duration_sec,
            "lyrics": self.lyrics,
            "ideationNotes": self.ideation_notes,
            "sectionType": self.section_type.value,
            "characterIds": self.character_ids,
            "singingCharacterId": self.singing_character_id,
            "locationTag": self.location_tag,
            "lipSyncIntensity": self.lip_sync_intensity.value,
            "visualPrompt": self.visual_prompt,
            "cameraMotion": self.camera_motion,
            "extendPreviousScene": self.extend_previous_scene,
            "draftFrameStatus": self.draft_frame_status,
            "finalFrameStatus": self.final_frame_status,
            "repromptHistoryCount": self.reprompt_history_count,
            "isRecommendedShort": self.is_recommended_short,
            "shortReason": self.short_reason,
            "includeInShort": self.include_in_short,
            "reuseSourceSceneId": self.reuse_source_scene_id,
            "sceneApproved": self.scene_approved,
            "status16x9": self.status_16x9,
            "status9x16": self.status_9x16,
        }


@dataclass(frozen=True)
class ProjectMemory:
    """Director memory seeded from a recommendation. Mirrors firestore.rules
    isValidMemory keys."""

    world_bible: str
    character_continuity: str
    story_arc_summary: str
    scene_continuity_log: str
    user_directives: str = ""
    version: int = 1

    def to_contract(self) -> dict[str, object]:
        return {
            "worldBible": self.world_bible,
            "characterContinuity": self.character_continuity,
            "storyArcSummary": self.story_arc_summary,
            "userDirectives": self.user_directives,
            "sceneContinuityLog": self.scene_continuity_log,
            "version": self.version,
        }


@dataclass(frozen=True)
class SceneRecommendationResult:
    scenes: list[ScenePlan]
    memory: ProjectMemory
    model_used: str
    credits_used: int

    def to_contract(self) -> dict[str, object]:
        return {
            "scenes": [s.to_contract() for s in self.scenes],
            "agentMemory": self.memory.to_contract(),
            "modelUsed": self.model_used,
            "creditsUsed": self.credits_used,
        }


@dataclass(frozen=True)
class RawScenePatch:
    """One scene's direction patch as the Director Agent emitted it. Optional
    fields are None when the model left them out, so the merge keeps the current
    value instead of overwriting it with a blank."""

    scene_id: str
    title: str | None = None
    section_type: str | None = None
    character_ids: list[str] | None = None
    singing_character_id: str | None = None
    lip_sync_intensity: str | None = None
    extend_previous_scene: bool | None = None
    visual_prompt: str | None = None
    camera_motion: str | None = None
    short_reason: str | None = None
    location_tag: str | None = None


@dataclass(frozen=True)
class RawDirectorResult:
    """What a SceneRedirectorPort returns: agent notes, a memory patch, and the
    per-scene patches to merge over the existing timeline."""

    agent_notes: str = ""
    world_bible: str = ""
    character_continuity: str = ""
    story_arc_summary: str = ""
    scene_continuity_log: str = ""
    scenes: list[RawScenePatch] = field(default_factory=list)


@dataclass(frozen=True)
class SceneDirectionResult:
    scenes: list[ScenePlan]
    memory: ProjectMemory
    agent_notes: str
    model_used: str
    credits_used: int

    def to_contract(self) -> dict[str, object]:
        return {
            "scenes": [s.to_contract() for s in self.scenes],
            "agentMemory": self.memory.to_contract(),
            "agentNotes": self.agent_notes,
            "modelUsed": self.model_used,
            "creditsUsed": self.credits_used,
        }
