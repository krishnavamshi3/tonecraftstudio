"""Descriptive model catalog: presence, accessors, and (critically) that its
credit fields stay identical to the credit-selection helpers — so the UI catalog
and the billing math can never drift. Ids must be the live Phase-C ids."""

from __future__ import annotations

from tonecraft.infrastructure.ai.models import (
    AGENT_MODELS,
    DEFAULT_AGENT_MODEL,
    DEFAULT_VIDEO_MODEL,
    DEFAULT_VIDEO_RESOLUTION,
    IMAGE_MODELS,
    VIDEO_MODEL_PROFILES,
    agent_credits,
    draft_frame_credits,
    get_agent_model_option,
    get_image_model_option,
    get_video_model_profile,
    image_credits,
    is_valid_image_model,
    is_valid_image_resolution,
    is_valid_video_model,
    is_valid_video_resolution,
    video_credits_per_sec,
)


def test_catalog_has_the_expected_tiers():
    assert [m.id for m in AGENT_MODELS] == [
        "gemini-3.5-flash-lite",
        "gemini-4-hydrogen",
        "gemini-4-neon",
    ]
    assert [m.id for m in IMAGE_MODELS] == [
        "gemini-3.1-flash-lite-image",
        "gemini-3-pro-image",
        "gemini-nano-banana-3",
    ]
    assert len(VIDEO_MODEL_PROFILES) == 4
    assert {p.resolution for p in VIDEO_MODEL_PROFILES} == {
        "360p",
        "720p",
        "1080p",
        "4k",
    }


def test_exactly_one_recommended_per_pickable_list():
    assert sum(m.recommended for m in AGENT_MODELS) == 1
    assert sum(p.recommended for p in VIDEO_MODEL_PROFILES) == 1
    assert get_agent_model_option(None).id == DEFAULT_AGENT_MODEL


def test_agent_catalog_credits_match_selection_math():
    for option in AGENT_MODELS:
        assert option.credits_per_batch == agent_credits(option.id, "batch")
        assert option.credits_per_scene == agent_credits(option.id, "single")


def test_image_catalog_credits_match_selection_math():
    for option in IMAGE_MODELS:
        assert option.draft_credits == draft_frame_credits(option.id)
        for size in option.resolutions:
            assert option.credits_by_size[size] == image_credits(option.id, size)


def test_video_profiles_use_live_id_and_match_credits():
    assert DEFAULT_VIDEO_MODEL == "gemini-omni-1.2-flash"
    for profile in VIDEO_MODEL_PROFILES:
        assert profile.model_id == DEFAULT_VIDEO_MODEL
        assert profile.credits_per_sec == video_credits_per_sec(profile.resolution)


def test_accessors_fall_back_to_defaults():
    assert get_agent_model_option("made-up").id == DEFAULT_AGENT_MODEL
    assert get_image_model_option("made-up").id == IMAGE_MODELS[0].id
    # Unknown resolution falls back to the recommended 720p profile.
    fallback = get_video_model_profile("8k")
    assert fallback.resolution == DEFAULT_VIDEO_RESOLUTION
    assert fallback.recommended is True


def test_accessors_resolve_known_ids():
    assert get_image_model_option("gemini-3-pro-image").tier_label == "Studio Pro"
    assert get_video_model_profile("4k").resolution == "4k"


def test_validators():
    assert is_valid_image_model("gemini-3-pro-image")
    assert not is_valid_image_model("gemini-omni-1.2-flash")
    assert is_valid_image_resolution("4K") and not is_valid_image_resolution("8K")
    assert is_valid_video_model(DEFAULT_VIDEO_MODEL)
    assert is_valid_video_model("gemini-omni-1.2-flash")
    assert not is_valid_video_model("gemini-omni-flash-preview")  # shut down
    assert not is_valid_video_model("gemini-omni-1.0-flash")
    assert is_valid_video_resolution("1080p") and not is_valid_video_resolution("2160p")


def test_to_contract_is_camelcase():
    agent = get_agent_model_option("gemini-4-neon").to_contract()
    assert agent["creditsPerBatch"] == 4 and agent["requiresPaidKey"] is True
    image = get_image_model_option("gemini-nano-banana-3").to_contract()
    assert image["creditsBySize"] == {"1K": 6, "2K": 9, "4K": 12}
    assert image["supportsTransparentCutouts"] is True
    video = get_video_model_profile("720p").to_contract()
    assert video["modelId"] == "gemini-omni-1.2-flash"
    assert video["creditsPerSec"] == 4
