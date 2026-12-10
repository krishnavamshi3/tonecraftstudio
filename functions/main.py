"""Firebase Cloud Functions entrypoint (Python, gen2).

Each exported symbol becomes a function. Handlers live in tonecraft/interface and
are framework-agnostic; this file only adapts them to Firebase request/response.
"""

from __future__ import annotations

import json

from firebase_functions import https_fn, options

from tonecraft.container import build_container
from tonecraft.interface.status_handler import handle_status

options.set_global_options(region="us-central1")


@https_fn.on_request()
def status(req: https_fn.Request) -> https_fn.Response:
    """GET /status — studio health + active models (docs/API_CONTRACT.md §1)."""
    code, payload = handle_status(build_container())
    return https_fn.Response(
        json.dumps(payload),
        status=code,
        mimetype="application/json",
    )


# Future functions (characters_list, project_recommend_scenes, ...) are added here,
# each delegating to a handler that verifies the Firebase ID token + allowlist.
