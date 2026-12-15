"""In-memory YouTube adapters for tests and the emulator."""

from __future__ import annotations

from ...domain.entities.youtube import UploadedVideo, YoutubeAccount, YoutubeUpload
from ...domain.ports import YoutubeOAuthPort, YoutubeStorePort, YoutubeUploadPort


class FakeYoutubeOAuth(YoutubeOAuthPort):
    def __init__(self, *, token: str = "refresh-token-1", fail: bool = False) -> None:
        self._token = token
        self._fail = fail
        self.revoked: list[str] = []
        self.last_state: str | None = None

    def authorization_url(self, state: str) -> str:
        self.last_state = state
        return f"https://accounts.example/consent?state={state}"

    def exchange_code(self, code: str) -> str:
        if self._fail:
            raise RuntimeError("exchange failed")
        return self._token

    def revoke(self, refresh_token: str) -> None:
        self.revoked.append(refresh_token)


class FakeYoutubeUploader(YoutubeUploadPort):
    def __init__(self, *, error: Exception | None = None, privacy: str | None = None) -> None:
        self._error = error
        self._privacy = privacy
        self.calls: list[tuple[str, int, YoutubeUpload]] = []

    def upload(
        self,
        refresh_token: str,
        video: bytes,
        mime_type: str,
        meta: YoutubeUpload,
        thumbnail: bytes | None = None,
    ) -> UploadedVideo:
        if self._error is not None:
            raise self._error
        self.calls.append((refresh_token, len(video), meta))
        return UploadedVideo(
            video_id="vid123",
            privacy_status=self._privacy or meta.privacy.value,
            publish_at=meta.publish_at.isoformat() if meta.publish_at else None,
            upload_status="uploaded",
        )


class InMemoryYoutubeStore(YoutubeStorePort):
    def __init__(self, owners: dict[str, str] | None = None) -> None:
        self.accounts: dict[str, YoutubeAccount] = {}
        self.owners = owners or {}
        self.publications: list[tuple[str, str, dict[str, object]]] = []

    def get_account(self, uid: str) -> YoutubeAccount | None:
        return self.accounts.get(uid)

    def save_account(self, account: YoutubeAccount) -> None:
        self.accounts[account.uid] = account

    def delete_account(self, uid: str) -> None:
        self.accounts.pop(uid, None)

    def project_owner(self, project_id: str) -> str | None:
        return self.owners.get(project_id)

    def save_publication(self, uid: str, project_id: str, record: dict[str, object]) -> None:
        self.publications.append((uid, project_id, record))
