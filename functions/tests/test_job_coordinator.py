"""JobCoordinator: the async job lifecycle (ARCHITECTURE §6). A `generating`
doc is written up front, then flipped to `ready` (with the result contract) or
`error`, and the outcome carries the job id alongside the original result."""

from __future__ import annotations

from dataclasses import dataclass

from tonecraft.application.jobs.job_coordinator import JobCoordinator
from tonecraft.domain.entities.job import JobStatus, JobType
from tonecraft.domain.failures import ProviderFailure
from tonecraft.domain.result import Err, Ok, Result
from tonecraft.infrastructure.persistence.fakes import InMemoryJobStore


@dataclass(frozen=True)
class _FrameResult:
    frame_url: str

    def to_contract(self) -> dict[str, object]:
        return {"frameUrl": self.frame_url, "tier": "draft"}


def _coordinator(store: InMemoryJobStore) -> JobCoordinator:
    return JobCoordinator(store, id_factory=lambda: "job_fixed")


def _run(store, work):
    return _coordinator(store).run(
        owner_id="uid-1",
        project_id="proj-1",
        job_type=JobType.FRAME,
        work=work,
    )


def test_success_marks_job_ready_with_result_contract():
    store = InMemoryJobStore()
    outcome = _run(store, lambda: Ok(_FrameResult("https://store/f.png")))

    assert isinstance(outcome, Ok)
    assert outcome.value.job_id == "job_fixed"
    # The response carries the job id PLUS every original result key (back-compat).
    assert outcome.value.to_contract() == {
        "jobId": "job_fixed",
        "frameUrl": "https://store/f.png",
        "tier": "draft",
    }

    job = store.jobs["job_fixed"]
    assert job.status is JobStatus.READY
    assert job.owner_id == "uid-1" and job.project_id == "proj-1"
    assert job.type is JobType.FRAME
    assert job.result == {"frameUrl": "https://store/f.png", "tier": "draft"}
    assert job.error is None


def test_failure_marks_job_error_and_returns_the_failure():
    store = InMemoryJobStore()
    failure = ProviderFailure("Image model did not return a starting frame.")
    outcome: Result = _run(store, lambda: Err(failure))

    assert isinstance(outcome, Err)
    assert outcome.failure is failure

    job = store.jobs["job_fixed"]
    assert job.status is JobStatus.ERROR
    assert job.error == "Image model did not return a starting frame."
    assert job.result is None


def test_job_doc_is_created_generating_before_work_runs():
    store = InMemoryJobStore()
    seen: list[JobStatus] = []

    def work():
        # When the work runs, the doc must already exist as `generating`.
        seen.append(store.jobs["job_fixed"].status)
        return Ok(_FrameResult("u"))

    _run(store, work)
    assert seen == [JobStatus.GENERATING]


def test_default_id_factory_mints_unique_ids():
    store = InMemoryJobStore()
    coord = JobCoordinator(store)
    a = coord.run(
        owner_id="u", project_id="p", job_type=JobType.SCENE,
        work=lambda: Ok(_FrameResult("a")),
    )
    b = coord.run(
        owner_id="u", project_id="p", job_type=JobType.ASSEMBLY,
        work=lambda: Ok(_FrameResult("b")),
    )
    assert isinstance(a, Ok) and isinstance(b, Ok)
    assert a.value.job_id != b.value.job_id
    assert {store.jobs[a.value.job_id].type, store.jobs[b.value.job_id].type} == {
        JobType.SCENE,
        JobType.ASSEMBLY,
    }
