"""Link a YouTube channel and publish a finished video to it.

Five small use cases share one config:

* **connect** — returns Google's consent URL for the signed-in creator;
* **complete OAuth** — the browser lands on the callback with a code; the signed
  ``state`` says who started it; the refresh token is stored *server-side only*;
* **status** / **disconnect** — is a channel linked; unlink (and revoke) it;
* **publish** — validate, check the project is theirs and the video is one of our
  own exports, upload (optionally scheduled), and record the result.

Nothing is ever published publicly unless the creator asks for it: the app's
default is a private upload. Whatever YouTube actually set comes back in the result
(an API project that hasn't passed YouTube's compliance audit is forced to private).
"""

from __future__ import annotations

import logging
from dataclasses import dataclass
from datetime import UTC, datetime

from ...domain.entities.authenticated_user import AuthenticatedUser
from ...domain.entities.youtube import (
    UploadedVideo,
    YoutubeAccount,
    YoutubeAuthError,
    YoutubeConfig,
    YoutubePrivacy,
    YoutubeQuotaError,
    YoutubeUpload,
    parse_publish_at,
    upload_problem,
)
from ...domain.failures import (
    AuthFailure,
    PermissionFailure,
    ProviderFailure,
    RateLimitFailure,
    ValidationFailure,
)
from ...domain.oauth_state import make_state, read_state
from ...domain.ports import (
    MediaFetchPort,
    YoutubeOAuthPort,
    YoutubeStorePort,
    YoutubeUploadPort,
)
from ...domain.result import Err, Ok, Result

_log = logging.getLogger(__name__)

MAX_VIDEO_BYTES = 256 * 1024 * 1024  # YouTube accepts far more; this protects memory


def own_output_problem(config: YoutubeConfig, project_id: str, url: str) -> str | None:
    """Why [url] isn't one of this project's own exported videos (None when it is)."""
    prefix = config.outputs_prefix
    if not prefix or not url.startswith(prefix):
        return "That is not a video exported from this studio."
    name = url[len(prefix) :]
    if "/" in name or ".." in name or not name.startswith(f"{project_id}_"):
        return "That video does not belong to this project."
    return None


class ConnectYoutubeUseCase:
    def __init__(self, oauth: YoutubeOAuthPort, config: YoutubeConfig) -> None:
        self._oauth = oauth
        self._config = config

    def execute(self, user: AuthenticatedUser) -> Result[str]:
        if not self._config.state_secret:
            return Err(
                ValidationFailure(
                    "YouTube publishing is not set up on this server yet.",
                    code="youtube_not_configured",
                )
            )
        return Ok(self._oauth.authorization_url(make_state(self._config.state_secret, user.uid)))


class CompleteYoutubeOAuthUseCase:
    def __init__(
        self, oauth: YoutubeOAuthPort, store: YoutubeStorePort, config: YoutubeConfig
    ) -> None:
        self._oauth = oauth
        self._store = store
        self._config = config

    def execute(self, code: str, state: str, *, now: float | None = None) -> Result[str]:
        uid = read_state(self._config.state_secret, state, now=now)
        if uid is None:
            return Err(AuthFailure("This link has expired. Start again from the app."))
        if not code.strip():
            return Err(ValidationFailure("Google did not return an authorisation code."))
        try:
            token = self._oauth.exchange_code(code.strip())
        except Exception:  # noqa: BLE001 - never leak provider detail to the browser
            _log.exception("youtube code exchange failed")
            return Err(ProviderFailure("Google refused the sign-in. Please try again."))
        if not token:
            return Err(
                ProviderFailure(
                    "Google did not grant long-term access. Remove ToneCraft from your "
                    "Google account's third-party access and connect again."
                )
            )
        t = now if now is not None else datetime.now(UTC).timestamp()
        self._store.save_account(YoutubeAccount(uid=uid, refresh_token=token, connected_at=t))
        return Ok(uid)


class GetYoutubeStatusUseCase:
    def __init__(self, store: YoutubeStorePort, config: YoutubeConfig) -> None:
        self._store = store
        self._config = config

    def execute(self, user: AuthenticatedUser) -> Result[dict[str, object]]:
        account = self._store.get_account(user.uid)
        return Ok(
            {
                "configured": bool(self._config.state_secret),
                "connected": account is not None,
                "connectedAt": account.connected_at if account else None,
            }
        )


class DisconnectYoutubeUseCase:
    def __init__(self, oauth: YoutubeOAuthPort, store: YoutubeStorePort) -> None:
        self._oauth = oauth
        self._store = store

    def execute(self, user: AuthenticatedUser) -> Result[None]:
        account = self._store.get_account(user.uid)
        if account is not None:
            try:
                self._oauth.revoke(account.refresh_token)
            except Exception:  # noqa: BLE001 - unlinking must still succeed
                _log.warning("youtube token revoke failed (continuing)")
        self._store.delete_account(user.uid)
        return Ok(None)


@dataclass(frozen=True)
class PublishRequest:
    project_id: str
    video_url: str
    title: str
    description: str = ""
    tags: tuple[str, ...] = ()
    privacy: str = "private"
    made_for_kids: bool | None = None
    publish_at: str = ""


class PublishToYoutubeUseCase:
    def __init__(
        self,
        uploader: YoutubeUploadPort,
        store: YoutubeStorePort,
        media: MediaFetchPort,
        config: YoutubeConfig,
    ) -> None:
        self._uploader = uploader
        self._store = store
        self._media = media
        self._config = config

    def execute(
        self, request: PublishRequest, user: AuthenticatedUser, *, now: datetime | None = None
    ) -> Result[UploadedVideo]:
        if not self._config.state_secret:
            return Err(
                ValidationFailure(
                    "YouTube publishing is not enabled on this server.",
                    code="youtube_not_configured",
                )
            )
        clock = now or datetime.now(UTC)
        checked = self._check(request, clock)
        if isinstance(checked, Err):
            return Err(checked.failure)
        upload = checked.value

        if self._store.project_owner(request.project_id) != user.uid:
            return Err(PermissionFailure("This project belongs to another account."))
        bad = own_output_problem(self._config, request.project_id, request.video_url)
        if bad:
            return Err(ValidationFailure(bad))
        account = self._store.get_account(user.uid)
        if account is None:
            return Err(
                ValidationFailure(
                    "Connect your YouTube channel first.", code="youtube_not_connected"
                )
            )

        try:
            media = self._media.fetch(request.video_url)
        except Exception:  # noqa: BLE001
            return Err(ProviderFailure("The exported video could not be read."))
        if not media.data or len(media.data) > MAX_VIDEO_BYTES:
            return Err(ValidationFailure("The exported video is empty or too large to upload."))

        try:
            uploaded = self._uploader.upload(
                account.refresh_token, media.data, media.mime_type or "video/mp4", upload
            )
        except YoutubeAuthError:
            return Err(
                AuthFailure(
                    "YouTube no longer accepts the saved connection. Connect again.",
                    code="youtube_reauth",
                )
            )
        except YoutubeQuotaError:
            return Err(
                RateLimitFailure(
                    "Today's YouTube upload allowance is used up. Try again tomorrow.",
                    code="youtube_quota",
                )
            )
        except Exception:  # noqa: BLE001 - never leak provider detail
            _log.exception("youtube upload failed")
            return Err(ProviderFailure("YouTube did not accept the upload. Please try again."))

        self._record(user.uid, request, upload, uploaded, clock)
        return Ok(uploaded)

    @staticmethod
    def _check(request: PublishRequest, now: datetime) -> Result[YoutubeUpload]:
        if request.made_for_kids is None:
            return Err(ValidationFailure("Say whether this video is made for kids."))
        privacy = YoutubePrivacy.parse(request.privacy)
        if privacy is None:
            return Err(ValidationFailure("Privacy must be private, unlisted or public."))
        publish_at = parse_publish_at(request.publish_at)
        if request.publish_at.strip() and publish_at is None:
            return Err(
                ValidationFailure("The publish time must be a date and time with a time zone.")
            )
        upload = YoutubeUpload(
            title=request.title.strip(),
            description=request.description.strip(),
            tags=tuple(t.strip() for t in request.tags if t.strip()),
            privacy=privacy,
            made_for_kids=request.made_for_kids,
            publish_at=publish_at,
        )
        problem = upload_problem(upload, now)
        if problem:
            return Err(ValidationFailure(problem))
        return Ok(upload)

    def _record(
        self,
        uid: str,
        request: PublishRequest,
        upload: YoutubeUpload,
        uploaded: UploadedVideo,
        now: datetime,
    ) -> None:
        try:
            self._store.save_publication(
                uid,
                request.project_id,
                {
                    **uploaded.to_contract(),
                    "title": upload.title,
                    "madeForKids": upload.made_for_kids,
                    "requestedPrivacy": upload.privacy.value,
                    "videoUrl": request.video_url,
                    "publishedAt": now.isoformat(),
                },
            )
        except Exception:  # noqa: BLE001 - the video is already up; don't fail the call
            _log.exception("could not record youtube publication")
