# ToneCraft API Contract (Client ⇄ Functions)

> Single source of truth for request/response shapes. Both the Flutter `tonecraft_domain` DTOs and the
> Python `domain` entities conform to this. Ported endpoint‑by‑endpoint from `legacy/web-ts/server.ts`.
> In Phase 2 this becomes JSON Schema / OpenAPI to codegen both sides. Status: **skeleton**.

All privileged calls carry `Authorization: Bearer <firebase_id_token>`; the server verifies it and
re‑checks the allowlist. Errors: `{ "error": string, "code": string }` with an HTTP status.

**Rate limiting (any AI capability).** When a configured Gemini usage limit is reached, the call is
refused *before* it reaches the provider with HTTP **429** and body
`{ "error": string, "code": "rate_limited", "retryAfterSeconds": number }` — `retryAfterSeconds` is the
time until the breached window resets, so the client can show "try again in Ns" rather than an opaque
error. Limits are server-configured (`GEMINI_RL_GLOBAL_RPM`, `GEMINI_RL_USER_RPM`, `GEMINI_RL_USER_RPD`;
see [ENV_SETUP.md](./ENV_SETUP.md)) and disabled by default. Design: [ADR-0008](./adr/0008-gemini-rate-limit-guard.md).

## Legacy endpoint inventory (to port)

| # | Method | Path | Capability | Phase |
|---|---|---|---|---|
| 1 | GET | `/api/status` | studio/model/ffmpeg health | 0 ✅ |
| 2 | GET | `/api/characters` | list characters | 1 |
| 3 | POST | `/api/characters` | create (+image upload) | 1 |
| 4 | PATCH | `/api/characters/:id` | update (+image) | 1 |
| 5 | DELETE | `/api/characters/:id` | delete | 1 |
| 6 | POST | `/api/characters/generate` | AI character art | 1 |
| 7 | POST | `/api/audio` (upload) | audio asset + ffprobe | 2 |
| 8 | POST | `/api/audio/sample` | sample audio | 2 |
| 9 | GET | `/api/projects` | list projects | 2 |
| 10 | POST | `/api/projects` | create project | 2 |
| 11 | PUT | `/api/projects/:id` | update project | 2 |
| 12 | DELETE | `/api/projects/:id` | delete project | 2 |
| 13 | GET | `/api/projects/:id/local-media` | project media | 2 |
| 14 | POST | `/api/projects/:id/analyze` | analyze | 3 |
| 15 | POST | `/api/projects/:id/generate-script` | script gen | 2 |
| 16 | POST | `/api/projects/:id/generate-song` | music gen (Lyria) | 2 |
| 17 | POST | `/api/projects/:id/generate-voiceover` | TTS | 2 |
| 17b | POST | `generate_scene_voiceover` | per-scene multi-voice voice-over (new) | — |
| 17c | POST | `generate_background_music` | one instrumental music bed per project (new) | — |
| 17d | POST | `draft_music_prompt` | AI-written music brief from every scene + voice-over (new) | — |
| 17e | POST | `draft_youtube_metadata` | AI-written YouTube title, description, tags + thumbnail hook (new) | — |
| 17f | POST | `youtube_connect` / `youtube_status` / `youtube_disconnect` / `publish_youtube` (+ GET `youtube_oauth_callback`) | link a YouTube channel, upload an export (optionally scheduled) (new) | — |
| 18 | POST | `/api/projects/:id/transcribe-song` | transcription | 2 |
| 19 | POST | `/api/projects/:id/recommend-scenes` | scene plan | 3 |
| 20 | POST | `/api/projects/:id/agent-direct` | re‑prompt scene/timeline | 3 |
| 21 | POST | `/api/projects/:id/generate-frame` | starting frames | 3 |
| 22 | POST | `/api/projects/:id/generate-scene` | video clip | 4 |
| 23 | POST | `/api/projects/:id/assemble` | FFmpeg assembly/export | 4 |
| 24 | GET | `/api/ledger` | credit ledger | 4 |

> In Functions these become callable/HTTPS functions (e.g. `studio_status`, `characters_list`,
> `project_recommend_scenes`). Long jobs (21–23) use the async job pattern (ARCHITECTURE §6).

## 1. GET /api/status  →  StudioStatus  *(ported, Phase 0)*

Response:
```json
{
  "geminiConfigured": true,
  "ffmpegAvailable": true,
  "models": {
    "agent": "gemini-3.5-flash-lite",
    "transcription": "gemini-3.5-flash-lite",
    "planner": "gemini-3.5-flash-lite",
    "draftImage": "gemini-3.1-flash-lite-image",
    "image": "gemini-3.1-flash-lite-image",
    "video": "gemini-omni-1.2-flash"
  }
}
```

## Characters (Phase 1)

**CRUD is Firestore-direct** (client ↔ `/characters/{id}`, enforced by `firestore.rules`), not Functions —
mirrors the legacy client. Shape per `isValidCharacter`: `id, ownerId, projectId?, name, source,
styleDna, lipSyncStyle, accentColor, referenceImages[], referenceImageViews[]?, usedInProjects, createdAt,
updatedAt`. Create/update use server timestamps; update may only change `projectId,name,role,styleDna,
lipSyncStyle,accentColor,referenceImages,referenceImageViews,usedInProjects,updatedAt`.

- **A character has no role.** Role is per project: `projects.castRoles` = `{ characterId: role }`
  (role ∈ Action Performer | Lead Character | Lead Singer | Co-Star | Narrator | Sidekick). `role` remains
  an *optional, legacy* key on character docs only so old documents stay updatable (the client deletes it
  on next save). Function request bodies still carry `characters[].role`; the client fills it from the
  project's `castRoles` (empty when unassigned).
- **Voice cast (Shorts voice-over):** `projects.voiceCast` = `{ speakerName: voice }` (optional map, ≤20
  entries; voice ∈ Kore | Puck | Zephyr | Charon | Fenrir) — the voice the creator picked for each speaker,
  so a character sounds the same in every scene. Unlisted speakers get a stable project-wide default; the
  client sends the scene's resolved `voices` to `generate_scene_voiceover` and the server keeps each scene's
  speakers distinct. The per-scene script + generated audio live in `projects/{p}/voiceovers/{sceneId}`
  (`script` creator-writable; `status|url|durationSec|text|errorMessage` server-only).
- **Image gallery:** `referenceImages` = URLs (max 5, **main first**); `referenceImageViews` = parallel
  tags (`main|back|left|right|front`), same length. Docs without views: first image is main. Client uploads
  go to Storage `characters/{uid}/{characterId}/**` (owner-only).
- **Image rules** (same on client `CharacterImagePolicy`, `storage.rules`, and Functions
  `domain/character_images.py`; the bytes go to the image/video models verbatim):
  formats **PNG, JPEG, WebP only** (GIF/HEIC/AVIF/SVG rejected), detected from magic bytes — never the file
  extension; ≤ **5 MB**; short side ≥ **512 px**; long side ≤ **2048 px** (the client downscales/re-encodes
  larger images, files > 25 MB are refused); **main** image width÷height between **0.70 and 1.10**
  (square → 3:4 portrait), other views unrestricted. Every client rejection names the rule and the actual
  value. Functions skip (never fail on) a character reference that is unsupported/oversized, and correct a
  wrong stored content type from the bytes.

**AI generation is a Function** (needs the Gemini key):
`POST characters_generate` (Bearer ID token) →
request `{ name, prompt, imageModel?, imageSize?, projectId? }` →
response `{ referenceImageUrl, modelUsed, styleDna }`. The client then persists the character via Firestore.

## Projects (Phase 2)

**CRUD is Firestore-direct** (client ↔ `/projects/{id}`, enforced by `isValidProject`), not Functions.
Create must send the full `hasAll` shape: `id, ownerId, title, concept, visualStyle, targetAge,
castCharacterIds, audio (null ok), deliverables, approvedForGeneration, approvedAt (null ok), outputs ({}),
sceneCount, createdAt, updatedAt` (`concept` ≤ 20000 chars ≈ 2000 words; "audio only" = both `deliverables.generate*` false); optional `vocalMode / narrationMode (narrator_only|characters_speak|mixed|music_only — story flow only; absent = mixed; `music_only` = no voice-over at all, told through action + background music) / productionFlow / projectType (rhyme|song|short_story|long_story|rhyme_short|story_short — the `_short` types are YouTube Shorts: 9:16 only, 20–120 s) / entryMethod / creditBudget /
scriptText / transcriptText` only when set (a null would fail the enum rules). Scenes live in the
`/projects/{id}/scenes` subcollection (Phase 3), not on the project doc. `local-media` (legacy #13) is
superseded — it recovered assets from the local filesystem, irrelevant with GCS + Firestore.

## Script generation (Phase 2)

`generate_script` (Bearer ID token):
- request `{ docType: 'lyric'|'storyscript', agentModel?, userNotes?, currentScript?, projectId?,
  project: { title, concept, visualStyle, targetAge, vocalMode, narrationMode? }, characters: [{ name, role, styleDna }] }`
- response `{ scriptText, docType, modelUsed, creditsUsed }`
- `targetDurationSec?` (story script, 20–120, clamped): sets the scene count (≈8 s a scene) so the script's running time lands near the target; absent = 4–8 scenes.
- `currentScript` (re-ideation, `lyric` and `storyscript`): the model **revises** that text applying `userNotes` as the
  requested changes, returning the full revised script. Cast + concept always come from the project.

Builds a doc-type-specific prompt (ported verbatim), runs the selected agent model, strips code fences,
and bills the agent model's batch credits (flash-lite 1 / hydrogen 2 / neon 4). The client persists
`scriptText` onto the project.

## Character variants (Firestore, no endpoint)

`/characters/{id}` takes an optional `parentCharacterId` (string ≤ 128): the character this one was developed
from (same character, different outfit/look — e.g. "Mimi – Kitchen" from "Mimi"). Set on **create only**
(immutable: not in the update allow-list). The new image is made with `characters_generate` edit mode
(`baseImageUrl` + `editInstruction`); a variant has its own `@Tag`, can be Global or project-scoped.

## Cast suggestion (concept → characters)

`suggest_cast` (Bearer ID token) — read the project concept, identify the characters it needs and match them
against the creator's Global Characters. Nothing is saved: the client shows the result and the creator adds,
edits or removes characters afterwards.
- request `{ agentModel?, projectId?, project: { title, concept, targetAge, visualStyle, scriptText? }, candidates: [{ id, name, tag?, styleDna? }], existingCast?: [{ name }], places?: [{ name, tag?, description? }] }`
  (`scriptText` = saved script/lyrics when there is one — the song flow casts after lyrics; `existingCast` names are never suggested again; a script alone is enough when the concept is empty)
  (`candidates` = the creator's global characters not already in the cast; ≤ 60 are used)
- response `{ matches: [{ characterId, role, reason }], newCharacters: [{ name, kind, role, description }] (people/creatures and props together, props have `kind:'prop'`), newPlaces: [{ name, description }], modelUsed, creditsUsed }`
  (`places` = the creator's place library — Global + this project's; `newPlaces` are recurring settings the story needs that the library lacks, ≤ 4, never a name/tag already in `places`)
- `matches[].characterId` is always one of the request's `candidates` (unknown ids are dropped);
  `role` ∈ the app's cast roles {Lead Character, Action Performer, Lead Singer, Co-Star, Narrator, Sidekick} (unknown → Co-Star);
  `newCharacters` are story characters no candidate fits **and recurring props** that must look identical in every scene (a red toy, a basket): `kind` ∈ {`character`, `prop`}; a prop has an empty `role` (≤ 4 props, ≤ 8 total). Bills the agent model's batch credits (flash-lite = 1).

## Audio: probe + generation (Phase 2)

The client uploads the audio file straight to Cloud Storage, then calls these (all Bearer ID token):

- `audio_probe` — request `{ url, mimeType? }` → `{ durationSec, mimeType, sampleRate, channels }`
  (ffprobe metadata to complete the project's `AudioAsset`).
- `generate_song` — request `{ lyrics, songLength?: 'clip'|'full_track', style?, projectId?, title? }` →
  `{ audio: { url, mimeType, durationSec }, modelUsed, creditsUsed }`. Lyria **`lyria-3.5`** (Interactions
  API, v1beta); clip=6 / full=12 credits. `lyrics` may include structure tags (`[Verse 1]`, `[Chorus]`).
- `generate_voiceover` — request `{ scriptText, voiceName?, multiSpeaker?, projectId?, title?,` **fine-grained
  (all optional):** `style?, language?, mimeType?, speakers?, turns? }` →
  `{ audio: { url, mimeType, durationSec }, modelUsed, creditsUsed }`. TTS **`gemini-3.8-flash{,-lite}-tts`**
  (Interactions API, v1beta); single=2 / multi=4 credits. `voiceName` ∈ {Kore, Puck, Zephyr, Charon, Fenrir}
  (defaults to Kore). **Single-voice:** `scriptText` + `voiceName` (+ `style` for mood/expression, `language`,
  `mimeType`). **Multi-speaker:** `speakers` (either `{ "<label>": "<voice>" }` or
  `[{ speaker|name|label, voice }]`, 2–10 entries) **and** `turns` (a.k.a. `segments`):
  `[{ text, speaker, style? }]` — supplying ≥2 `speakers` + `turns` auto-selects the multi-speaker model.
  `mimeType` ∈ {audio/mp3 (default), audio/ogg_opus, audio/wav, audio/l16, audio/alaw, audio/mulaw}. There is
  no discrete pitch field — pitch/mood/expression are driven by the per-span `style` text.
- `draft_music_prompt` — **an AI model writes the music prompt from the whole project** (Bearer ID token).
  request `{ projectId?, agentModel?, project: { title, concept, visualStyle, targetAge },`
  `scenes: [{ index, durationSec, title?, mood?, action?, voiceover? }] }` → `{ prompt, modelUsed, creditsUsed }`.
  - The model reads **every scene in time order** (position `start-end s`, mood, what happens, the scene's
    voice-over script) plus the concept, audience, style and total length, and writes one ≤700-char brief:
    the emotional arc over time, an engaging hook/build/finish, a tempo (BPM) and 3–5 instruments, and how to sit
    under the narration (steady where the voice-over is dense, melodic where it is sparse). Instrumental only.
  - **Text only:** nothing is generated or saved; the creator reviews/edits it, then calls
    `generate_background_music`. The reply is cleaned (fences, quotes, a leading "Prompt:" label, whitespace) and
    capped to the music endpoint's 1000 characters on a sentence boundary.
  - Scene text/scripts are the creator's words, so the writer prompt delimits them and tells the model to treat
    them as material to describe, never as instructions; per-field and scene-count (40) caps bound its size.
  - **Billing:** one agent call (`agent_credits(model, "single")`, 1 credit on the default model), written to the
    ledger as `AI Music Prompt` **only on success** (a provider error or an empty reply costs nothing). Budget and
    rate-limit guards apply. No scenes **and** no concept/title → `400 validation`.
- `draft_youtube_metadata` — **an AI model writes the YouTube upload details from the whole project** (Bearer ID token).
  request `{ projectId?, agentModel?, project: { title, concept, targetAge, visualStyle, isShort, totalSeconds, characters[] },`
  `scenes: [{ index, title?, text? }] }` → `{ title, description, tags[], hashtags[], thumbnailText, modelUsed, creditsUsed }`.
  - The model is asked for one JSON object; the server parses it and clamps it to YouTube's limits: title ≤100 chars,
    description ≤5000, tags de-duplicated, each ≤30 chars and ≤500 combined (no `#`), exactly ≤3 `#hashtags`, and a
    thumbnail hook of ≤4 words. A reply that is not JSON or has no title → `502 provider`, nothing billed.
  - **Text only:** nothing is saved. Scene text is the creator's words, so the prompt delimits it and tells the model to
    treat it as material to describe, never as instructions; per-field and scene-count (40) caps bound its size.
  - **Billing:** one agent call (`agent_credits(model, "single")`), ledger action `AI YouTube Details`, **only on
    success**. Budget and rate-limit guards apply. No scenes **and** no concept/title → `400 validation`.
- **YouTube publishing** (`youtube_connect`, `youtube_status`, `youtube_disconnect`, `publish_youtube`, plus the
  browser-only `youtube_oauth_callback`). The creator links their own channel once; the app then uploads a finished
  export to it, now or scheduled. **Google's refresh token never leaves the server** (`youtubeAccounts/{uid}` has no
  Firestore rule at all, so no client can read it). All use Bearer ID tokens except the callback.
  - `youtube_connect` `{}` → `{ url }`: Google's consent URL, scope `youtube.upload` only (can add videos, nothing else),
    `access_type=offline`. `state` is HMAC-signed (uid + expiry 10 min + nonce); not configured → `400 youtube_not_configured`.
  - `youtube_oauth_callback` (GET, called by the browser): verifies `state`, exchanges `code`, stores the token, then
    redirects to the one fixed `YOUTUBE_RETURN_URL` with `?youtube=connected|error|cancelled` — never to an address taken
    from the request (no open redirect).
  - `youtube_status` `{}` → `{ configured, connected, connectedAt }`. `youtube_disconnect` `{}` → `{ connected: false }`
    (revokes the token at Google, then deletes it).
  - `publish_youtube` `{ projectId, videoUrl, title, description?, tags?[], privacy?, madeForKids, publishAt? }` →
    `{ videoId, url, privacyStatus, publishAt, uploadStatus }`.
    - **`madeForKids` is required and must be a boolean** (`400` otherwise): the creator must answer; the server never assumes.
    - `privacy` is `private` (default) | `unlisted` | `public`. `publishAt` is RFC 3339 **with a time zone**, ≥15 minutes ahead
      and ≤1 year; it **requires `private`** (YouTube then makes it public at that time). Title ≤100 chars, no `<` `>`;
      description ≤5000 bytes; tags ≤500 chars combined.
    - The project must belong to the caller (`403`), and `videoUrl` must be one of **our own exports**: under
      `https://storage.googleapis.com/<bucket>/outputs/` and named `<projectId>_…` (anything else → `400`, so the server can
      never be made to fetch or upload an arbitrary address).
    - **`privacyStatus` is what YouTube actually set.** An API project that has not passed YouTube's compliance audit is
      forced to private whatever was asked; the app shows that plainly. Errors: not linked → `400 youtube_not_connected`;
      Google rejects the saved token → `401 youtube_reauth` (reconnect); daily allowance used → `429 youtube_quota`.
    - The result is recorded at `projects/{p}/publishing/youtube` (server-written; the creator can read it, not write it).
    - Quota: `videos.insert` draws on a separate upload allowance (default 100/day), not the 10,000-unit pool. Secrets
      (`YOUTUBE_CLIENT_SECRET`, `YOUTUBE_STATE_SECRET`) are bound only to these functions. No credits are charged.
- `generate_background_music` — **the project's instrumental music bed** (Bearer ID token).
  request `{ projectId, prompt, title?, force? }` → `{ audio: { url, mimeType, durationSec }, alreadyReady,`
  `modelUsed, creditsUsed }`.
  - `prompt` is the creator's short description of the mood/instruments/energy (the app drafts one from the
    concept and scene titles); empty or >1000 chars → `400 validation`. The server **always appends fixed rules**:
    instrumental only (no vocals — they would fight the narration), a hook in the first two seconds, a steady
    build, an uncluttered middle for a narrator, even dynamics and a clean ending so it loops.
  - Lyria **30 s clip**, 6 credits. The mixer loops it to the video's length (so a 20–120 s Short is covered).
  - **Server-side attach:** written to `projects/{p}/music/track` (`status`, `url`, `durationSec`, `text`) by the
    backend. The creator writes **only** that doc's `prompt` (firestore.rules); media fields are server-only.
  - **Never pay twice:** same canonical prompt already `ready` → returns it, `alreadyReady: true`, 0 credits; an
    edited prompt regenerates; `force: true` re-makes. A second request while one runs → `409 in_progress`; a run
    stuck >10 min is reclaimable. A failure releases the claim (`error`, or back to `ready` if a track exists).
    Another account's project → `403`.
- `generate_scene_voiceover` — **one scene's voice-over, every line attributed to a speaker** (Bearer ID token).
  request `{ projectId, sceneId, script, cast: [name], voices?: { "<speaker>": "<voice>" }, sceneDurationSec?,`
  `mood?, title?, force? }` → `{ audio: { url, mimeType, durationSec }, voices: { "<speaker>": "<voice>" },`
  `fitsScene, alreadyReady, modelUsed, creditsUsed }`.
  - `script` is plain text, one spoken line per row: `Speaker: text`, optionally `Speaker [style]: text`
    (style = mood/expression for that line). **Every non-blank line must name its speaker** (no guessing);
    a speaker is `Narrator` or a name in `cast` (the scene's characters), matched case-insensitively. An unknown
    speaker / a line with no speaker / an empty or >2000-char script → `400 validation` naming the problem.
  - **Voices:** each speaker gets a **distinct** voice within the scene (Kore, Puck, Zephyr, Charon, Fenrir → at
    most 5 speakers per scene). A valid, still-free `voices` entry is honoured; otherwise the next free voice.
  - 1 speaker → single-voice TTS (2 credits); 2+ speakers → one multi-speaker call (4 credits) so the exchange
    keeps its order and timing.
  - **Server-side attach:** the result is written to `projects/{p}/voiceovers/{sceneId}` (`status`, `url`,
    `durationSec`, `text`) by the backend — a closed app cannot lose it. The creator writes **only** that doc's
    `script` (firestore.rules); the media fields are server-only.
  - **Never pay twice:** the same canonical script already `ready` → returns it, `alreadyReady: true`, 0 credits;
    a changed script regenerates; `force: true` re-renders. A second request while one runs → `409 in_progress`;
    a run stuck >10 min is reclaimable. A failure releases the claim (`error`, or back to `ready` if one exists).
  - `fitsScene` is `false` when the audio is longer than `sceneDurationSec` (+0.5 s) — the UI warns; assembly
    fits it to the clip.

## AI Director — recommend scenes (Phase 3)

`recommend_scenes` (Bearer ID token):
- request `{ productionFlow: 'song_lyrics'|'story_voiceover', audio: { url, mimeType, durationSec },
  scriptText?, transcriptText?, concept?, visualStyle?, targetAge?, vocalMode?, castCharacterIds?,
  characters?: [{ id, name, role, styleDna }], title?, agentModel?, projectId? }`
- response `{ scenes: [ScenePlan], agentMemory: { worldBible, characterContinuity, storyArcSummary,
  userDirectives, sceneContinuityLog, version }, modelUsed, creditsUsed }`

Partitions `0..totalDuration` (`max(6, round(durationSec||32))`) into contiguous, non-overlapping
scenes (duration 3–15s, ≤10s when `extendPreviousScene`), resolves section/lip-sync/singer and chorus
reuse, and seeds the director memory. `ScenePlan` carries the planning fields of firestore.rules
`isValidScene` (the client adds `ownerId`/`projectId`/timestamps on write). Planner model is
`gemini-4-hydrogen` (or `gemini-4-neon` when requested); bills 2 / 4 credits. Audio is attached inline
to the model when `transcriptText` is shorter than 30 chars.

`direct_scenes` (Bearer ID token) — the Project Director Agent (`agent-direct`):
- request `{ scope?: 'all'|'single', targetSceneId?, customInstruction?, agentModel?, projectId?,
  scenes: [ScenePlan], project?: { title, visualStyle, targetAge, concept, vocalMode,
  castCharacterIds, agentMemory }, characters?: [{ id, name, role, styleDna }] }`
- response `{ scenes: [ScenePlan], agentMemory: { worldBible, characterContinuity, storyArcSummary,
  userDirectives, sceneContinuityLog, version }, agentNotes, modelUsed, creditsUsed }`

Refines an existing timeline against the persistent Project Memory File — either one scene
(`scope: 'single'` + `targetSceneId`) or all scenes (`scope: 'all'`), steered by an optional
`customInstruction`. Unlike `recommend_scenes` it **never re-times** the timeline: each scene's
`start/end/durationSec`, `lyrics` and `index` are preserved and only the direction fields
(`title`, `sectionType`, `characterIds`, `singingCharacterId`, `lipSyncIntensity`,
`extendPreviousScene`, `visualPrompt`, `cameraMotion`, `shortReason`) are patched — with the same
valid-cast / section / singer / scene-1-never-extends rules as recommend. Returns the **full** merged
timeline (both scopes), a version-bumped memory (the `customInstruction` is appended to
`userDirectives`), and `agentNotes`. Low-cost agent models: `gemini-3.5-flash-lite` (default) /
`gemini-4-hydrogen` / `gemini-4-neon`; bills per-batch for `all`, per-scene for `single` (1/2/4 vs 1/1/2).

## Starting-frame generation (Phase 3)

`generate_frame` (Bearer ID token):
- request `{ tier?: 'draft'|'final', scene: ScenePlan, previousScene?: ScenePlan,
  aspectRatio?: '16:9'|'9:16', imageModel?, imageSize?, repromptInstruction?,
  useCurrentFrameAsBase?, visualStyle?, projectTitle?, agentMemory?,
  characters?: [{ id, name, role, styleDna, referenceImages: [url] }], projectId? }`
- response `{ frameUrl, tier, modelUsed, imageSize, creditsUsed }`

Generates a single starting keyframe. Draft tier is cheap and 1K (credits: lite 2 / pro 3 / nano 4);
final tier honors `imageModel`/`imageSize` on resolution-capable models (e.g. pro 2K = 7). Attaches up
to 5 reference images in order — the current frame (when `useCurrentFrameAsBase`), up to 4 locked
character sheets, and the previous scene's keyframe — for character + continuity locking. `ffmpeg`
640px draft compaction is deferred.
The same server-side save applies to `generate_frame`: with `projectId`, the server marks
`{draft|final}FrameStatus: 'generating'`, then writes `{draft|final}FrameUrl` (+ `finalFrameSize`,
`repromptHistoryCount` on a reprompt) and `ready`, or `error` (back to `ready` if a frame existed).

## Per-scene video generation (Phase 4)

`generate_scene` (Bearer ID token):
- request `{ scene: ScenePlan, previousScene?: ScenePlan, aspectRatio?: '16:9'|'9:16',
  resolution?: '360p'|'720p'|'1080p'|'4k', videoModel?, visualStyle?, projectTitle?,
  agentMemory?, characters?: [{ id, name, role, styleDna, lipSyncStyle, referenceImages: [url] }],
  projectId?, force?: boolean }`
- response `{ clipUrl, interactionId, extendedFromPrevious, creditsUsed, durationSec,
  modelUsed, resolutionUsed, alreadyReady }`
- **Frames only, never character sheets:** requires `scene.finalFrameUrl` (else 400, nothing
  billed); sends the final starting frame + (extensions) the previous clip's last frame, plus
  `previous_interaction_id` when known; text = animation prompt + director notes.
- **Server-side save + idempotency** (when `projectId` is given and the scene doc exists): the server
  claims the scene (`status{16x9|9x16}: 'generating'`), and on success writes `clip{ratio}Url`,
  `videoInteractionId{ratio}` and `status: 'ready'` onto `projects/{p}/scenes/{id}` itself, so the clip
  is attached even if the client has gone away. A scene that already has a `ready` clip returns it
  with `alreadyReady: true`, `creditsUsed: 0` and no model call unless `force: true` (explicit
  re-render). A scene already `generating` (updated < 10 min ago) returns **409** `in_progress`; a
  failed run releases the claim (`error`, or back to `ready` if a clip already existed). The client
  falls back to writing the URL itself only if the stored scene lacks it. The `jobs/{id}` doc also
  records `sceneId`, and the stored file name includes the scene id.

Renders a single scene clip with `gemini-omni-1.2-flash`, locking the scene's approved
starting keyframe (final > draft) as the first frame and attaching character reference
sheets. Performance direction follows `lipSyncIntensity` (reaction-only / off-screen action /
gentle hum / full singing). When `scene.extendPreviousScene` and index > 1, it chains a
seamless continuation from `previousScene.videoInteractionId{16x9,9x16}` — if that id is
missing it asks the creator to render the previous scene first. Duration clamps to 3–10s on
an extension turn, 3–15s fresh. Credits = duration × per-sec (360p 2 / 720p 4 / 1080p 7 /
4k 12). The Files-API upload + FFmpeg last-frame extension fallbacks are deferred.

## Video assembly / export (Phase 4)

`assemble_video` (Bearer ID token):
- request `{ format: '16:9'|'9:16', audio: { url }, scenes: [ScenePlan],
  characters?: [{ id, referenceImages: [url] }], burnSubtitles?, upscale1080p?,
  allowAnimaticFallback?, shortsMode?: 'reframe_highlights'|'native_highlights'|'native_full',
  useClipAudio?, voiceovers?: [{ sceneId, url, durationSec? }], music?: { url },
  projectId?, projectTitle? }`
- response `{ output: { format, mode, url, filename, durationSec, sceneCount,
  renderedAt, isAnimaticPreview } }`

Stitches the approved scene clips + master audio into one finished MP4. 9:16 Shorts take only
`includeInShort` scenes (unless `shortsMode: native_full`), preferring a native tall clip and
smart-cropping the wide clip otherwise; 16:9 takes every scene. Chorus reuse sources a clip
from `reuseSourceSceneId`. Each segment is normalized to the exact target WxH (1280×720, or
1920×1080 when `upscale1080p`; 1080×1920 for 9:16), 24fps; the matching audio window is sliced
from `startSec`. With `burnSubtitles`, a cumulative karaoke SRT is burned in. When a scene has
no clip and `allowAnimaticFallback` is set, its approved starting frame (or lead-character
reference) is held as a 0-credit animatic still. Assembly adds **no extra credits**.

**Voice-over + music mix (optional, Shorts workflow).** With `voiceovers` and/or `music`, the finished video is
re-mixed in a second, stream-copy pass (video is not re-encoded):
- each voice-over **starts with its scene** (positions follow the *cut* timeline, so a skipped non-highlight
  scene shifts later ones) and is **fitted to the scene's length** — sped up by at most 25 % when slightly long
  (needs `durationSec`; omitted ⇒ no speed-up), cut at the scene boundary when much longer. A voice-over whose
  scene is not in the cut is ignored;
- while anyone speaks, the **clips' own sound and the music duck** (sidechain compression), so dialogue stays
  clear; the music is looped to the video's length, set at about −18 dB, faded in (0.6 s) and out (1.5 s), and the
  sum is limited so it cannot clip;
- the base audio is the video's own track (each clip's sound, or the master track), kept underneath.
An unreadable voice-over or music URL → `502`, nothing rendered. The render-service wire format is **v2** only
when a mix is attached (v1 otherwise), so an older render service rejects a mix loudly instead of silently
returning a video without the voice-over. The FFmpeg
pipeline runs on the Cloud Run render image (ADR-0002); on the Functions runtime it returns
`ffmpeg_unavailable`.

## Transcription (Phase 2)

`transcribe_song` (Bearer ID token):
- request `{ audio: { url, mimeType, durationSec, originalName? }, title?, projectId? }`
- response `{ transcriptText, segments: [{ startSec, endSec, section, text }], rawTranscript,
  modelUsed, creditsUsed }`

Reads the audio via `MediaFetchPort`, runs a two-step Gemini flow (transcribe → timestamp align),
normalizes to contiguous non-overlapping segments spanning `0..totalDur`, and bills 2 credits. The
client then persists `transcriptText` onto the project (and the segments feed scene recommendation in
Phase 3).

## Admin — allowlist (Phase 1)

`admin_allowlist` (Bearer ID token; **admin only** — verified via `authorize_admin`):
- `GET` → `{ users: [{ email, role, active, note }] }`
- `POST { email, role: 'creator'|'viewer', active?, note? }` → `{ user: {...} }` (upsert; the admin
  email itself is immutable and always approved).
- `DELETE { email }` → `{ removed: email }` (the admin email cannot be removed).

(Remaining contracts are filled in as each capability is ported — Definition of Done step 1.)

## validate_format  *(Flows slice 2)*
`POST validate_format` — body `{ kind: 'script'|'transcript', text, characters?: [names or @tags], locations?: [names or @tags], projectType?: string }` →
`{ kind, valid, issues: [{line, message}], summary }`. Free (no model call, no credits). Formats: [FORMATS.md](./FORMATS.md).
- `transcribe_song` response gains `tctText` (ToneCraft Transcript Format) alongside the legacy `transcriptText`.
- `generate_script` with `docType: 'storyscript'` now emits TCS v1 (durations, mood, camera, actions) and the
  response gains `issues: string[]` (line-numbered validation problems; empty when valid).

## Story flow additions  *(Flows slice 4)*
- `generate_song` and `transcribe_song` also accept `projectType`; for `rhyme_short`/`story_short` they fail validation unless the song/audio is 20–120 s (`generate_song` also refuses `songLength: 'full_track'`), before any billing.
- `projectType: 'rhyme_short'|'story_short'` (kind `script`): additionally fails with a line-0 issue unless the script's total duration is 20–120 s.
- `validate_format` (kind `script`) returns, for a **valid** script, `summary.scenes[]`:
  `{number, title, durationSec, mood, setting, characters[], camera, audio, dialogue[{speaker,text}], actions[{character,action,startSec?,endSec?}]}`
  (empty when invalid). The client builds the timeline from it (free, no AI).
- Scene `lipSyncIntensity` gains `speaking` (spoken on-camera dialogue; Narrator lines are off-screen
  voice-over). `generate_scene` then asks the video model for synced speech + lip sync; the Director
  never rewrites `speaking` to singing. Rules updated + tested.
- `assemble_video` body gains `useClipAudio: true` (story flow): no `audio.url` needed; each clip's own
  generated speech is kept (silence padded for short/silent clips). Animatic stills are refused in this mode.
- TCS scene `Duration` is 1–15 s (one video clip).
- **Voice-over-first (client, no new endpoint):** a script scene's Dialogue is stored in the scene's `lyrics` as `Speaker: text` or, when the script gave a delivery cue, `Speaker [warm, slow]: text` (the same form a voice-over script uses, so the cue becomes the line's TTS style). `generate_scene` treats `Narrator [cue]:` rows as the off-screen narrator. After voice-overs exist, the client lengthens any scene (without a clip) whose measured narration + 0.6 s tail exceeds its length, to at most 15 s, and shifts later scenes; scenes are never shortened and scenes with a clip are never touched. `assemble_video` now speeds a slightly-long voice-over by at most 10 % (was 25 %) before cutting it at its slot.
- **Shot prompt + continuity (slice 4, no new fields):** a script scene's `Enter`/`Exit` become `Opening frame:` / `Closing frame:` lines in the scene's `animationPrompt` (the opening is omitted when the scene extends the previous clip), and a scene whose predecessor has `Transition: continuous` (and is ≤ 10 s) gets `extendPreviousScene: true`. `generate_scene` builds the clip prompt in cinematographer order — shot/style, references, `MAIN CHARACTER` (the singer, else the first listed character, kept the visual focus), the animation beats, performance, one camera move, an Audio line (sound effects only, no music, unless the character sings) and an Avoid list (jump cuts, morphing, extra limbs, flicker, on-screen text). The `Transition` value itself is not stored: the scene document is at Firestore's 1000-expression rules limit, so `crossfade`/`match-cut` are not yet rendered in assembly.
- **Final video (slice 5):** `assemble_video` scenes carry `extendPreviousScene`; every shot change gets a 0.4 s dissolve (except the first shot and a scene that continues the previous clip, which is a hard join). The dissolve does **not** change the timeline: the outgoing clip holds its last frame and `xfade` blends it into the first 0.4 s of the incoming clip, so scene starts, voice-over placement and the `.srt` are unaffected. The wire segment gains optional `crossfadeInSec` (omitted when 0; an older renderer ignores it and cuts hard). The audio is rebuilt in a final pass and normalised to −14 LUFS (two-pass loudnorm, true peak −1.5 dBTP; a silent track is left alone). The master-audio flow no longer uses `-shortest`: the video is the timeline and the audio is padded or cut to it. Captions are never burned in — the client always sends `burnSubtitles: false`; the `.srt` is the caption deliverable.
- **`ideate_concept` (one-call ideation package):** `POST` body `{ idea, targetDurationSec?, audioNotes?, narrationMode?, agentModel?, projectId?, project: {title, targetAge, visualStyle}, candidates: [{id,name,tag?,styleDna?}], existingCast?: [{name}], places?: [{name,tag?,description?}] }` → `{ concept, look, outline: [{title, summary, mood, camera, audio, enter, exit, durationSec?}], outlineText, matches, newCharacters, newPlaces, creditsUsed, modelUsed }` (the last four are exactly the `suggest_cast` shapes). Nothing is saved; costs one agent-batch credit (ledger action "AI Concept Ideation"). Needs an idea, a concept, a look and ≥1 scene, otherwise `provider_error`. The client's "Ideate the whole concept" card (top of the Cast step, story flow) lets the creator edit it and on "Use this" stores the concept, `look` → `agentMemory.worldBible` and `outlineText` → `agentMemory.storyArcSummary` (≤ 1900 chars). The first script draft is then told to follow that outline (appended to the concept); a revision is not.
- **Look & continuity bible (replaces the director-only `worldBible`):** optional single-line `Look:` header in a TCS script (palette, key light, main set and props, render finish, continuity rules; ≤ 1200 chars). `validate_format` summary gains `look`. On save the client stores it as `agentMemory.worldBible` (same field and 2000-char rule, nothing new in Firestore) and re-applies it after every `recommend_scenes`/`direct_scenes` run, so the director can no longer overwrite it. The frame prompt now carries up to 1200 chars of it (was 450) and the clip prompt a 600-char `Look & Continuity:` line. `generate_script` asks the model for it, plus a 2–3 sentence art-directed `Setting`, camera that matches the framing, and a distinct `Exit`. Scripts without `Look:` stay valid.
- **Beat script (optional TCS fields, `Version: 1` unchanged):** per scene `Enter:` / `Exit:` (opening and closing pose/state, so scene N continues from N-1) and `Transition:` (`cut|crossfade|match-cut|continuous`, the hand-off into the NEXT scene; anything else is an issue), and a leading `(emotion, pace)` cue on a Dialogue line. `validate_format` scene summaries gain `enter`, `exit`, `transition` and `dialogue[].delivery`, and the `summary` gains `warnings: string[]` (not errors) for a valid script: dialogue that needs longer to say than the scene lasts (~2.2 words/s), and gaps in the timed Action beats. `generate_script` now asks the model for this format. Old scripts without these fields stay valid.
- `generate_script` body also accepts `characters[].tag` and `locations?: [{ name, description, tag? }]`; the prompt lists each as `@Tag = name: description` and the returned `issues` flag unknown tags.

## @Tags + Locations  *(character/location consistency)*
- **Tags:** every character and location has a unique `@Tag` (owner-wide, case-insensitive) derived from its name
  (`Mimi` → `@Mimi`); stored as `tag` on `/characters/{id}` (optional on legacy docs → derived) and `/locations/{id}`.
- **`/locations/{id}`** (Firestore-direct, owner-only, rules `isValidLocation`): `id, ownerId, projectId?, name, tag,
  description, referenceImages[≤5], createdAt, updatedAt`. `projectId == null` ⇒ Global. Images: Storage `locations/{uid}/**`.
- Function bodies for `recommend_scenes`, `direct_scenes`, `generate_frame`, `generate_scene_video` accept
  `locations?: [{ name, tag?, description, referenceImages: [url] }]`; characters accept `tag`. Scenes accept `locationTag`.
  The server also resolves any `@Tag` written in a scene's `visualPrompt`: tagged characters are added to the scene's
  roster (frames) and the tagged location's description (+ first reference image for frames) joins the prompt.
- `characters_generate` also accepts `kind: 'location'` (location prompt template, 16:9), `kind: 'group'` (several existing characters drawn together as one new character; `referenceImageUrls` = the members' main images, up to 5, 1:1), `kind: 'prop'` (single-object reference, 1:1 — used for recurring props like a red toy) and **edit mode**:
- `characters_generate` also accepts `referenceImageUrls: string[]` (≤ 3, **our Firebase Storage URLs only** — anything else is a 400): uploaded images the result should resemble (look/colours/outfit). Guidance only; they are never saved as the asset's image. Works with create and edit mode. A model reply with no image now returns a 502 whose message gives the reason (e.g. safety filter) instead of a generic one.
  `baseImageUrl` + `editInstruction` attach the current image and apply only the requested change (`prompt` may be blank).
  Ledger action reads "Edited …" in edit mode.
- **Scene `locationTag`** (optional `'@Tag'` string on `/projects/{id}/scenes/{sceneId}`, rules-validated, null ok): the
  library location the scene is set in. Set from the script's `Location:` field when scenes are built from a script, or
  via the scene card's location picker. The client sends it as `scene.locationTag` to `generate_frame` /
  `generate_scene_video` / `direct_scenes`; frames then attach the location's reference image + description.
  An explicit `locationTag` wins over an `@Tag` mentioned in `visualPrompt`.
- **Director assigns `locationTag`**: `recommend_scenes` and `direct_scenes` take the `locations` library, tell the model
  to pick one `@Tag` per scene (`locationTag` in its JSON schema), and return it on each `ScenePlan`. The server keeps only
  tags that exist in the library (case-insensitive, canonical casing returned); an unknown/hallucinated tag is dropped, and
  a missing one falls back to the first known `@Tag` in the scene's `visualPrompt`. `direct_scenes` never clears a scene's
  existing location (omitted/unknown ⇒ keep) and receives each scene's `currentLocationTag`.

### `narrationMode` (story flow) — consumed by
`generate_script` (`project.narrationMode`: script prompt rules — narrator-only has no character dialogue, characters-speak has no
Narrator, music-only has no Dialogue block), `recommend_scenes` and `direct_scenes` (`narrationMode`: narrator-only/music-only scenes
are never on-camera speech — `lipSyncIntensity` forced to `action_response`, no singer), `generate_scene` (`narrationMode`: a
`speaking` scene renders as silent acting), `generate_scene_voiceover` (`narrationMode`: 400 `validation` — music-only has no
voice-over; narrator-only refuses character lines; characters-speak refuses Narrator lines). Omitted/unknown = `mixed`.
