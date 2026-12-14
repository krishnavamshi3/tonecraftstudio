"""Pure mix-plan tests (no ffmpeg needed)."""

from tonecraft.infrastructure.media.audio_mix import (
    MAX_SPEEDUP,
    MixVoice,
    build_mix_filter,
    voice_tempo,
)


def test_nothing_to_mix_returns_none():
    assert build_mix_filter([], total_sec=30, has_music=False) is None


def test_tempo_only_speeds_up_a_long_voiceover_and_is_capped():
    assert voice_tempo(5, 8) == 1.0  # fits: untouched
    assert voice_tempo(8.4, 8) == 8.4 / 8  # slightly long: sped up just enough
    assert MAX_SPEEDUP == 1.1  # never more than an unnoticeable 10 %
    assert voice_tempo(20, 8) == MAX_SPEEDUP  # much longer: capped (then cut at the slot)
    assert voice_tempo(5, 0) == 1.0


def test_voiceover_is_placed_at_its_scene_start_and_cut_to_the_slot():
    g = build_mix_filter(
        [MixVoice(start_sec=8, slot_sec=8, duration_sec=6)], total_sec=16, has_music=False
    )
    assert g is not None
    assert "[1:a]" in g and "adelay=8000|8000[v1]" in g and "atrim=0:8.000" in g
    assert "atempo" not in g  # fits, so no speed change
    assert g.endswith("[aout]")


def test_a_slightly_long_voiceover_is_sped_up_to_fit():
    g = build_mix_filter(
        [MixVoice(0, 8, 8.4)], total_sec=8, has_music=False
    )
    assert g is not None and "atempo=1.0500" in g


def test_voiceover_ducks_the_clip_sound_and_is_mixed_in():
    g = build_mix_filter([MixVoice(0, 8, 6)], total_sec=8, has_music=False)
    assert g is not None
    assert "asplit=2" in g  # one to mix in + one sidechain key
    assert "[base][vo_k1]sidechaincompress" in g
    assert "[base_d][vo_mix]amix=inputs=2" in g


def test_music_is_looped_trimmed_faded_and_ducked_under_the_voice():
    g = build_mix_filter(
        [MixVoice(0, 8, 6), MixVoice(8, 8, 7)], total_sec=16, has_music=True
    )
    assert g is not None
    assert "[3:a]" in g  # music comes after the two voice-overs
    assert "aloop=loop=-1" in g and "atrim=0:16.000" in g
    assert "volume=-18.0dB" in g
    assert "afade=t=in" in g and "afade=t=out:st=14.500:d=1.5" in g
    assert "asplit=3" in g  # mix + key for the clips + key for the music
    assert "[music][vo_k2]sidechaincompress" in g
    assert "[base_d][vo_mix][music_d]amix=inputs=3" in g
    # the two voice-overs are summed first
    assert "[v1][v2]amix=inputs=2" in g
    # the voice bus covers the whole video so ducking never cuts the audio short
    assert "apad=whole_dur=16.000[vo]" in g


def test_music_only_has_no_ducking():
    g = build_mix_filter([], total_sec=20, has_music=True)
    assert g is not None
    assert "sidechaincompress" not in g and "asplit" not in g
    assert "[1:a]" in g and "[base][music]amix=inputs=2" in g
