"""Cast-suggestion domain types: which global characters fit a concept, and which are missing."""

from __future__ import annotations

from dataclasses import dataclass

# Mirrors the client's `CastRole` wire strings.
CAST_ROLES: tuple[str, ...] = (
    "Lead Character",
    "Action Performer",
    "Lead Singer",
    "Co-Star",
    "Narrator",
    "Sidekick",
)
DEFAULT_ROLE = "Co-Star"


@dataclass(frozen=True)
class CastMatch:
    """An existing global character that fits the concept."""

    character_id: str
    role: str
    reason: str


@dataclass(frozen=True)
class NewCharacterIdea:
    """A story character no existing character fits - the creator may create it."""

    name: str
    role: str
    description: str


@dataclass(frozen=True)
class CastSuggestionResult:
    matches: list[CastMatch]
    new_characters: list[NewCharacterIdea]
    model_used: str
    credits_used: int

    def to_contract(self) -> dict[str, object]:
        return {
            "matches": [
                {"characterId": m.character_id, "role": m.role, "reason": m.reason}
                for m in self.matches
            ],
            "newCharacters": [
                {"name": n.name, "role": n.role, "description": n.description}
                for n in self.new_characters
            ],
            "modelUsed": self.model_used,
            "creditsUsed": self.credits_used,
        }
