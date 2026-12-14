"""YouTube Data API v3 ``videos.insert`` (resumable upload) for one channel.

Flow: refresh token → short-lived access token → start a resumable session with the
metadata → send the bytes. The metadata sets ``privacyStatus`` (and ``publishAt``
for a scheduled video, which YouTube requires to be ``private``) and the explicit
``selfDeclaredMadeForKids`` flag. Errors are mapped: a refused refresh token is
``YoutubeAuthError``; an exhausted allowance is ``YoutubeQuotaError``.
"""

from __future__ import annotations

import json
import urllib.parse

from ...domain.entities.youtube import (
    UploadedVideo,
    YoutubeAuthError,
    YoutubeQuotaError,
    YoutubeUpload,
)
from ...domain.ports import YoutubeUploadPort
from .google_oauth import TOKEN_URL
from .http import HttpResponse, HttpTransport

UPLOAD_URL = "https://www.googleapis.com/upload/youtube/v3/videos"
_FORM = {"Content-Type": "application/x-www-form-urlencoded"}


def build_metadata(meta: YoutubeUpload) -> dict[str, object]:
    status: dict[str, object] = {
        "privacyStatus": meta.privacy.value,
        "selfDeclaredMadeForKids": meta.made_for_kids,
        "embeddable": True,
    }
    if meta.publish_at is not None:
        status["publishAt"] = meta.publish_at.strftime("%Y-%m-%dT%H:%M:%SZ")
    snippet: dict[str, object] = {
        "title": meta.title,
        "description": meta.description,
        "categoryId": meta.category_id,
    }
    if meta.tags:
        snippet["tags"] = list(meta.tags)
    return {"snippet": snippet, "status": status}


def _is_quota(res: HttpResponse) -> bool:
    limited = (b"quotaExceeded", b"uploadLimitExceeded", b"dailyLimitExceeded")
    return res.status == 403 and any(marker in res.body for marker in limited)


class GoogleYoutubeUploader(YoutubeUploadPort):
    def __init__(
        self, client_id: str, client_secret: str, http: HttpTransport
    ) -> None:
        self._id = client_id
        self._secret = client_secret
        self._http = http

    def upload(
        self,
        refresh_token: str,
        video: bytes,
        mime_type: str,
        meta: YoutubeUpload,
        thumbnail: bytes | None = None,
    ) -> UploadedVideo:
        access = self._access_token(refresh_token)
        auth = {"Authorization": f"Bearer {access}"}

        query = urllib.parse.urlencode({"uploadType": "resumable", "part": "snippet,status"})
        init = self._http.request(
            "POST",
            f"{UPLOAD_URL}?{query}",
            {
                **auth,
                "Content-Type": "application/json; charset=UTF-8",
                "X-Upload-Content-Type": mime_type,
                "X-Upload-Content-Length": str(len(video)),
            },
            json.dumps(build_metadata(meta)).encode(),
        )
        self._raise_for(init)
        session = init.headers.get("location", "")
        if not session:
            raise RuntimeError("YouTube gave no upload session")

        done = self._http.request(
            "PUT", session, {**auth, "Content-Type": mime_type}, video
        )
        self._raise_for(done)
        data = json.loads(done.body or b"{}")
        status = data.get("status") or {}
        return UploadedVideo(
            video_id=str(data.get("id") or ""),
            privacy_status=str(status.get("privacyStatus") or ""),
            publish_at=status.get("publishAt"),
            upload_status=str(status.get("uploadStatus") or ""),
        )

    def _access_token(self, refresh_token: str) -> str:
        res = self._http.request(
            "POST",
            TOKEN_URL,
            _FORM,
            urllib.parse.urlencode(
                {
                    "client_id": self._id,
                    "client_secret": self._secret,
                    "refresh_token": refresh_token,
                    "grant_type": "refresh_token",
                }
            ).encode(),
        )
        if res.status in (400, 401):  # invalid_grant: revoked or expired
            raise YoutubeAuthError("refresh token rejected")
        if res.status != 200:
            raise RuntimeError(f"token refresh failed ({res.status})")
        token = str(json.loads(res.body or b"{}").get("access_token") or "")
        if not token:
            raise RuntimeError("no access token returned")
        return token

    @staticmethod
    def _raise_for(res: HttpResponse) -> None:
        if res.status in (200, 201):
            return
        if _is_quota(res):
            raise YoutubeQuotaError("upload allowance used up")
        if res.status == 401:
            raise YoutubeAuthError("access token rejected")
        raise RuntimeError(f"YouTube returned {res.status}: {res.body[:300]!r}")
