"""In-memory ledger + budget reads + job store (tests)."""

from __future__ import annotations

from dataclasses import replace
from typing import Any

from ...domain.entities.job import Job, JobStatus
from ...domain.entities.ledger import LedgerEntry
from ...domain.entities.scene_media import (
    ClaimOutcome,
    ClipClaim,
    ClipSnapshot,
    VoiceoverClaim,
    clip_keys,
    decide_clip_claim,
    decide_voiceover_claim,
    frame_keys,
    ready_snapshot,
)
from ...domain.ports import (
    JobStorePort,
    LedgerPort,
    LedgerReadPort,
    ProjectBudgetPort,
    ReserveResult,
    ScenePersistencePort,
    UsageCounterPort,
)


class InMemoryLedger(LedgerPort):
    def __init__(self) -> None:
        self.entries: list[LedgerEntry] = []

    def append(self, entry: LedgerEntry) -> None:
        self.entries.append(entry)


class InMemoryLedgerRead(LedgerReadPort):
    """Sums credits from a shared [InMemoryLedger], or a fixed total if given."""

    def __init__(
        self, ledger: InMemoryLedger | None = None, *, total: int | None = None
    ) -> None:
        self._ledger = ledger
        self._total = total

    def total_credits(self, owner_id: str, project_id: str) -> int:
        if self._total is not None:
            return self._total
        if self._ledger is None:
            return 0
        return sum(
            e.credits
            for e in self._ledger.entries
            if e.owner_id == owner_id and e.project_id == project_id
        )


class FakeProjectBudget(ProjectBudgetPort):
    def __init__(self, budget: float | None = None) -> None:
        self._budget = budget

    def budget_for(self, owner_id: str, project_id: str) -> float | None:
        return self._budget


class InMemoryUsageCounter(UsageCounterPort):
    """Deterministic fixed-window counter for tests: same bucketing as the
    Firestore adapter, held in a dict keyed by (scope, window-bucket). No wall
    clock — the window bucket comes from the `now_epoch` the guard passes in, so a
    test advances time simply by passing a later epoch (window rollover)."""

    def __init__(self) -> None:
        self.counts: dict[tuple[str, int], int] = {}

    def try_reserve(
        self, scope: str, limit: int, window_seconds: int, now_epoch: int
    ) -> ReserveResult:
        bucket = now_epoch // window_seconds
        key = (f"{scope}|w{window_seconds}", bucket)
        current = self.counts.get(key, 0)
        window_end = (bucket + 1) * window_seconds
        retry_after = max(1, window_end - now_epoch)
        if current + 1 > limit:
            return ReserveResult(allowed=False, retry_after_seconds=retry_after)
        self.counts[key] = current + 1
        return ReserveResult(allowed=True)


class InMemoryJobStore(JobStorePort):
    """Records job lifecycle transitions so tests can assert the generating ->
    ready/error progression and the stored result/error payloads."""

    def __init__(self) -> None:
        self.jobs: dict[str, Job] = {}

    def create(self, job: Job) -> None:
        self.jobs[job.id] = job

    def mark_ready(
        self, job_id: str, owner_id: str, result: dict[str, object]
    ) -> None:
        self.jobs[job_id] = replace(
            self.jobs[job_id], status=JobStatus.READY, result=result, error=None
        )

    def mark_error(self, job_id: str, owner_id: str, message: str) -> None:
        self.jobs[job_id] = replace(
            self.jobs[job_id], status=JobStatus.ERROR, error=message
        )


class InMemoryScenePersistence(ScenePersistencePort):
    """Dict-backed scene docs with the same claim/ownership semantics as the
    Firestore adapter (shared `decide_clip_claim`). `now` is injectable."""

    def __init__(self, *, now: float = 1000.0) -> None:
        self.docs: dict[tuple[str, str], dict[str, Any]] = {}
        self._voiceovers: dict[tuple[str, str], dict[str, Any]] = {}
        self.projects: dict[str, str] = {}  # project id -> owner id
        self._music: dict[str, dict[str, Any]] = {}
        self.now = now
        self.fail_saves = False

    def add_scene(
        self, project_id: str, scene_id: str, *, owner_id: str, **fields: Any
    ) -> None:
        self.docs[(project_id, scene_id)] = {
            "ownerId": owner_id,
            "updatedAt": self.now,
            **fields,
        }

    def _doc(self, owner_id: str, project_id: str, scene_id: str) -> dict[str, Any] | None:
        doc = self.docs.get((project_id, scene_id))
        return doc if doc is not None and doc.get("ownerId") == owner_id else None

    def get_ready_clip(
        self, owner_id: str, project_id: str, scene_id: str, aspect_ratio: str
    ) -> ClipSnapshot | None:
        return ready_snapshot(self._doc(owner_id, project_id, scene_id), aspect_ratio)

    def claim_clip(
        self,
        owner_id: str,
        project_id: str,
        scene_id: str,
        aspect_ratio: str,
        *,
        force: bool,
    ) -> ClipClaim:
        doc = self.docs.get((project_id, scene_id))
        claim = decide_clip_claim(
            doc,
            owner_id=owner_id,
            aspect_ratio=aspect_ratio,
            force=force,
            now=self.now,
            updated_at=(doc or {}).get("updatedAt"),
        )
        if claim.outcome is ClaimOutcome.CLAIMED and doc is not None:
            doc[clip_keys(aspect_ratio)[2]] = "generating"
            doc["updatedAt"] = self.now
        return claim

    def save_clip(
        self,
        owner_id: str,
        project_id: str,
        scene_id: str,
        aspect_ratio: str,
        *,
        clip_url: str,
        interaction_id: str | None,
    ) -> None:
        if self.fail_saves:
            raise RuntimeError("firestore down")
        doc = self._doc(owner_id, project_id, scene_id)
        if doc is None:
            return
        url_key, id_key, status_key = clip_keys(aspect_ratio)
        doc[url_key] = clip_url
        doc[status_key] = "ready"
        if interaction_id:
            doc[id_key] = interaction_id
        doc["updatedAt"] = self.now

    def fail_clip(
        self,
        owner_id: str,
        project_id: str,
        scene_id: str,
        aspect_ratio: str,
        *,
        message: str,
    ) -> None:
        doc = self._doc(owner_id, project_id, scene_id)
        if doc is None:
            return
        url_key, _, status_key = clip_keys(aspect_ratio)
        doc[status_key] = "ready" if doc.get(url_key) else "error"
        doc["errorMessage"] = message

    def begin_frame(
        self, owner_id: str, project_id: str, scene_id: str, tier: str
    ) -> None:
        doc = self._doc(owner_id, project_id, scene_id)
        if doc is not None:
            doc[frame_keys(tier)[1]] = "generating"

    def save_frame(
        self,
        owner_id: str,
        project_id: str,
        scene_id: str,
        tier: str,
        *,
        frame_url: str,
        image_size: str,
        reprompted: bool,
    ) -> None:
        if self.fail_saves:
            raise RuntimeError("firestore down")
        doc = self._doc(owner_id, project_id, scene_id)
        if doc is None:
            return
        url_key, status_key = frame_keys(tier)
        doc[url_key] = frame_url
        doc[status_key] = "ready"
        if tier == "final":
            doc["finalFrameSize"] = image_size
        if reprompted:
            doc["repromptHistoryCount"] = int(doc.get("repromptHistoryCount", 0)) + 1

    def fail_frame(
        self,
        owner_id: str,
        project_id: str,
        scene_id: str,
        tier: str,
        *,
        message: str,
    ) -> None:
        doc = self._doc(owner_id, project_id, scene_id)
        if doc is None:
            return
        url_key, status_key = frame_keys(tier)
        doc[status_key] = "ready" if doc.get(url_key) else "error"
        doc["errorMessage"] = message


    # Voice-overs live in their own doc per scene (mirrors the Firestore adapter).
    @property
    def voiceovers(self) -> dict[tuple[str, str], dict[str, Any]]:
        return self._voiceovers

    def claim_voiceover(
        self,
        owner_id: str,
        project_id: str,
        scene_id: str,
        *,
        script: str,
        force: bool,
    ) -> VoiceoverClaim:
        scene = self.docs.get((project_id, scene_id))
        if scene is None:
            return VoiceoverClaim(ClaimOutcome.NOT_FOUND)
        if scene.get("ownerId") != owner_id:
            return VoiceoverClaim(ClaimOutcome.FORBIDDEN)
        key = (project_id, scene_id)
        doc = self._voiceovers.get(key, {"ownerId": owner_id})
        claim = decide_voiceover_claim(
            doc,
            owner_id=owner_id,
            script=script,
            force=force,
            now=self.now,
            updated_at=doc.get("updatedAt"),
        )
        if claim.outcome is ClaimOutcome.CLAIMED:
            fresh = key not in self._voiceovers
            doc = self._voiceovers.setdefault(key, {"ownerId": owner_id})
            doc["status"] = "generating"
            doc["updatedAt"] = self.now
            if fresh:
                doc["script"] = script
        return claim

    def save_voiceover(
        self,
        owner_id: str,
        project_id: str,
        scene_id: str,
        *,
        url: str,
        duration_sec: float,
        text: str,
    ) -> None:
        if self.fail_saves:
            raise RuntimeError("firestore down")
        if self._doc(owner_id, project_id, scene_id) is None:
            return
        self._voiceovers.setdefault((project_id, scene_id), {"ownerId": owner_id}).update(
            url=url,
            status="ready",
            durationSec=round(duration_sec, 2),
            text=text,
            updatedAt=self.now,
        )

    def fail_voiceover(
        self, owner_id: str, project_id: str, scene_id: str, *, message: str
    ) -> None:
        if self._doc(owner_id, project_id, scene_id) is None:
            return
        doc = self._voiceovers.setdefault((project_id, scene_id), {"ownerId": owner_id})
        doc["status"] = "ready" if doc.get("url") else "error"
        doc["errorMessage"] = message[:500]
        doc["updatedAt"] = self.now

    # Background music: one doc per project (mirrors the Firestore adapter).
    def add_project(self, project_id: str, *, owner_id: str) -> None:
        self.projects[project_id] = owner_id

    @property
    def music(self) -> dict[str, dict[str, Any]]:
        return self._music

    def claim_music(
        self, owner_id: str, project_id: str, *, prompt: str, force: bool
    ) -> VoiceoverClaim:
        if project_id not in self.projects:
            return VoiceoverClaim(ClaimOutcome.NOT_FOUND)
        if self.projects[project_id] != owner_id:
            return VoiceoverClaim(ClaimOutcome.FORBIDDEN)
        doc = self._music.get(project_id, {"ownerId": owner_id})
        claim = decide_voiceover_claim(
            doc,
            owner_id=owner_id,
            script=prompt,
            force=force,
            now=self.now,
            updated_at=doc.get("updatedAt"),
        )
        if claim.outcome is ClaimOutcome.CLAIMED:
            fresh = project_id not in self._music
            doc = self._music.setdefault(project_id, {"ownerId": owner_id})
            doc["status"] = "generating"
            doc["updatedAt"] = self.now
            if fresh:
                doc["prompt"] = prompt
        return claim

    def save_music(
        self,
        owner_id: str,
        project_id: str,
        *,
        url: str,
        duration_sec: float,
        text: str,
    ) -> None:
        if self.fail_saves:
            raise RuntimeError("firestore down")
        if self.projects.get(project_id) != owner_id:
            return
        self._music.setdefault(project_id, {"ownerId": owner_id}).update(
            url=url,
            status="ready",
            durationSec=round(duration_sec, 2),
            text=text,
            updatedAt=self.now,
        )

    def fail_music(self, owner_id: str, project_id: str, *, message: str) -> None:
        if self.projects.get(project_id) != owner_id:
            return
        doc = self._music.setdefault(project_id, {"ownerId": owner_id})
        doc["status"] = "ready" if doc.get("url") else "error"
        doc["errorMessage"] = message[:500]
        doc["updatedAt"] = self.now
