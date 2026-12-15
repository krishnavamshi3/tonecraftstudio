"""Firebase Cloud Functions entrypoint (Python, gen2).

Each exported symbol becomes a function. Handlers live in tonecraft/interface and
are framework-agnostic; this file only adapts them to Firebase request/response
and emits one structured request log per call (tonecraft.infrastructure
.observability) for metrics + error budgets.
"""

from __future__ import annotations

import json
import time
from collections.abc import Callable
from typing import Any

import firebase_admin
from firebase_functions import https_fn, options

from tonecraft.container import build_container
from tonecraft.infrastructure.config.env_config import youtube_publishing_enabled
from tonecraft.infrastructure.observability import log_request
from tonecraft.interface.admin_handler import handle_admin_allowlist
from tonecraft.interface.assembly_handler import handle_assemble_video
from tonecraft.interface.audio_handler import (
    handle_audio_probe,
    handle_draft_music_prompt,
    handle_draft_youtube_metadata,
    handle_generate_background_music,
    handle_generate_scene_voiceover,
    handle_generate_song,
    handle_generate_voiceover,
)
from tonecraft.interface.auth import bearer_token
from tonecraft.interface.cast_handler import handle_suggest_cast
from tonecraft.interface.characters_handler import handle_characters_generate
from tonecraft.interface.direct_scenes_handler import handle_direct_scenes
from tonecraft.interface.formats_handler import handle_validate_format
from tonecraft.interface.frames_handler import handle_generate_frame
from tonecraft.interface.ideation_handler import handle_ideate_concept
from tonecraft.interface.scene_video_handler import handle_generate_scene
from tonecraft.interface.scenes_handler import handle_recommend_scenes
from tonecraft.interface.scripts_handler import handle_generate_script
from tonecraft.interface.status_handler import handle_status
from tonecraft.interface.transcription_handler import handle_transcribe_song
from tonecraft.interface.youtube_handler import (
    handle_publish_youtube,
    handle_youtube_callback,
    handle_youtube_connect,
    handle_youtube_disconnect,
    handle_youtube_status,
)

# Bound to every function so build_container() can read it from os.environ in prod
# (Secret Manager). In the emulator it comes from functions/.secret.local or .env.
options.set_global_options(region="us-central1", secrets=["GEMINI_API_KEY"])

if not firebase_admin._apps:  # idempotent across warm invocations
    firebase_admin.initialize_app()

Handler = Callable[[dict[str, Any]], tuple[int, dict[str, object]]]


def _run(
    name: str,
    req: https_fn.Request,
    call: Handler,
    *,
    methods: tuple[str, ...] | None = ("POST",),
) -> https_fn.Response:
    """Time + dispatch a request, emit one structured log, build the Response.

    `methods` gates the HTTP verb (None = accept any, e.g. health). `call`
    receives the parsed JSON body and returns `(status, payload)`.
    """
    start = time.perf_counter()
    if methods is not None and req.method not in methods:
        payload: dict[str, object] = {
            "error": "Method not allowed.",
            "code": "validation_error",
        }
        return _finish(name, req, 405, payload, start)
    body = req.get_json(silent=True) or {}
    code, payload = call(body)
    return _finish(name, req, code, payload, start)


def _finish(
    name: str,
    req: https_fn.Request,
    code: int,
    payload: dict[str, object],
    start: float,
) -> https_fn.Response:
    log_request(
        function=name,
        method=req.method,
        status=code,
        latency_ms=(time.perf_counter() - start) * 1000.0,
        payload=payload,
    )
    return https_fn.Response(
        json.dumps(payload),
        status=code,
        mimetype="application/json",
    )


@https_fn.on_request()
def status(req: https_fn.Request) -> https_fn.Response:
    """GET /status — studio health + active models (docs/API_CONTRACT.md §1)."""
    return _run(
        "status",
        req,
        lambda _body: handle_status(build_container()),
        methods=None,
    )


@https_fn.on_request()
def characters_generate(req: https_fn.Request) -> https_fn.Response:
    """POST characters_generate — AI character reference art (docs/API_CONTRACT.md).

    Verifies the Firebase ID token + allowlist, then generates, stores, and bills.
    """
    return _run(
        "characters_generate",
        req,
        lambda body: handle_characters_generate(build_container(), bearer_token(req.headers), body),
    )


@https_fn.on_request()
def admin_allowlist(req: https_fn.Request) -> https_fn.Response:
    """GET/POST/DELETE admin_allowlist — admin-only allowlist management.

    GET lists approved users; POST upserts {email, role, active?, note?};
    DELETE removes {email}. Admin-gated (docs/API_CONTRACT.md).
    """
    return _run(
        "admin_allowlist",
        req,
        lambda body: handle_admin_allowlist(
            build_container(), req.method, bearer_token(req.headers), body
        ),
        methods=("GET", "POST", "DELETE"),
    )


@https_fn.on_request()
def transcribe_song(req: https_fn.Request) -> https_fn.Response:
    """POST transcribe_song — timestamped lyric transcription (docs/API_CONTRACT.md).

    Body: { audio: { url, mimeType, durationSec, originalName? }, title?, projectId? }.
    Verifies the Firebase ID token + allowlist, reads the audio, runs the two-step
    Gemini transcription, and records a ledger entry.
    """
    return _run(
        "transcribe_song",
        req,
        lambda body: handle_transcribe_song(build_container(), bearer_token(req.headers), body),
    )


@https_fn.on_request()
def generate_script(req: https_fn.Request) -> https_fn.Response:
    """POST generate_script — AI song lyrics or story script (docs/API_CONTRACT.md).

    Body: { docType: 'lyric'|'storyscript', agentModel?, userNotes?, projectId?,
    project: {title, concept, visualStyle, targetAge, vocalMode}, characters: [...] }.
    """
    return _run(
        "generate_script",
        req,
        lambda body: handle_generate_script(build_container(), bearer_token(req.headers), body),
    )


@https_fn.on_request()
def suggest_cast(req: https_fn.Request) -> https_fn.Response:
    """POST suggest_cast — match a concept to Global Characters + propose new ones.

    Body: { agentModel?, projectId?, project: {title, concept, targetAge, visualStyle},
    candidates: [{id, name, tag?, styleDna?}] }. Nothing is saved (docs/API_CONTRACT.md).
    """
    return _run(
        "suggest_cast",
        req,
        lambda body: handle_suggest_cast(build_container(), bearer_token(req.headers), body),
    )


@https_fn.on_request(timeout_sec=120)
def ideate_concept(req: https_fn.Request) -> https_fn.Response:
    """POST ideate_concept — one reviewable package from a rough idea: refined concept,
    look & continuity bible, scene outline, cast and places. Nothing is saved.

    Body: { idea, targetDurationSec?, audioNotes?, narrationMode?, agentModel?, projectId?,
    project: {title, targetAge, visualStyle}, candidates, existingCast, places }
    (docs/API_CONTRACT.md).
    """
    return _run(
        "ideate_concept",
        req,
        lambda body: handle_ideate_concept(build_container(), bearer_token(req.headers), body),
    )


@https_fn.on_request()
def validate_format(req: https_fn.Request) -> https_fn.Response:
    """POST validate_format — check a ToneCraft script/transcript file (docs/FORMATS.md).

    Body: { kind: 'script'|'transcript', text, characters?: [names] }. Free, no model call.
    """
    return _run(
        "validate_format",
        req,
        lambda body: handle_validate_format(build_container(), bearer_token(req.headers), body),
    )


@https_fn.on_request()
def audio_probe(req: https_fn.Request) -> https_fn.Response:
    """POST audio_probe — ffprobe metadata for an uploaded audio asset.

    Body: { url, mimeType? }. Client uploads to Storage first, then calls this to
    fill in durationSec/sampleRate/channels for the project's AudioAsset.
    """
    return _run(
        "audio_probe",
        req,
        lambda body: handle_audio_probe(build_container(), bearer_token(req.headers), body),
    )


@https_fn.on_request()
def generate_song(req: https_fn.Request) -> https_fn.Response:
    """POST generate_song — Lyria song from lyrics (docs/API_CONTRACT.md).

    Body: { lyrics, songLength?: 'clip'|'full_track', style?, projectId?, title? }.
    """
    return _run(
        "generate_song",
        req,
        lambda body: handle_generate_song(build_container(), bearer_token(req.headers), body),
    )


@https_fn.on_request()
def generate_voiceover(req: https_fn.Request) -> https_fn.Response:
    """POST generate_voiceover — TTS story voice-over (docs/API_CONTRACT.md).

    Body: { scriptText, voiceName?, multiSpeaker?, projectId?, title? }.
    """
    return _run(
        "generate_voiceover",
        req,
        lambda body: handle_generate_voiceover(build_container(), bearer_token(req.headers), body),
    )


@https_fn.on_request(timeout_sec=120, memory=options.MemoryOption.MB_512)
def generate_scene_voiceover(req: https_fn.Request) -> https_fn.Response:
    """POST generate_scene_voiceover — one scene's multi-voice voice-over, attached
    to the scene server-side (docs/API_CONTRACT.md).

    Body: { projectId, sceneId, script, cast[], voices{}, sceneDurationSec?, mood?,
    title?, force? }.
    """
    return _run(
        "generate_scene_voiceover",
        req,
        lambda body: handle_generate_scene_voiceover(
            build_container(), bearer_token(req.headers), body
        ),
    )


@https_fn.on_request(timeout_sec=90)
def draft_music_prompt(req: https_fn.Request) -> https_fn.Response:
    """POST draft_music_prompt — an AI-written music brief from the whole project
    (docs/API_CONTRACT.md). Nothing is generated or saved.

    Body: { projectId?, agentModel?, project: {title, concept, visualStyle, targetAge},
    scenes: [{index, durationSec, title?, mood?, action?, voiceover?}] }.
    """
    return _run(
        "draft_music_prompt",
        req,
        lambda body: handle_draft_music_prompt(build_container(), bearer_token(req.headers), body),
    )


@https_fn.on_request(timeout_sec=90)
def draft_youtube_metadata(req: https_fn.Request) -> https_fn.Response:
    """POST draft_youtube_metadata — an AI-written YouTube title, description, tags and
    thumbnail hook from the whole project (docs/API_CONTRACT.md). Nothing is saved.

    Body: { projectId?, agentModel?, project: {title, concept, targetAge, visualStyle,
    isShort, totalSeconds, characters[]}, scenes: [{index, title?, text?}] }.
    """
    return _run(
        "draft_youtube_metadata",
        req,
        lambda body: handle_draft_youtube_metadata(
            build_container(), bearer_token(req.headers), body
        ),
    )


@https_fn.on_request(timeout_sec=300, memory=options.MemoryOption.MB_512)
def generate_background_music(req: https_fn.Request) -> https_fn.Response:
    """POST generate_background_music — the project's instrumental music bed (Lyria),
    attached to the project server-side (docs/API_CONTRACT.md).

    Body: { projectId, prompt, title?, force? }.
    """
    return _run(
        "generate_background_music",
        req,
        lambda body: handle_generate_background_music(
            build_container(), bearer_token(req.headers), body
        ),
    )


@https_fn.on_request()
def recommend_scenes(req: https_fn.Request) -> https_fn.Response:
    """POST recommend_scenes — AI director scene timeline (docs/API_CONTRACT.md).

    Body: { productionFlow, audio: { url, mimeType, durationSec }, scriptText?,
    transcriptText?, concept?, visualStyle?, targetAge?, vocalMode?,
    castCharacterIds?, characters?, title?, agentModel?, projectId? }.
    """
    return _run(
        "recommend_scenes",
        req,
        lambda body: handle_recommend_scenes(build_container(), bearer_token(req.headers), body),
    )


@https_fn.on_request()
def direct_scenes(req: https_fn.Request) -> https_fn.Response:
    """POST direct_scenes — Project Director Agent over an existing timeline
    (docs/API_CONTRACT.md).

    Body: { scope?: 'all'|'single', targetSceneId?, customInstruction?,
    agentModel?, projectId?, scenes: [ScenePlan], project?: { title, visualStyle,
    targetAge, concept, vocalMode, castCharacterIds, agentMemory }, characters? }.
    """
    return _run(
        "direct_scenes",
        req,
        lambda body: handle_direct_scenes(build_container(), bearer_token(req.headers), body),
    )


@https_fn.on_request(timeout_sec=300, memory=options.MemoryOption.GB_1)
def generate_frame(req: https_fn.Request) -> https_fn.Response:
    """POST generate_frame — scene starting keyframe (docs/API_CONTRACT.md).

    Body: { tier?: 'draft'|'final', scene: ScenePlan, previousScene?, aspectRatio?,
    imageModel?, imageSize?, repromptInstruction?, useCurrentFrameAsBase?,
    visualStyle?, projectTitle?, agentMemory?, characters?, projectId? }.
    """
    return _run(
        "generate_frame",
        req,
        lambda body: handle_generate_frame(build_container(), bearer_token(req.headers), body),
    )


# 1 GiB: a video response + extracted last frame exceeded the 256 MiB default (OOM -> 503).
@https_fn.on_request(timeout_sec=540, memory=options.MemoryOption.GB_1)
def generate_scene(req: https_fn.Request) -> https_fn.Response:
    """POST generate_scene — per-scene video clip (docs/API_CONTRACT.md).

    Body: { scene: ScenePlan, previousScene?, aspectRatio?, resolution?,
    videoModel?, visualStyle?, projectTitle?, agentMemory?, characters?,
    projectId? }.
    """
    return _run(
        "generate_scene",
        req,
        lambda body: handle_generate_scene(build_container(), bearer_token(req.headers), body),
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
    return _run(
        "assemble_video",
        req,
        lambda body: handle_assemble_video(build_container(), bearer_token(req.headers), body),
    )


# Future functions (characters_list, ...) are added here, each delegating to a
# handler that verifies the Firebase ID token + allowlist.


# --- YouTube publishing ---------------------------------------------------------
# DISABLED unless YOUTUBE_PUBLISH_ENABLED=true at deploy time: the functions below are
# then simply not created (and the secrets they bind are never required). To turn
# publishing on, set the flag (and the YOUTUBE_* values in .env.example) and redeploy.
if youtube_publishing_enabled():
    # The secrets are bound to these functions only: binding them globally would make
    # every deploy fail until the secrets exist in Secret Manager.
    _YT_SECRETS = ["YOUTUBE_CLIENT_SECRET", "YOUTUBE_STATE_SECRET"]

    @https_fn.on_request(secrets=_YT_SECRETS)
    def youtube_connect(req: https_fn.Request) -> https_fn.Response:
        """POST youtube_connect — Google's consent URL for the signed-in creator
        (docs/API_CONTRACT.md). Body: {}."""
        return _run(
            "youtube_connect",
            req,
            lambda body: handle_youtube_connect(build_container(), bearer_token(req.headers), body),
        )

    @https_fn.on_request(secrets=_YT_SECRETS)
    def youtube_status(req: https_fn.Request) -> https_fn.Response:
        """POST youtube_status — { configured, connected, connectedAt }."""
        return _run(
            "youtube_status",
            req,
            lambda body: handle_youtube_status(build_container(), bearer_token(req.headers), body),
        )

    @https_fn.on_request(secrets=_YT_SECRETS)
    def youtube_disconnect(req: https_fn.Request) -> https_fn.Response:
        """POST youtube_disconnect — revoke and forget the linked channel."""
        return _run(
            "youtube_disconnect",
            req,
            lambda body: handle_youtube_disconnect(
                build_container(), bearer_token(req.headers), body
            ),
        )

    @https_fn.on_request(timeout_sec=540, memory=options.MemoryOption.GB_1, secrets=_YT_SECRETS)
    def publish_youtube(req: https_fn.Request) -> https_fn.Response:
        """POST publish_youtube — upload an exported video to the linked channel, optionally
        scheduled (docs/API_CONTRACT.md).

        Body: { projectId, videoUrl, title, description?, tags?[], privacy?, madeForKids,
        publishAt? }.
        """
        return _run(
            "publish_youtube",
            req,
            lambda body: handle_publish_youtube(build_container(), bearer_token(req.headers), body),
        )

    @https_fn.on_request(secrets=_YT_SECRETS)
    def youtube_oauth_callback(req: https_fn.Request) -> https_fn.Response:
        """GET youtube_oauth_callback — where Google sends the browser after consent. Not
        called by the app. Verifies the signed state, stores the token server-side and
        redirects to the app's fixed return URL."""
        start = time.perf_counter()
        if req.method != "GET":
            return _finish(
                "youtube_oauth_callback", req, 405, {"error": "Method not allowed."}, start
            )
        target = handle_youtube_callback(
            build_container(), {k: str(v) for k, v in req.args.items()}
        )
        log_request(
            function="youtube_oauth_callback",
            method=req.method,
            status=302 if target else 200,
            latency_ms=(time.perf_counter() - start) * 1000.0,
            payload={},
        )
        if not target:
            return https_fn.Response("You can close this tab and return to ToneCraft.", status=200)
        return https_fn.Response("", status=302, headers={"Location": target})
