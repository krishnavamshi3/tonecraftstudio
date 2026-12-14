"""Google OAuth 2.0 (web-server flow) for the YouTube *upload* scope only.

Least privilege: ``youtube.upload`` lets the app add videos and nothing else (it
can't read, edit or delete anything on the channel). ``access_type=offline`` +
``prompt=consent`` makes Google return a refresh token every time, so a repeat
connect always works. Secrets come from the environment and are never logged.
"""

from __future__ import annotations

import json
import urllib.parse

from ...domain.entities.youtube import YoutubeAuthError
from ...domain.ports import YoutubeOAuthPort
from .http import HttpTransport

SCOPE = "https://www.googleapis.com/auth/youtube.upload"
AUTH_URL = "https://accounts.google.com/o/oauth2/v2/auth"
TOKEN_URL = "https://oauth2.googleapis.com/token"
REVOKE_URL = "https://oauth2.googleapis.com/revoke"
_FORM = {"Content-Type": "application/x-www-form-urlencoded"}


class GoogleYoutubeOAuth(YoutubeOAuthPort):
    def __init__(
        self, client_id: str, client_secret: str, redirect_uri: str, http: HttpTransport
    ) -> None:
        self._id = client_id
        self._secret = client_secret
        self._redirect = redirect_uri
        self._http = http

    def authorization_url(self, state: str) -> str:
        query = urllib.parse.urlencode(
            {
                "client_id": self._id,
                "redirect_uri": self._redirect,
                "response_type": "code",
                "scope": SCOPE,
                "access_type": "offline",
                "prompt": "consent",
                "include_granted_scopes": "true",
                "state": state,
            }
        )
        return f"{AUTH_URL}?{query}"

    def exchange_code(self, code: str) -> str:
        res = self._http.request(
            "POST",
            TOKEN_URL,
            _FORM,
            urllib.parse.urlencode(
                {
                    "code": code,
                    "client_id": self._id,
                    "client_secret": self._secret,
                    "redirect_uri": self._redirect,
                    "grant_type": "authorization_code",
                }
            ).encode(),
        )
        if res.status != 200:
            raise YoutubeAuthError(f"code exchange failed ({res.status})")
        return str(json.loads(res.body or b"{}").get("refresh_token") or "")

    def revoke(self, refresh_token: str) -> None:
        self._http.request(
            "POST", REVOKE_URL, _FORM, urllib.parse.urlencode({"token": refresh_token}).encode()
        )
