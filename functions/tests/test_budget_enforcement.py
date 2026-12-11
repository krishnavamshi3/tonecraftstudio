"""Budget enforcement wired into billed use cases: an over-budget request is
refused *before* the paid AI call (no generation, no storage, no ledger write)."""

from __future__ import annotations

from tonecraft.application.credits.budget_guard import BudgetGuard
from tonecraft.application.frames.generate_frame_use_case import (
    GenerateFrameRequest,
    GenerateFrameUseCase,
)
from tonecraft.application.scenes.generate_scene_use_case import (
    GenerateSceneRequest,
    GenerateSceneUseCase,
)
from tonecraft.domain.entities.authenticated_user import AuthenticatedUser
from tonecraft.domain.failures import BudgetFailure
from tonecraft.domain.result import Err, Ok
from tonecraft.infrastructure.ai.fakes.image_fake import FakeImageGenerator
from tonecraft.infrastructure.ai.fakes.video_fake import FakeVideoGenerator
from tonecraft.infrastructure.media.fakes import InMemoryMediaFetch
from tonecraft.infrastructure.persistence.fakes import (
    FakeProjectBudget,
    InMemoryLedger,
    InMemoryLedgerRead,
)
from tonecraft.infrastructure.storage.fakes import (
    InMemoryImageStorage,
    InMemoryVideoStorage,
)

USER = AuthenticatedUser("uid-1", "creator@example.com", True)
PROJECT = "proj_abc123"


def _guard(budget, ledger):
    return BudgetGuard(FakeProjectBudget(budget), InMemoryLedgerRead(ledger))


# --- frame (image) path ------------------------------------------------------


def _frame_use_case(budget):
    image = FakeImageGenerator()
    storage = InMemoryImageStorage()
    ledger = InMemoryLedger()
    use_case = GenerateFrameUseCase(
        image, storage, InMemoryMediaFetch(data=b"i", mime_type="image/png"),
        ledger, _guard(budget, ledger),
    )
    return use_case, image, storage, ledger


def _frame_request(**kw) -> GenerateFrameRequest:
    base = dict(
        scene_id="scene_1",
        scene_index=1,
        scene_title="Opening",
        section_type="Intro",
        visual_prompt="Luna on a hill.",
        tier="final",
        image_model="gemini-3-pro-image",
        image_size="2K",  # 7 credits
        project_id=PROJECT,
    )
    base.update(kw)
    return GenerateFrameRequest(**base)


def test_frame_over_budget_is_refused_before_generation():
    # Budget 5, a 7-credit final frame -> refused, nothing happens.
    use_case, image, storage, ledger = _frame_use_case(budget=5)
    result = use_case.execute(_frame_request(), USER)
    assert isinstance(result, Err)
    assert isinstance(result.failure, BudgetFailure)
    assert image.last_request is None  # paid call skipped
    assert storage.saved == []
    assert ledger.entries == []


def test_frame_within_budget_proceeds_and_bills():
    use_case, image, storage, ledger = _frame_use_case(budget=50)
    result = use_case.execute(_frame_request(), USER)
    assert isinstance(result, Ok)
    assert image.last_request is not None
    assert result.value.credits_used == 7
    assert ledger.entries[0].credits == 7


def test_frame_budget_counts_prior_spend():
    # Budget 10, already spent 6 -> only 4 left, a 7-credit frame is refused.
    image = FakeImageGenerator()
    storage = InMemoryImageStorage()
    ledger = InMemoryLedger()
    from tonecraft.domain.entities.ledger import LedgerEntry

    ledger.append(
        LedgerEntry(
            owner_id="uid-1", project_id=PROJECT, project_title="t",
            action="prior", model="m", credits=6, estimated_usd=0.09,
        )
    )
    use_case = GenerateFrameUseCase(
        image, storage, InMemoryMediaFetch(data=b"i", mime_type="image/png"),
        ledger, _guard(10, ledger),
    )
    result = use_case.execute(_frame_request(), USER)
    assert isinstance(result, Err)
    assert isinstance(result.failure, BudgetFailure)
    assert image.last_request is None


def test_frame_without_guard_is_unrestricted():
    # No guard injected (e.g. legacy wiring) -> never blocks.
    image = FakeImageGenerator()
    storage = InMemoryImageStorage()
    ledger = InMemoryLedger()
    use_case = GenerateFrameUseCase(
        image, storage, InMemoryMediaFetch(data=b"i", mime_type="image/png"), ledger
    )
    result = use_case.execute(_frame_request(), USER)
    assert isinstance(result, Ok)


# --- scene (video) path ------------------------------------------------------


def test_scene_over_budget_is_refused_before_generation():
    video = FakeVideoGenerator()
    storage = InMemoryVideoStorage()
    ledger = InMemoryLedger()
    use_case = GenerateSceneUseCase(
        video, storage, InMemoryMediaFetch(data=b"i", mime_type="image/png"),
        ledger, _guard(10, ledger),
    )
    # 8s @ 720p = 32 credits > 10 budget.
    request = GenerateSceneRequest(
        scene_id="scene_1",
        scene_index=1,
        visual_prompt="Luna on a hill.",
        lyrics="twinkle",
        final_frame_url="https://store/s1.png",
        duration_sec=8,
        project_id=PROJECT,
    )
    result = use_case.execute(request, USER)
    assert isinstance(result, Err)
    assert isinstance(result.failure, BudgetFailure)
    assert video.last_request is None
    assert storage.saved == []
    assert ledger.entries == []
