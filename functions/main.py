"""Firebase Cloud Functions entrypoint (Python, gen2).

Each exported symbol becomes a function. Handlers live in tonecraft/interface and
are framework-agnostic; this file only adapts them to Firebase request/response.
"""

from __future__ import annotations

import json

import firebase_admin
from firebase_functions import https_fn, options

from tonecraft.container import build_container
from tonecraft.interface.admin_handler import handle_admin_allowlist
from tonecraft.interface.assembly_handler import handle_assemble_video
from tonecraft.interface.audio_handler import (
    handle_audio_probe,
    handle_generate_song,
    handle_generate_voiceover,
)
from tonecraft.interface.auth import bearer_token
from tonecraft.interface.characters_handler import handle_characters_generate
from tonecraft.interface.direct_scenes_handler import handle_direct_scenes
from tonecraft.interface.frames_handler import handle_generate_frame
from tonecraft.interface.scene_video_handler import handle_generate_scene
from tonecraft.interface.scenes_handler import handle_recommend_scenes
from tonecraft.interface.scripts_handler import handle_generate_script
from tonecraft.interface.status_handler import handle_status
from tonecraft.interface.transcription_handler import handle_transcribe_song

options.set_global_options(region="us-central1")

if not firebase_admin._apps:  # idempotent across warm invocations
    firebase_admin.initialize_app()


@https_fn.on_request()
def status(req: https_fn.Request) -> https_fn.Response:
    """GET /status — studio health + active models (docs/API_CONTRACT.md §1)."""
    code, payload = handle_status(build_container())
    return https_fn.Response(
        json.dumps(payload),
        status=code,
        mimetype="application/json",
    )


@https_fn.on_request()
def characters_generate(req: https_fn.Request) -> https_fn.Response:
    """POST characters_generate — AI character reference art (docs/API_CONTRACT.md).

    Verifies the Firebase ID token + allowlist, then generates, stores, and bills.
    """
    if req.method != "POST":
        return https_fn.Response(
            json.dumps({"error": "Method not allowed.", "code": "validation"}),
            status=405,
            mimetype="application/json",
        )
    body = req.get_json(silent=True) or {}
    code, payload = handle_characters_generate(
        build_container(), bearer_token(req.headers), body
    )
    return https_fn.Response(
        json.dumps(payload),
        status=code,
        mimetype="application/json",
    )


@https_fn.on_request()
def admin_allowlist(req: https_fn.Request) -> https_fn.Response:
    """GET/POST/DELETE admin_allowlist — admin-only allowlist management.

    GET lists approved users; POST upserts {email, role, active?, note?};
    DELETE removes {email}. Admin-gated (docs/API_CONTRACT.md).
    """
    body = req.get_json(silent=True) or {}
    code, payload = handle_admin_allowlist(
        build_container(), req.method, bearer_token(req.headers), body
    )
    return https_fn.Response(
        json.dumps(payload),
        status=code,
        mimetype="application/json",
    )


@https_fn.on_request()
def transcribe_song(req: https_fn.Request) -> https_fn.Response:
    """POST transcribe_song — timestamped lyric transcription (docs/API_CONTRACT.md).

    Body: { audio: { url, mimeType, durationSec, originalName? }, title?, projectId? }.
    Verifies the Firebase ID token + allowlist, reads the audio, runs the two-step
    Gemini transcription, and records a ledger entry.
    """
    if req.method != "POST":
        return https_fn.Response(
            json.dumps({"error": "Method not allowed.", "code": "validation_error"}),
            status=405,
            mimetype="application/json",
        )
    body = req.get_json(silent=True) or {}
    code, payload = handle_transcribe_song(
        build_container(), bearer_token(req.headers), body
    )
    return https_fn.Response(
        json.dumps(payload),
        status=code,
        mimetype="application/json",
    )


@https_fn.on_request()
def generate_script(req: https_fn.Request) -> https_fn.Response:
    """POST generate_script — AI song lyrics or story script (docs/API_CONTRACT.md).

    Body: { docType: 'lyric'|'storyscript', agentModel?, userNotes?, projectId?,
    project: {title, concept, visualStyle, targetAge, vocalMode}, characters: [...] }.
    """
    if req.method != "POST":
        return https_fn.Response(
            json.dumps({"error": "Method not allowed.", "code": "validation_error"}),
            status=405,
            mimetype="application/json",
        )
    body = req.get_json(silent=True) or {}
    code, payload = handle_generate_script(
        build_container(), bearer_token(req.headers), body
    )
    return https_fn.Response(
        json.dumps(payload),
        status=code,
        mimetype="application/json",
    )


@https_fn.on_request()
def audio_probe(req: https_fn.Request) -> https_fn.Response:
    """POST audio_probe — ffprobe metadata for an uploaded audio asset.

    Body: { url, mimeType? }. Client uploads to Storage first, then calls this to
    fill in durationSec/sampleRate/channels for the project's AudioAsset.
    """
    if req.method != "POST":
        return https_fn.Response(
            json.dumps({"error": "Method not allowed.", "code": "validation_error"}),
            status=405,
            mimetype="application/json",
        )
    body = req.get_json(silent=True) or {}
    code, payload = handle_audio_probe(
        build_container(), bearer_token(req.headers), body
    )
    return https_fn.Response(
        json.dumps(payload),
        status=code,
        mimetype="application/json",
    )


@https_fn.on_request()
def generate_song(req: https_fn.Request) -> https_fn.Response:
    """POST generate_song — Lyria song from lyrics (docs/API_CONTRACT.md).

    Body: { lyrics, songLength?: 'clip'|'full_track', style?, projectId?, title? }.
    """
    if req.method != "POST":
        return https_fn.Response(
            json.dumps({"error": "Method not allowed.", "code": "validation_error"}),
            status=405,
            mimetype="application/json",
        )
    body = req.get_json(silent=True) or {}
    code, payload = handle_generate_song(
        build_container(), bearer_token(req.headers), body
    )
    return https_fn.Response(
        json.dumps(payload), status=code, mimetype="application/json"
    )


@https_fn.on_request()
def generate_voiceover(req: https_fn.Request) -> https_fn.Response:
    """POST generate_voiceover — TTS story voice-over (docs/API_CONTRACT.md).

    Body: { scriptText, voiceName?, multiSpeaker?, projectId?, title? }.
    """
    if req.method != "POST":
        return https_fn.Response(
            json.dumps({"error": "Method not allowed.", "code": "validation_error"}),
            status=405,
            mimetype="application/json",
        )
    body = req.get_json(silent=True) or {}
    code, payload = handle_generate_voiceover(
        build_container(), bearer_token(req.headers), body
    )
    return https_fn.Response(
        json.dumps(payload), status=code, mimetype="application/json"
    )


@https_fn.on_request()
def recommend_scenes(req: https_fn.Request) -> https_fn.Response:
    """POST recommend_scenes — AI director scene timeline (docs/API_CONTRACT.md).

    Body: { productionFlow, audio: { url, mimeType, durationSec }, scriptText?,
    transcriptText?, concept?, visualStyle?, targetAge?, vocalMode?,
    castCharacterIds?, characters?, title?, agentModel?, projectId? }.
    """
    if req.method != "POST":
        return https_fn.Response(
            json.dumps({"error": "Method not allowed.", "code": "validation_error"}),
            status=405,
            mimetype="application/json",
        )
    body = req.get_json(silent=True) or {}
    code, payload = handle_recommend_scenes(
        build_container(), bearer_token(req.headers), body
    )
    return https_fn.Response(
        json.dumps(payload), status=code, mimetype="application/json"
    )


@https_fn.on_request()
def direct_scenes(req: https_fn.Request) -> https_fn.Response:
    """POST direct_scenes — Project Director Agent over an existing timeline
    (docs/API_CONTRACT.md).

    Body: { scope?: 'all'|'single', targetSceneId?, customInstruction?,
    agentModel?, projectId?, scenes: [ScenePlan], project?: { title, visualStyle,
    targetAge, concept, vocalMode, castCharacterIds, agentMemory }, characters? }.
    """
    if req.method != "POST":
        return https_fn.Response(
            json.dumps({"error": "Method not allowed.", "code": "validation_error"}),
            status=405,
            mimetype="application/json",
        )
    body = req.get_json(silent=True) or {}
    code, payload = handle_direct_scenes(
        build_container(), bearer_token(req.headers), body
    )
    return https_fn.Response(
        json.dumps(payload), status=code, mimetype="application/json"
    )


@https_fn.on_request()
def generate_frame(req: https_fn.Request) -> https_fn.Response:
    """POST generate_frame — scene starting keyframe (docs/API_CONTRACT.md).

    Body: { tier?: 'draft'|'final', scene: ScenePlan, previousScene?, aspectRatio?,
    imageModel?, imageSize?, repromptInstruction?, useCurrentFrameAsBase?,
    visualStyle?, projectTitle?, agentMemory?, characters?, projectId? }.
    """
    if req.method != "POST":
        return https_fn.Response(
            json.dumps({"error": "Method not allowed.", "code": "validation_error"}),
            status=405,
            mimetype="application/json",
        )
    body = req.get_json(silent=True) or {}
    code, payload = handle_generate_frame(
        build_container(), bearer_token(req.headers), body
    )
    return https_fn.Response(
        json.dumps(payload), status=code, mimetype="application/json"
    )


@https_fn.on_request()
def generate_scene(req: https_fn.Request) -> https_fn.Response:
    """POST generate_scene — per-scene video clip (docs/API_CONTRACT.md).

    Body: { scene: ScenePlan, previousScene?, aspectRatio?, resolution?,
    videoModel?, visualStyle?, projectTitle?, agentMemory?, characters?,
    projectId? }.
    """
    if req.method != "POST":
        return https_fn.Response(
            json.dumps({"error": "Method not allowed.", "code": "validation_error"}),
            status=405,
            mimetype="application/json",
        )
    body = req.get_json(silent=True) or {}
    code, payload = handle_generate_scene(
        build_container(), bearer_token(req.headers), body
    )
    return https_fn.Response(
        json.dumps(payload), status=code, mimetype="application/json"
    )


@https_fn.on_request(timeout_sec=540, memory=options.MemoryOption.GB_2)
def assemble_video(req: https_fn.Request) -> https_fn.Response:
    """POST assemble_video — stitch approved scene clips + master audio into one
    finished MP4 (16:9 long or 9:16 Shorts), optional burned-in subtitles
    (docs/API_CONTRACT.md).

    Body: { format: '16:9'|'9:16', audio: { url }, scenes: [ScenePlan],
    characters?, burnSubtitles?, upscale1080p?, allowAnimaticFallback?,
    shortsMode?, projectId?, projectTitle? }. FFmpeg assembly runs on the Cloud
    Run render image; on the Functions runtime it returns ffmpeg_unavailable.
    """
    if req.method != "POST":
        return https_fn.Response(
            json.dumps({"error": "Method not allowed.", "code": "validation_error"}),
            status=405,
            mimetype="application/json",
        )
    body = req.get_json(silent=True) or {}
    code, payload = handle_assemble_video(
        build_container(), bearer_token(req.headers), body
    )
    return https_fn.Response(
        json.dumps(payload), status=code, mimetype="application/json"
    )


# Future functions (characters_list, ...) are added here, each delegating to a
# handler that verifies the Firebase ID token + allowlist.
