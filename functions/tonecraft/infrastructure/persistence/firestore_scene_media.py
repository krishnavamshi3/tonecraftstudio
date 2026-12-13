"""Writes generated clips/frames onto `projects/{p}/scenes/{id}` (lazy Firebase
import). Admin SDK bypasses rules, so every call is owner-checked here; the
claim runs in a transaction so two requests cannot both generate one clip."""

from __future__ import annotations

import time
from typing import Any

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
from ...domain.ports import ScenePersistencePort


def _epoch(value: Any) -> float | None:
    ts = getattr(value, "timestamp", None)
    return float(ts()) if callable(ts) else None


class FirestoreScenePersistence(ScenePersistencePort):
    def __init__(self, db: Any = None) -> None:
        self._db = db

    def _ref(self, project_id: str, scene_id: str) -> Any:
        from firebase_admin import firestore  # lazy

        db = self._db or firestore.client()
        return (
            db.collection("projects")
            .document(project_id)
            .collection("scenes")
            .document(scene_id)
        )

    def _owned(self, ref: Any, owner_id: str) -> dict[str, Any] | None:
        snap = ref.get()
        if not snap.exists:
            return None
        data: dict[str, Any] = snap.to_dict() or {}
        return data if data.get("ownerId") == owner_id else None

    def get_ready_clip(
        self, owner_id: str, project_id: str, scene_id: str, aspect_ratio: str
    ) -> ClipSnapshot | None:
        doc = self._owned(self._ref(project_id, scene_id), owner_id)
        return ready_snapshot(doc, aspect_ratio)

    def claim_clip(
        self,
        owner_id: str,
        project_id: str,
        scene_id: str,
        aspect_ratio: str,
        *,
        force: bool,
    ) -> ClipClaim:
        from firebase_admin import firestore  # lazy

        db = self._db or firestore.client()
        ref = self._ref(project_id, scene_id)
        _, _, status_key = clip_keys(aspect_ratio)

        @firestore.transactional  # type: ignore[misc]
        def run(txn: Any) -> ClipClaim:
            snap = ref.get(transaction=txn)
            doc = snap.to_dict() if snap.exists else None
            claim = decide_clip_claim(
                doc,
                owner_id=owner_id,
                aspect_ratio=aspect_ratio,
                force=force,
                now=time.time(),
                updated_at=_epoch((doc or {}).get("updatedAt")),
            )
            if claim.outcome is ClaimOutcome.CLAIMED:
                txn.update(
                    ref,
                    {
                        status_key: "generating",
                        "updatedAt": firestore.SERVER_TIMESTAMP,
                    },
                )
            return claim

        result: ClipClaim = run(db.transaction())
        return result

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
        from firebase_admin import firestore  # lazy

        ref = self._ref(project_id, scene_id)
        if self._owned(ref, owner_id) is None:
            return
        url_key, id_key, status_key = clip_keys(aspect_ratio)
        update: dict[str, Any] = {
            url_key: clip_url,
            status_key: "ready",
            "errorMessage": firestore.DELETE_FIELD,
            "updatedAt": firestore.SERVER_TIMESTAMP,
        }
        if interaction_id:
            update[id_key] = interaction_id
        ref.update(update)

    def fail_clip(
        self,
        owner_id: str,
        project_id: str,
        scene_id: str,
        aspect_ratio: str,
        *,
        message: str,
    ) -> None:
        from firebase_admin import firestore  # lazy

        ref = self._ref(project_id, scene_id)
        doc = self._owned(ref, owner_id)
        if doc is None:
            return
        url_key, _, status_key = clip_keys(aspect_ratio)
        had_clip = bool(doc.get(url_key))
        ref.update(
            {
                status_key: "ready" if had_clip else "error",
                "errorMessage": message[:500],
                "updatedAt": firestore.SERVER_TIMESTAMP,
            }
        )

    def begin_frame(
        self, owner_id: str, project_id: str, scene_id: str, tier: str
    ) -> None:
        from firebase_admin import firestore  # lazy

        ref = self._ref(project_id, scene_id)
        if self._owned(ref, owner_id) is None:
            return
        _, status_key = frame_keys(tier)
        ref.update({status_key: "generating", "updatedAt": firestore.SERVER_TIMESTAMP})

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
        from firebase_admin import firestore  # lazy

        ref = self._ref(project_id, scene_id)
        if self._owned(ref, owner_id) is None:
            return
        url_key, status_key = frame_keys(tier)
        update: dict[str, Any] = {
            url_key: frame_url,
            status_key: "ready",
            "errorMessage": firestore.DELETE_FIELD,
            "updatedAt": firestore.SERVER_TIMESTAMP,
        }
        if tier == "final":
            update["finalFrameSize"] = image_size
        if reprompted:
            update["repromptHistoryCount"] = firestore.Increment(1)
        ref.update(update)

    def fail_frame(
        self,
        owner_id: str,
        project_id: str,
        scene_id: str,
        tier: str,
        *,
        message: str,
    ) -> None:
        from firebase_admin import firestore  # lazy

        ref = self._ref(project_id, scene_id)
        doc = self._owned(ref, owner_id)
        if doc is None:
            return
        url_key, status_key = frame_keys(tier)
        ref.update(
            {
                status_key: "ready" if doc.get(url_key) else "error",
                "errorMessage": message[:500],
                "updatedAt": firestore.SERVER_TIMESTAMP,
            }
        )

    # --- voice-over ---------------------------------------------------------
    # Lives in `projects/{p}/voiceovers/{sceneId}`, not on the scene doc: the
    # creator may write only `script` there (firestore.rules), the server writes
    # the rest, and the scene rule stays inside its expression budget.

    def _vo_ref(self, project_id: str, scene_id: str) -> Any:
        from firebase_admin import firestore  # lazy

        db = self._db or firestore.client()
        return (
            db.collection("projects")
            .document(project_id)
            .collection("voiceovers")
            .document(scene_id)
        )

    def claim_voiceover(
        self,
        owner_id: str,
        project_id: str,
        scene_id: str,
        *,
        script: str,
        force: bool,
    ) -> VoiceoverClaim:
        from firebase_admin import firestore  # lazy

        db = self._db or firestore.client()
        scene_ref = self._ref(project_id, scene_id)
        vo_ref = self._vo_ref(project_id, scene_id)

        @firestore.transactional  # type: ignore[misc]
        def run(txn: Any) -> VoiceoverClaim:
            scene = scene_ref.get(transaction=txn)
            if not scene.exists:
                return VoiceoverClaim(ClaimOutcome.NOT_FOUND)
            if (scene.to_dict() or {}).get("ownerId") != owner_id:
                return VoiceoverClaim(ClaimOutcome.FORBIDDEN)
            snap = vo_ref.get(transaction=txn)
            doc = snap.to_dict() if snap.exists else {"ownerId": owner_id}
            claim = decide_voiceover_claim(
                doc,
                owner_id=owner_id,
                script=script,
                force=force,
                now=time.time(),
                updated_at=_epoch((doc or {}).get("updatedAt")),
            )
            if claim.outcome is ClaimOutcome.CLAIMED:
                update: dict[str, Any] = {
                    "ownerId": owner_id,
                    "projectId": project_id,
                    "sceneId": scene_id,
                    "status": "generating",
                    "updatedAt": firestore.SERVER_TIMESTAMP,
                }
                if not snap.exists:
                    update["script"] = script
                txn.set(vo_ref, update, merge=True)
            return claim

        result: VoiceoverClaim = run(db.transaction())
        return result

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
        from firebase_admin import firestore  # lazy

        if self._owned(self._ref(project_id, scene_id), owner_id) is None:
            return
        self._vo_ref(project_id, scene_id).set(
            {
                "ownerId": owner_id,
                "projectId": project_id,
                "sceneId": scene_id,
                "url": url,
                "status": "ready",
                "durationSec": round(duration_sec, 2),
                "text": text,
                "errorMessage": firestore.DELETE_FIELD,
                "updatedAt": firestore.SERVER_TIMESTAMP,
            },
            merge=True,
        )

    def fail_voiceover(
        self, owner_id: str, project_id: str, scene_id: str, *, message: str
    ) -> None:
        from firebase_admin import firestore  # lazy

        if self._owned(self._ref(project_id, scene_id), owner_id) is None:
            return
        vo_ref = self._vo_ref(project_id, scene_id)
        snap = vo_ref.get()
        doc = snap.to_dict() if snap.exists else {}
        vo_ref.set(
            {
                "ownerId": owner_id,
                "projectId": project_id,
                "sceneId": scene_id,
                "status": "ready" if (doc or {}).get("url") else "error",
                "errorMessage": message[:500],
                "updatedAt": firestore.SERVER_TIMESTAMP,
            },
            merge=True,
        )

    # --- background music ---------------------------------------------------
    # One track per project in `projects/{p}/music/track`: the creator writes only
    # `prompt` (firestore.rules); the server writes url/status/duration/text.

    def _music_ref(self, project_id: str) -> Any:
        from firebase_admin import firestore  # lazy

        db = self._db or firestore.client()
        return (
            db.collection("projects")
            .document(project_id)
            .collection("music")
            .document("track")
        )

    def _project_ref(self, project_id: str) -> Any:
        from firebase_admin import firestore  # lazy

        db = self._db or firestore.client()
        return db.collection("projects").document(project_id)

    def claim_music(
        self, owner_id: str, project_id: str, *, prompt: str, force: bool
    ) -> VoiceoverClaim:
        from firebase_admin import firestore  # lazy

        db = self._db or firestore.client()
        project_ref = self._project_ref(project_id)
        music_ref = self._music_ref(project_id)

        @firestore.transactional  # type: ignore[misc]
        def run(txn: Any) -> VoiceoverClaim:
            project = project_ref.get(transaction=txn)
            if not project.exists:
                return VoiceoverClaim(ClaimOutcome.NOT_FOUND)
            if (project.to_dict() or {}).get("ownerId") != owner_id:
                return VoiceoverClaim(ClaimOutcome.FORBIDDEN)
            snap = music_ref.get(transaction=txn)
            doc = snap.to_dict() if snap.exists else {"ownerId": owner_id}
            claim = decide_voiceover_claim(
                doc,
                owner_id=owner_id,
                script=prompt,
                force=force,
                now=time.time(),
                updated_at=_epoch((doc or {}).get("updatedAt")),
            )
            if claim.outcome is ClaimOutcome.CLAIMED:
                update: dict[str, Any] = {
                    "ownerId": owner_id,
                    "projectId": project_id,
                    "status": "generating",
                    "updatedAt": firestore.SERVER_TIMESTAMP,
                }
                if not snap.exists:
                    update["prompt"] = prompt
                txn.set(music_ref, update, merge=True)
            return claim

        result: VoiceoverClaim = run(db.transaction())
        return result

    def save_music(
        self,
        owner_id: str,
        project_id: str,
        *,
        url: str,
        duration_sec: float,
        text: str,
    ) -> None:
        from firebase_admin import firestore  # lazy

        if self._owned(self._project_ref(project_id), owner_id) is None:
            return
        self._music_ref(project_id).set(
            {
                "ownerId": owner_id,
                "projectId": project_id,
                "url": url,
                "status": "ready",
                "durationSec": round(duration_sec, 2),
                "text": text,
                "errorMessage": firestore.DELETE_FIELD,
                "updatedAt": firestore.SERVER_TIMESTAMP,
            },
            merge=True,
        )

    def fail_music(self, owner_id: str, project_id: str, *, message: str) -> None:
        from firebase_admin import firestore  # lazy

        if self._owned(self._project_ref(project_id), owner_id) is None:
            return
        ref = self._music_ref(project_id)
        snap = ref.get()
        doc = snap.to_dict() if snap.exists else {}
        ref.set(
            {
                "ownerId": owner_id,
                "projectId": project_id,
                "status": "ready" if (doc or {}).get("url") else "error",
                "errorMessage": message[:500],
                "updatedAt": firestore.SERVER_TIMESTAMP,
            },
            merge=True,
        )
