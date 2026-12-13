"""OIDC identity tokens for calling the private Cloud Run render service.

On Cloud Functions / Cloud Run the runtime service account mints a Google-signed
ID token whose audience is the render service URL; Cloud Run verifies it against
`roles/run.invoker`. Tokens last ~1h, so they are cached and refreshed early.
Outside Google's runtime (emulator, local) there is no metadata server, so the
provider is not used (see Container) and the service URL is normally empty.
"""

from __future__ import annotations

import time
from collections.abc import Callable

_REFRESH_BEFORE_EXPIRY_SEC = 300
_TOKEN_TTL_SEC = 3600


def make_oidc_token_provider(
    fetch: Callable[[str], str] | None = None,
    *,
    clock: Callable[[], float] = time.time,
) -> Callable[[str], str]:
    """Return `token_for(audience)` with a per-audience cache.

    `fetch(audience)` mints a fresh token; it defaults to google-auth's
    metadata-server flow and is injectable for tests.
    """
    cache: dict[str, tuple[str, float]] = {}

    def _default_fetch(audience: str) -> str:
        import google.auth.transport.requests as ga_requests  # noqa: PLC0415
        from google.oauth2 import id_token  # noqa: PLC0415

        return str(id_token.fetch_id_token(ga_requests.Request(), audience))

    minter = fetch or _default_fetch

    def token_for(audience: str) -> str:
        now = clock()
        hit = cache.get(audience)
        if hit is not None and now < hit[1]:
            return hit[0]
        token = minter(audience)
        cache[audience] = (token, now + _TOKEN_TTL_SEC - _REFRESH_BEFORE_EXPIRY_SEC)
        return token

    return token_for
