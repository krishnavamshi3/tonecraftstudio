"""HTTP entrypoint for the Cloud Run ffmpeg render service (ADR-0002).

Routes:
- ``GET  /healthz``  -> 200 ``ok`` (startup/liveness probe).
- ``POST /assemble`` -> reconstruct the AssemblySpec from the posted wire JSON
  (see ``tonecraft/infrastructure/media/assembly_wire.py``), run
  ``FfmpegMediaAssembler``, and return the rendered MP4 as the raw response body.

Only the pure media-assembly package is imported, so no Firebase/AI SDK touches
the render path. Run behind gunicorn (see the Dockerfile); ``app`` is the WSGI
callable.
"""

from __future__ import annotations

import json
import logging

from flask import Flask, Response, request

from tonecraft.infrastructure.media.assembly_wire import payload_to_spec
from tonecraft.infrastructure.media.ffmpeg_assembler import FfmpegMediaAssembler

app = Flask(__name__)
_assembler = FfmpegMediaAssembler()
_log = logging.getLogger("tonecraft.render")


@app.get("/healthz")
def healthz() -> Response:
    return Response("ok", status=200, mimetype="text/plain")


@app.post("/assemble")
def assemble() -> Response:
    payload = request.get_json(silent=True)
    if not isinstance(payload, dict):
        return _error("Request body must be a JSON object.", 400)

    try:
        spec = payload_to_spec(payload)
    except ValueError as exc:
        return _error(str(exc), 400)

    try:
        video = _assembler.assemble(spec)
    except Exception:  # noqa: BLE001 - any render failure is a 500, logged below
        _log.exception("ffmpeg assembly failed")
        return _error("Assembly failed during rendering.", 500)

    return Response(video.data, status=200, mimetype=video.mime_type)


def _error(message: str, status: int) -> Response:
    return Response(
        json.dumps({"error": message}),
        status=status,
        mimetype="application/json",
    )


if __name__ == "__main__":  # local dev convenience; prod runs under gunicorn
    import os

    app.run(host="0.0.0.0", port=int(os.environ.get("PORT", "8080")))  # noqa: S104
