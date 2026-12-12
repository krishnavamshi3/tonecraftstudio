"""Firestore fixed-window usage counter (UsageCounterPort). Lazy Firebase import.

One doc per (scope, window-bucket) in `rateLimits/`, so the counter is shared
across all function instances — a cold start or a second instance does not reset
or fork the count, which is what makes a *global* cap meaningful. The reserve is
a Firestore transaction (read count, refuse if full, else increment) so
concurrent calls cannot both slip past the last slot.

`bucketIndex = now_epoch // window_seconds` aligns the window; the doc stores
`expiresAt` so a Firestore TTL policy on that field can reap stale buckets (no
cleanup code here). Server-only writer (Admin SDK bypasses rules); firestore.rules
denies all client access to `rateLimits`.
"""

from __future__ import annotations

from datetime import UTC, datetime, timedelta
from typing import Any

from ...domain.ports import ReserveResult, UsageCounterPort


def _bucket_id(scope: str, window_seconds: int, now_epoch: int) -> str:
    return f"{scope}|w{window_seconds}|b{now_epoch // window_seconds}"


class FirestoreUsageCounter(UsageCounterPort):
    def __init__(self, db: Any = None) -> None:
        self._db = db

    def try_reserve(
        self, scope: str, limit: int, window_seconds: int, now_epoch: int
    ) -> ReserveResult:
        from firebase_admin import firestore  # lazy

        db = self._db or firestore.client()
        bucket = _bucket_id(scope, window_seconds, now_epoch)
        doc_ref = db.collection("rateLimits").document(bucket)
        # Seconds until this fixed window rolls over (reset point for retry hints).
        window_end = ((now_epoch // window_seconds) + 1) * window_seconds
        retry_after = max(1, window_end - now_epoch)
        expires_at = datetime.now(UTC) + timedelta(seconds=window_seconds + 60)

        transaction = db.transaction()

        @firestore.transactional  # type: ignore[misc]
        def _reserve(txn: Any) -> bool:
            snapshot = doc_ref.get(transaction=txn)
            current = 0
            if snapshot.exists:
                data = snapshot.to_dict() or {}
                raw = data.get("count", 0)
                if isinstance(raw, (int, float)):
                    current = int(raw)
            if current + 1 > limit:
                return False
            txn.set(
                doc_ref,
                {
                    "count": current + 1,
                    "scope": scope,
                    "expiresAt": expires_at,
                },
            )
            return True

        allowed = bool(_reserve(transaction))
        return ReserveResult(
            allowed=allowed,
            retry_after_seconds=0 if allowed else retry_after,
        )
