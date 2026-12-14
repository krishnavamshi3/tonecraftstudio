"""Shot-to-shot transitions on the finished video (pure)."""

# Longest dissolve between two shots, seconds. Kept in the domain so the planning
# (use case) and the ffmpeg adapter agree on it.
CROSSFADE_SEC = 0.4
