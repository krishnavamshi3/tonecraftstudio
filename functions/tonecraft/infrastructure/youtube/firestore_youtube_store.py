"""Server-side YouTube state in Firestore (lazy Firebase import).

* ``youtubeAccounts/{uid}`` — the refresh token. **Server only**: the rules deny
  every client read and write, and the token is never returned by any endpoint.
* ``projects/{projectId}/publishing/youtube`` — what was published (the creator can
  read it; only the server writes it).
"""

from __future__ import annotations

from typing import Any

from ...domain.entities.youtube import YoutubeAccount
from ...domain.ports import YoutubeStorePort


class FirestoreYoutubeStore(YoutubeStorePort):
    def __init__(self, db: Any = None) -> None:
        self._db = db

    def _client(self) -> Any:
        from firebase_admin import firestore  # lazy

        return self._db or firestore.client()

    def get_account(self, uid: str) -> YoutubeAccount | None:
        snap = self._client().collection("youtubeAccounts").document(uid).get()
        if not snap.exists:
            return None
        data = snap.to_dict() or {}
        token = str(data.get("refreshToken") or "")
        if not token:
            return None
        return YoutubeAccount(
            uid=uid, refresh_token=token, connected_at=float(data.get("connectedAt") or 0.0)
        )

    def save_account(self, account: YoutubeAccount) -> None:
        self._client().collection("youtubeAccounts").document(account.uid).set(
            {"refreshToken": account.refresh_token, "connectedAt": account.connected_at}
        )

    def delete_account(self, uid: str) -> None:
        self._client().collection("youtubeAccounts").document(uid).delete()

    def project_owner(self, project_id: str) -> str | None:
        snap = self._client().collection("projects").document(project_id).get()
        if not snap.exists:
            return None
        owner = (snap.to_dict() or {}).get("ownerId")
        return str(owner) if owner else None

    def save_publication(self, uid: str, project_id: str, record: dict[str, object]) -> None:
        (
            self._client()
            .collection("projects")
            .document(project_id)
            .collection("publishing")
            .document("youtube")
            .set({**record, "ownerId": uid})
        )
