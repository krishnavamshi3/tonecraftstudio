"""Publishing a finished video to YouTube (pure: no HTTP, no Firebase).

The rules here mirror what the YouTube Data API accepts, so a bad request is
refused before anything is uploaded:

* title ≤ 100 chars and, like the description, no ``<`` or ``>``;
* description ≤ 5000 bytes; tags ≤ 500 characters combined;
* ``publishAt`` only works on a ``private`` video, and must be in the future;
* ``selfDeclaredMadeForKids`` has to be stated — never assumed — because it
  decides whether comments, personalised ads and more are switched off.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from datetime import UTC, datetime, timedelta
from enum import StrEnum

MAX_TITLE_CHARS = 100
MAX_DESCRIPTION_BYTES = 5000
MAX_TAGS_CHARS = 500
MIN_SCHEDULE_LEAD = timedelta(minutes=15)
MAX_SCHEDULE_AHEAD = timedelta(days=365)
# YouTube category ids: 1 = Film & Animation.
DEFAULT_CATEGORY_ID = "1"


class YoutubePrivacy(StrEnum):
    PRIVATE = "private"
    UNLISTED = "unlisted"
    PUBLIC = "public"

    @classmethod
    def parse(cls, raw: object) -> YoutubePrivacy | None:
        try:
            return cls(str(raw))
        except ValueError:
            return None


@dataclass(frozen=True)
class YoutubeUpload:
    title: str
    description: str
    tags: tuple[str, ...]
    privacy: YoutubePrivacy
    made_for_kids: bool
    # Go public at this moment. Only valid for a private video; YouTube makes it
    # public itself, so the app does not need to be open.
    publish_at: datetime | None = None
    category_id: str = DEFAULT_CATEGORY_ID


def parse_publish_at(raw: object) -> datetime | None:
    """An RFC 3339 / ISO-8601 time as UTC, or None when blank or malformed. A
    time without a zone is rejected (it would be ambiguous), so this returns None."""
    text = str(raw or "").strip()
    if not text:
        return None
    try:
        value = datetime.fromisoformat(text.replace("Z", "+00:00"))
    except ValueError:
        return None
    if value.tzinfo is None:
        return None
    return value.astimezone(UTC)


def upload_problem(upload: YoutubeUpload, now: datetime) -> str | None:
    """Why [upload] can't be sent (a message for the creator), or None when fine."""
    title = upload.title.strip()
    if not title:
        return "Write a title first."
    if len(title) > MAX_TITLE_CHARS:
        return f"The title is too long (max {MAX_TITLE_CHARS} characters)."
    if "<" in title + upload.description or ">" in title + upload.description:
        return "YouTube does not allow < or > in the title or description."
    if len(upload.description.encode("utf-8")) > MAX_DESCRIPTION_BYTES:
        return f"The description is too long (max {MAX_DESCRIPTION_BYTES} bytes)."
    if sum(len(t) for t in upload.tags) + len(upload.tags) > MAX_TAGS_CHARS:
        return f"Too many tags (max {MAX_TAGS_CHARS} characters in total)."
    if upload.publish_at is not None:
        if upload.privacy is not YoutubePrivacy.PRIVATE:
            return "A scheduled video must be uploaded as private; YouTube then publishes it."
        if upload.publish_at < now + MIN_SCHEDULE_LEAD:
            return "Schedule it at least 15 minutes from now."
        if upload.publish_at > now + MAX_SCHEDULE_AHEAD:
            return "Schedule it within a year from now."
    return None


@dataclass(frozen=True)
class YoutubeAccount:
    """The creator's linked channel. The refresh token never leaves the server."""

    uid: str
    refresh_token: str = field(repr=False)
    connected_at: float = 0.0  # epoch seconds


@dataclass(frozen=True)
class UploadedVideo:
    video_id: str
    privacy_status: str  # what YouTube actually set (an unaudited app is forced private)
    publish_at: str | None
    upload_status: str = ""

    @property
    def url(self) -> str:
        return f"https://youtu.be/{self.video_id}"

    def to_contract(self) -> dict[str, object]:
        return {
            "videoId": self.video_id,
            "url": self.url,
            "privacyStatus": self.privacy_status,
            "publishAt": self.publish_at,
            "uploadStatus": self.upload_status,
        }


class YoutubeAuthError(Exception):
    """Google no longer accepts the saved link (revoked, expired): reconnect."""


class YoutubeQuotaError(Exception):
    """The daily upload allowance is used up."""


@dataclass(frozen=True)
class YoutubeConfig:
    state_secret: str
    # Where the finished videos live, e.g. "https://storage.googleapis.com/<bucket>/outputs/".
    # Only a file under it, named for the project, may be published.
    outputs_prefix: str
