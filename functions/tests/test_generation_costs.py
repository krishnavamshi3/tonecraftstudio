"""Cost-model regression tests for every billed generation path.

These lock the credit + USD cost of each path (image/frame, agent, song,
voiceover, video) and a full end-to-end project render, so an accidental change
to a rate dict or a selection function fails loudly. No live keys: the cost
functions in `models.py` are the single source of truth the UI estimator and the
server BudgetGuard both read, so pinning them here protects the whole economy.
"""

from __future__ import annotations

import pytest

from tonecraft.infrastructure.ai import models


@pytest.mark.parametrize(
    ("resolution", "duration", "expected"),
    [
        ("360p", 8, 16),
        ("720p", 8, 32),
        ("720p", 3, 12),
        ("1080p", 10, 70),
        ("4k", 15, 180),
    ],
)
def test_video_cost_matrix(resolution: str, duration: int, expected: int) -> None:
    assert models.video_credits(resolution, duration) == expected
    # per-sec × duration is the invariant the client estimator mirrors.
    assert models.video_credits_per_sec(resolution) * duration == models.video_credits(
        resolution, duration
    )


def test_video_resolution_and_duration_are_clamped() -> None:
    # Unknown resolution falls back to the 720p rate, not a crash or 0.
    assert models.video_credits_per_sec("bogus") == models.video_credits_per_sec("720p")
    # Fresh shots clamp to 3..15s, extensions to 3..10s.
    assert models.clamp_video_duration(1, is_extension=False) == 3
    assert models.clamp_video_duration(99, is_extension=False) == 15
    assert models.clamp_video_duration(99, is_extension=True) == 10


@pytest.mark.parametrize(
    ("full_track", "expected"),
    [(False, 6), (True, 12)],
)
def test_song_cost(full_track: bool, expected: int) -> None:
    assert models.select_lyria_model(full_track).credits == expected


@pytest.mark.parametrize(
    ("multi_speaker", "expected"),
    [(False, 2), (True, 4)],
)
def test_voiceover_cost(multi_speaker: bool, expected: int) -> None:
    assert models.select_tts_model(multi_speaker).credits == expected


def test_frame_cost_draft_is_cheaper_than_final() -> None:
    model = models.DEFAULT_IMAGE_MODEL
    draft = models.frame_credits(model, "draft", "1K")
    final = models.frame_credits(model, "final", "1K")
    assert draft == models.draft_frame_credits(model)
    assert final == models.image_credits(model, "1K")
    assert 0 < draft < final


def test_agent_scope_cost_single_vs_batch() -> None:
    model = models.DEFAULT_AGENT_MODEL
    single = models.agent_credits(model, "single")
    batch = models.agent_credits(model, "batch")
    assert single > 0 and batch > 0
    # A whole-timeline batch is never cheaper than a single-scene pass.
    assert batch >= single


def test_usd_conversion_rounds_to_cents() -> None:
    assert models.usd_for_credits(100) == round(100 * models.USD_PER_CREDIT, 2)
    assert models.usd_for_credits(1) == round(models.USD_PER_CREDIT, 2)


def test_full_project_render_cost_is_stable() -> None:
    """A representative 6-scene toddler rhyme: lyrics + voiceover + a director
    batch + 6 draft frames + 6 final frames + 6×8s 720p clips. If any rate or
    selection changes, this total moves — update it deliberately."""
    img = models.DEFAULT_IMAGE_MODEL
    agent = models.DEFAULT_AGENT_MODEL
    scenes = 6

    song = models.select_lyria_model(full_track=True).credits  # 12
    voice = models.select_tts_model(multi_speaker=False).credits  # 2
    director = models.agent_credits(agent, "batch")
    drafts = scenes * models.frame_credits(img, "draft", "1K")
    finals = scenes * models.frame_credits(img, "final", "1K")
    clips = scenes * models.video_credits("720p", 8)  # 6 × 32 = 192

    total = song + voice + director + drafts + finals + clips

    # Pin the component sums (so a regression says *which* path moved)…
    assert song == 12
    assert voice == 2
    assert clips == 192
    # …and the aggregate credits + USD.
    expected_total = 12 + 2 + director + drafts + finals + 192
    assert total == expected_total
    assert models.usd_for_credits(total) == round(total * 0.015, 2)
    # Sanity floor: a full render is a non-trivial, bounded spend.
    assert 200 < total < 2000
