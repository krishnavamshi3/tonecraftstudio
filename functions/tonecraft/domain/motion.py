"""Camera + animation defaults (pure, no I/O).

A clip is only as good as the motion it is told to make. When a scene carries no
camera direction or animation beats, these keep the model from improvising:
a gentle, character-centred camera and explicit "what moves" instructions.
"""

from __future__ import annotations

DEFAULT_CAMERA = (
    "Medium close-up at child eye level, slow gentle push-in toward the main "
    "character, steady and smooth"
)

# Shown to the model after the scene's own beats so motion stays readable,
# smooth and child-friendly however the scene was written.
ANIMATION_RULES = (
    "Animate with smooth, readable motion: each character performs the actions "
    "above at the stated times, with clear anticipation and follow-through, "
    "expressive faces and hands, and no sudden cuts, jitter or morphing. "
    "Background elements move only subtly (light, dust, fabric) so attention "
    "stays on the characters. If a closing frame is described, finish exactly in that "
    "pose and framing and hold it steady for the last half second, so the next "
    "shot can continue from it."
)


def camera_or_default(camera_motion: str) -> str:
    """The scene's camera direction, or the default when it is blank."""
    text = camera_motion.strip().rstrip(".")
    return text if text else DEFAULT_CAMERA
