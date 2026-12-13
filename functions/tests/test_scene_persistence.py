"""Server-side persistence of generated clips/frames: the scene doc is written by
the server (survives the client going away), a ready clip is never regenerated
or re-billed without `force`, concurrent requests cannot double-generate, and a
failed run releases its claim."""

from __future__ import annotations

from tonecraft.application.frames.generate_frame_use_case import (
    GenerateFrameRequest,
    GenerateFrameUseCase,
)
from tonecraft.application.scenes.generate_scene_use_case import (
    GenerateSceneRequest,
    GenerateSceneUseCase,
)
from tonecraft.domain.entities.authenticated_user import AuthenticatedUser
from tonecraft.domain.entities.scene_media import (
    STALE_GENERATING_SEC,
    ClaimOutcome,
    decide_clip_claim,
)
from tonecraft.domain.failures import ConflictFailure, PermissionFailure, ProviderFailure
from tonecraft.domain.result import Err, Ok
from tonecraft.infrastructure.ai.fakes.image_fake import FakeImageGenerator
from tonecraft.infrastructure.ai.fakes.video_fake import FakeVideoGenerator
from tonecraft.infrastructure.media.fakes import InMemoryMediaFetch
from tonecraft.infrastructure.persistence.fakes import (
    InMemoryLedger,
    InMemoryScenePersistence,
)
from tonecraft.infrastructure.storage.fakes import (
    InMemoryImageStorage,
    InMemoryVideoStorage,
)

USER = AuthenticatedUser("uid-1", "creator@example.com", True)
P, S = "proj_1", "scene_1"


def _scene_uc(*, video=None, scenes=None):
    video = video or FakeVideoGenerator()
    scenes = scenes or InMemoryScenePersistence()
    storage = InMemoryVideoStorage()
    ledger = InMemoryLedger()
    uc = GenerateSceneUseCase(
        video,
        storage,
        InMemoryMediaFetch(data=b"img", mime_type="image/png"),
        ledger,
        scenes=scenes,
    )
    return uc, video, scenes, storage, ledger


def _req(**kw) -> GenerateSceneRequest:
    base = dict(
        scene_id=S,
        scene_index=1,
        visual_prompt="Luna on a hill.",
        final_frame_url="https://store/final.png",
        aspect_ratio="9:16",
        project_id=P,
    )
    base.update(kw)
    return GenerateSceneRequest(**base)


def _scene_doc(scenes, **fields):
    scenes.add_scene(P, S, owner_id="uid-1", **fields)


# ---- claim decision (pure) ---------------------------------------------------
def test_decide_claim_states():
    kw = dict(owner_id="u", aspect_ratio="16:9", force=False, now=1000.0)
    ready = {"ownerId": "u", "clip16x9Url": "x", "status16x9": "ready"}
    assert decide_clip_claim(None, updated_at=None, **kw).outcome is ClaimOutcome.NOT_FOUND
    assert (
        decide_clip_claim({"ownerId": "z"}, updated_at=None, **kw).outcome
        is ClaimOutcome.FORBIDDEN
    )
    assert decide_clip_claim(ready, updated_at=1.0, **kw).outcome is ClaimOutcome.ALREADY_READY
    forced = {**kw, "force": True}
    assert decide_clip_claim(ready, updated_at=1.0, **forced).outcome is ClaimOutcome.CLAIMED
    busy = {"ownerId": "u", "status16x9": "generating"}
    assert decide_clip_claim(busy, updated_at=999.0, **kw).outcome is ClaimOutcome.IN_PROGRESS
    stale = 1000.0 - STALE_GENERATING_SEC - 1
    assert decide_clip_claim(busy, updated_at=stale, **kw).outcome is ClaimOutcome.CLAIMED


# ---- clips -------------------------------------------------------------------
def test_success_writes_clip_onto_the_scene():
    uc, _, scenes, storage, _ = _scene_uc()
    _scene_doc(scenes, status9x16="pending")
    result = uc.execute(_req(), USER)
    assert isinstance(result, Ok)
    doc = scenes.docs[(P, S)]
    assert doc["clip9x16Url"] == result.value.clip_url
    assert doc["status9x16"] == "ready"
    assert doc["videoInteractionId9x16"] == result.value.interaction_id
    assert "scene_scene_1_9x16" in result.value.clip_url  # scene id in the file name
    assert len(storage.saved) == 1


def test_ready_clip_is_returned_for_free_without_calling_the_model():
    uc, video, scenes, storage, ledger = _scene_uc()
    _scene_doc(
        scenes, clip9x16Url="https://store/old.mp4", status9x16="ready",
        videoInteractionId9x16="int_old",
    )
    result = uc.execute(_req(), USER)
    assert isinstance(result, Ok)
    assert result.value.already_ready is True
    assert result.value.clip_url == "https://store/old.mp4"
    assert result.value.credits_used == 0
    assert video.last_request is None and storage.saved == [] and ledger.entries == []


def test_force_rerender_replaces_the_clip_and_bills():
    uc, video, scenes, _, ledger = _scene_uc()
    _scene_doc(scenes, clip9x16Url="https://store/old.mp4", status9x16="ready")
    result = uc.execute(_req(force=True), USER)
    assert isinstance(result, Ok) and result.value.already_ready is False
    assert video.last_request is not None and len(ledger.entries) == 1
    assert scenes.docs[(P, S)]["clip9x16Url"] == result.value.clip_url != "https://store/old.mp4"


def test_concurrent_generation_is_refused_and_not_billed():
    uc, video, scenes, _, ledger = _scene_uc()
    _scene_doc(scenes, status9x16="generating")  # fresh: another request owns it
    result = uc.execute(_req(), USER)
    assert isinstance(result, Err) and isinstance(result.failure, ConflictFailure)
    assert result.failure.http_status == 409
    assert video.last_request is None and ledger.entries == []


def test_stale_generating_is_reclaimed():
    uc, _, scenes, _, _ = _scene_uc()
    _scene_doc(scenes, status9x16="generating")
    scenes.now += STALE_GENERATING_SEC + 5
    assert isinstance(uc.execute(_req(), USER), Ok)


def test_failure_releases_the_claim_so_it_can_be_retried():
    class Boom(FakeVideoGenerator):
        def generate(self, request):
            raise RuntimeError("model down")

    uc, _, scenes, _, ledger = _scene_uc(video=Boom())
    _scene_doc(scenes, status9x16="pending")
    result = uc.execute(_req(), USER)
    assert isinstance(result, Err) and isinstance(result.failure, ProviderFailure)
    doc = scenes.docs[(P, S)]
    assert doc["status9x16"] == "error" and "clip9x16Url" not in doc
    assert ledger.entries == []
    # not stuck in `generating`: a retry is allowed immediately
    uc2, _, _, _, _ = _scene_uc(scenes=scenes)
    assert isinstance(uc2.execute(_req(), USER), Ok)


def test_failed_rerender_keeps_the_old_clip_ready():
    class Boom(FakeVideoGenerator):
        def generate(self, request):
            raise RuntimeError("model down")

    uc, _, scenes, _, _ = _scene_uc(video=Boom())
    _scene_doc(scenes, clip9x16Url="https://store/old.mp4", status9x16="ready")
    assert isinstance(uc.execute(_req(force=True), USER), Err)
    doc = scenes.docs[(P, S)]
    assert doc["clip9x16Url"] == "https://store/old.mp4" and doc["status9x16"] == "ready"


def test_other_owners_scene_is_forbidden():
    uc, video, scenes, _, _ = _scene_uc()
    scenes.add_scene(P, S, owner_id="someone-else", status9x16="pending")
    result = uc.execute(_req(), USER)
    assert isinstance(result, Err) and isinstance(result.failure, PermissionFailure)
    assert video.last_request is None


def test_missing_scene_doc_still_generates_for_the_client_fallback():
    uc, _, _, _, ledger = _scene_uc()
    result = uc.execute(_req(), USER)  # no scene doc registered
    assert isinstance(result, Ok) and len(ledger.entries) == 1


def test_persist_failure_does_not_lose_the_generated_clip():
    scenes = InMemoryScenePersistence()
    scenes.fail_saves = True
    uc, _, _, _, _ = _scene_uc(scenes=scenes)
    _scene_doc(scenes, status9x16="pending")
    result = uc.execute(_req(), USER)
    assert isinstance(result, Ok) and result.value.clip_url  # still returned to the client


def test_validation_failure_releases_nothing_when_unclaimed():
    uc, _, scenes, _, _ = _scene_uc()
    _scene_doc(scenes, status9x16="pending")
    result = uc.execute(_req(final_frame_url=None), USER)  # no starting frame
    assert isinstance(result, Err)
    assert scenes.docs[(P, S)]["status9x16"] == "pending"  # untouched


# ---- frames ------------------------------------------------------------------
def _frame_uc(scenes):
    storage = InMemoryImageStorage()
    uc = GenerateFrameUseCase(
        FakeImageGenerator(),
        storage,
        InMemoryMediaFetch(data=b"img", mime_type="image/png"),
        InMemoryLedger(),
        scenes=scenes,
    )
    return uc, storage


def _frame_req(**kw) -> GenerateFrameRequest:
    base = dict(
        scene_id=S, scene_index=1, scene_title="t", section_type="verse",
        visual_prompt="Luna", project_id=P, tier="final",
    )
    base.update(kw)
    return GenerateFrameRequest(**base)


def test_frame_success_is_written_onto_the_scene():
    scenes = InMemoryScenePersistence()
    _scene_doc(scenes, finalFrameStatus="idle")
    uc, storage = _frame_uc(scenes)
    result = uc.execute(_frame_req(), USER)
    assert isinstance(result, Ok)
    doc = scenes.docs[(P, S)]
    assert doc["finalFrameUrl"] == result.value.frame_url
    assert doc["finalFrameStatus"] == "ready"
    assert doc["finalFrameSize"] == result.value.image_size


def test_draft_reprompt_increments_history():
    scenes = InMemoryScenePersistence()
    _scene_doc(scenes, draftFrameUrl="https://store/d.png", repromptHistoryCount=1)
    uc, _ = _frame_uc(scenes)
    result = uc.execute(
        _frame_req(
            tier="draft",
            draft_frame_url="https://store/d.png",
            reprompt_instruction="make it brighter",
            use_current_frame_as_base=True,
        ),
        USER,
    )
    assert isinstance(result, Ok)
    assert scenes.docs[(P, S)]["repromptHistoryCount"] == 2


def test_frame_failure_marks_error_but_keeps_an_existing_frame_ready():
    class NoImage(FakeImageGenerator):
        def generate(self, request):
            raise RuntimeError("no image")

    scenes = InMemoryScenePersistence()
    _scene_doc(scenes, finalFrameUrl="https://store/f.png", finalFrameStatus="ready")
    _scene_doc2 = None  # noqa: F841
    uc = GenerateFrameUseCase(
        NoImage(), InMemoryImageStorage(),
        InMemoryMediaFetch(data=b"img", mime_type="image/png"),
        InMemoryLedger(), scenes=scenes,
    )
    result = uc.execute(_frame_req(), USER)
    assert isinstance(result, Err)
    doc = scenes.docs[(P, S)]
    assert doc["finalFrameStatus"] == "ready" and doc["finalFrameUrl"] == "https://store/f.png"
