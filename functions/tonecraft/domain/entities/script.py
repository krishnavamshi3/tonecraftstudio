"""Script/lyrics domain types for AI script generation."""

from __future__ import annotations

from dataclasses import dataclass, field
from enum import StrEnum


class ScriptDocType(StrEnum):
    lyric = "lyric"
    storyscript = "storyscript"

    @classmethod
    def from_wire(cls, value: str | None) -> ScriptDocType:
        return cls.storyscript if value == "storyscript" else cls.lyric


@dataclass(frozen=True)
class ScriptResult:
    script_text: str
    doc_type: ScriptDocType
    model_used: str
    credits_used: int
    issues: list[str] = field(default_factory=list)

    def to_contract(self) -> dict[str, object]:
        return {
            "scriptText": self.script_text,
            "docType": self.doc_type.value,
            "modelUsed": self.model_used,
            "creditsUsed": self.credits_used,
            "issues": self.issues,
        }
