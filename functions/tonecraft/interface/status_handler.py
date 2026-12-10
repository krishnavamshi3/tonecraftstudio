"""Framework-agnostic handler for GET /status.

Returns (http_status, body) so it is unit-testable without Firebase. main.py
adapts it to a Firebase https function. Long-running capabilities will add
handlers that verify the Firebase ID token + allowlist before doing work.
"""

from __future__ import annotations

from ..container import Container
from ..domain.failures import Failure
from ..domain.result import fold


def handle_status(container: Container) -> tuple[int, dict[str, object]]:
    result = container.get_status_use_case().execute()
    return fold(
        result,
        lambda f: (_error(f)),
        lambda status: (200, status.to_contract()),
    )


def _error(failure: Failure) -> tuple[int, dict[str, object]]:
    return failure.http_status, {"error": failure.message, "code": failure.code}
