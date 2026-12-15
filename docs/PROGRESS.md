# ToneCraft — Project Progress Memory

> **Single source of truth for migration state.** The `orchestrator` agent reads this first every run to
> know what is done, how far along we are, what is pending, and what is next. **Every agent updates this
> file when it completes work** (check items, update the capability matrix, append to the changelog, bump
> "Last updated" + "Current focus"). Keep it accurate over pretty.

- **Last updated:** 2026-12-14 (Ideate step: one-call concept package (`ideate_concept`); earlier: look & continuity bible: script `Look:` header replaces the director-only worldBible, richer art-directed Setting, camera/framing agreement, lighting no longer forced generic; earlier: YouTube upload switched off; new flow slice 6: YouTube publishing — link a channel (OAuth, `youtube.upload` scope, token server-side only), upload an export private by default, optionally scheduled via `publishAt`, `madeForKids` required; earlier: new flow slice 5: final video — dissolves that keep the timeline exact, -14 LUFS mastering, no -shortest, captions never burned in, ffmpeg failures logged with their cause; earlier: new flow slice 4: structured shot prompt + continuity — opening/closing frames, continuous hand-off extends the previous clip, highlighted lead character; earlier: new flow slice 3: voice-over first — delivery cues reach the TTS style, scenes lengthened to measured narration, atempo cap 25→10 %; earlier: new flow slice 2: beat script — Enter/Exit/Transition + dialogue delivery cues + timing warnings, Shorts window 20–120 s; earlier: new flow slice 1: narrationMode on `feat/voiceover-first-flow`; earlier: clip generation capped at 720p + 360p draft toggle; earlier: Production steps restructured — Scenes / Artifacts / Music / Export, SRT + YouTube details, no in-app stitching (uncommitted); earlier: Shorts voice-over, background music with an AI-written prompt, and assembly mixing merged (#17, #18, #20); mix verified on dev's render service with synthetic media; no real-Short export and no live run of the AI prompt writer yet)
- **Branch:** `feat/flutter-clean-architecture-migration`
- **Current phase:** **Migration COMPLETE** — Phases A–G of the
  [EXECUTION_PLAN](./EXECUTION_PLAN.md) sequence have all landed on `main` (PR #1 migration umbrella,
  PR #2 Phase F, PR #3 Phase G). No feature phases remain.
- **Overall completion:** ~100% of code ported (Phase 0–4 complete, legacy deleted). Infra in place
  (Cloud Run ffmpeg render image + remote adapters, async jobs, `models.py`, GitHub Actions CI). The
  one-session-per-phase sequence (A–G) is fully done: A–E + G on the migration branch, F in parallel
  (PR #2); all three PRs now merged to `main`.
- **Current focus:** **Phase G (deferred niceties) is COMPLETE (2026-12-12).** Two slices, both web-safe.
  **(1) In-app video player** — added `video_player` + `chewie` (both web-safe; `video_player_web`
  resolved). `InlineVideoPlayer` (`apps/tonecraft_app/lib/design_system/video/`) is a lazy, tap-to-play
  poster→player: it builds the heavy `VideoPlayerController`/`ChewieController` only on tap, so a detail
  page with many clips never spins up a controller per card. Wired into the per-scene clip preview
  (`_ClipPreview`, poster = approved keyframe) and the final-export output card (`_OutputCard`). Pure
  `isPlayableVideoUrl` guard + a poster-state widget test. **(2) ffmpeg last-frame extension fallback** —
  when a scene extends the previous one but no native `previous_interaction_id` is available, the use case
  now extracts the previous clip's **final frame** (`VideoFrameExtractorPort` → ffmpeg on the Cloud Run
  render image, new `POST /extract-last-frame` route) and seeds a fresh image-conditioned shot from it,
  instead of refusing. Native chaining stays preferred; with neither source the legacy "render the previous
  scene first" guard still fires. The legacy **Files-API upload** path is **superseded** by this ffmpeg
  route (ADR-0002: ffmpeg already runs on Cloud Run), not a separate build. _Deferred:_ an audio waveform
  scrubber — the plan named no concrete package and it adds little over the player; left out to keep the
  phase bounded. **Gate:** ruff + mypy clean, **177 pytest** (+12); melos analyze 3/3 + test green;
  `flutter build web --release` compiles. See changelog (40). _Also COMPLETE:_ **Phase F (Phase 5
  hardening)** — admin allowlist UI + observability/error budgets + load/cost tests (changelog (39)); and
  the **Gemini rate-limit guard** (changelog (38)). _Earlier:_ **Phase E (infra: Cloud Run
  ffmpeg render image + GitHub Actions CI) is COMPLETE (2026-12-12).** (1) **Cloud Run render image** — `infra/cloudrun/` holds a `python:3.12-slim`+ffmpeg
  Dockerfile and a small Flask service (`server.py`: `POST /assemble` wire-JSON → `AssemblySpec` →
  `FfmpegMediaAssembler` → MP4 body; `GET /healthz`), shipping only the pure `tonecraft` media package (no
  firebase/google-genai on the render path). **(2) Remote adapter** — `RemoteMediaAssembler` (implements
  `MediaAssemblyPort`, POSTs the spec to the service via stdlib urllib, injectable transport + optional OIDC
  `token_provider`) + `RemoteMediaProbe` (ffmpeg lives on the image) + a single shared wire contract
  (`assembly_wire.py`, base64 media, imported by both sides). `container.py` selects remote vs in-process on
  **`ASSEMBLY_SERVICE_URL`**; assembly still flows through the Phase-D `JobCoordinator` unchanged.
  **Done-check:** built the image locally and rendered a **sample export** — two short test clips + a sine
  track POSTed to the running container returned a valid **1280×720 h264+aac MP4** (ffprobe-verified); exact
  commands in `infra/cloudrun/README.md`. **(3) GitHub Actions CI** (`.github/workflows/ci.yml`, push/PR):
  `functions` (clean venv → ruff+mypy+pytest, Python 3.11), `flutter` (melos bootstrap/analyze/test), `rules`
  (firestore 14 + storage 10 on the emulator, Temurin **JDK 25**). ffmpeg is NOT in CI (FakeMediaAssembler
  covers assembly). **Two fixes this phase were needed for a genuinely-green CI:** (a) a fresh `pip install`
  now pulls a py.typed werkzeug, so `bearer_token` was retyped against a `HeaderLookup` protocol (unblocks
  mypy's 12 `req.headers` errors); (b) the Dart workspace used a legacy `melos.yaml` that melos 8 (the
  installed version) can't read and melos 6 can't run on Dart 3.12 — **migrated to a Dart pub workspace**
  (root `pubspec.yaml` with `workspace:`/`melos:`, `resolution: workspace` per member, single root lockfile).
  **Gate:** ruff + mypy clean, **165 pytest** (+10); melos analyze 3/3 + test (app+domain) green. See
  changelog (37). _Earlier:_ **Phase D (infra: model catalog + async job pattern) is COMPLETE on the server
  side (2026-12-12).** (1) **Model catalog** — recovered `models.ts` from git history and ported the full
  descriptive catalog into `models.py`: `AgentModelOption`/`ImageModelOption`/`VideoModelProfile` dataclasses
  + the `AGENT_MODELS`/`IMAGE_MODELS`/`VIDEO_MODEL_PROFILES` lists + accessors/validators. Credit fields are
  **derived** from the existing tested credit dicts (one source of truth; a test asserts catalog == selection
  math), and ids are reconciled to the live Phase-C ids (video → `gemini-omni-flash-preview`). (2) **Async job
  pattern** (ARCHITECTURE §6) — `Job` entity (`JobStatus`/`JobType`), `JobStorePort` + `FirestoreJobStore`
  (writes a watchable `jobs/{jobId}` doc) + `InMemoryJobStore`, and a pure `JobCoordinator` (create
  `generating` → run → `ready`/`error`) wired into the frames/scenes/assembly handlers; the response now
  carries `jobId` alongside the result. `firestore.rules` gained an owner-readable, **server-only-write**
  `jobs/{jobId}` collection. Gate: ruff + mypy clean, **155 pytest** pass (+13). **Blocker cleared (2026-12-12):**
  installed **openjdk@25** (25.0.5.1) via Homebrew and repointed `JAVA_HOME` from `@17` → `@25` in `~/.zshrc`
  (Gradle 9.1.0/AGP 9.0.1 verified to still run on JDK 25); the rules emulator suite now runs **green on JDK 25 —
  14/14 firestore (incl. the 2 new `jobs` cases) + 10/10 storage**. Phase E's "unblock the emulator" prereq is met.
  Follow-ups (non-blocking): the Flutter job-doc watcher UI + flipping Functions to true fire-and-return.
  See changelog (35). _Earlier:_ **Phase C (live-key wiring) is COMPLETE (2026-12-12) — all 7 capabilities live-confirmed.**
  Every AI capability now returns a correctly-decoded domain result from a live call against the real Gemini
  key: director/text, recommend-scenes, transcribe-song, generate-frame (924 KB JPEG), generate-scene video
  (1.4 MB mp4), **generate-song (Lyria 2.97 MB mp3)**, **generate-voiceover (TTS: single 106 KB + multi
  60 KB mp3)**. The two earlier gaps were closed by studying the SDK endpoints: **Lyria + TTS run on the
  Interactions API, v1beta-only** — Lyria rewired to `lyria-3.5`, TTS rewired with fine-grained controls
  (single/multi voice 2–10, per-span mood/expression via `style`, configurable mime/language). Earlier
  fixes: video id → `gemini-omni-flash-preview`, transcribe id → `gemini-3.8-flash`. ruff + mypy clean,
  142 pytest pass. See changelog (34)+(33) + [reference/api-verification.md](./reference/api-verification.md).
  _Earlier:_ **Phase B (API & interface verification) is complete (2026-12-11)** — verified every
  Gemini adapter against the real **`google-genai` 3.9.0** SDK (static introspection, no live keys). The
  call shapes all validate (camelCase config works via pydantic `populate_by_name` + `to_camel` aliases),
  and **every model id in `models.py` is real** (they appear in the SDK's own model enum). One real bug
  fixed: `video_adapter` used `sdk.beta.interactions` (no `client.beta` exists) → `sdk.interactions`;
  its payload + `output_video` decode were otherwise correct. Pinned `google-genai>=3.9.0,<4`,
  `firebase-functions>=0.7.0,<1`, `firebase-admin>=7.8.0,<8`; `firebase-functions` handler API matches
  0.7.0. Findings cached in [reference/api-verification.md](./reference/api-verification.md). Functions
  gate green (ruff + mypy + 140 pytest). One residual to confirm live in Phase C: the Lyria music surface.
  _Earlier:_ **Phase A (environment unblock) is complete (2026-12-11)** — JDK 21 + the Firebase
  emulators now run; Functions discovery works (all 13 functions incl. `status`) and both security-rules
  suites pass on the emulator (Firestore Dirty-Dozen 12/12, storage 10/10). See Blockers + changelog (31).
  Earlier in Phase 5, work kicked off with the **Flutter web target**. The `web/` shell is scaffolded and
  branded (ToneCraft title, manifest, theme `#2563EB`), web is enabled, and `flutter build web --release`
  compiles clean — including a passing Wasm dry run — because the app was already web-safe (no
  `dart:io`/`File`/`Platform` anywhere in `lib/` or the shared packages; tests run on fakes). Removed the
  `flutter create` counter-app boilerplate test and documented the Firebase bootstrap as web-safe (the UI
  runs on fakes until `flutterfire configure` supplies `firebase_options.dart`, which stays deferred).
  Started the responsive audit: the studio list already adapts its grid (1/2/3 columns via `Breakpoints`),
  and the project detail page now caps + centers its content column (~820px) on tablet/web widths instead
  of stretching edge-to-edge. The **responsive audit is done**: studio + vault grids flow columns by width
  (`maxCrossAxisExtent`, phone→wide desktop) instead of a fixed 1/2/3; create sheets are capped/centred;
  sign-in/access-denied/status already centre their content (sign-in verified live on web at 1280 + 375).
  The **legacy parity gate has been re-run and now PASSES** — all four gaps are ported: the non-AI
  "Build Local Beat-Grid Timeline" (pure Dart `buildLocalBeatGrid` + "Free timeline" button, 0 credits);
  the **characters/projects edit UIs** (edit sheets, Firestore-direct, incl. the project credit budget);
  and the **Project Director Agent `agent-direct`** (the `direct_scenes` Function — scope all/single +
  custom instruction, refines the timeline without re-timing it and versions the memory file; "Direct all"
  + per-scene "Direct" UI). 22/23 routes at parity; the 23rd (`audio/sample`) is a dev-only demo,
  reclassified out-of-scope. **96 app + 13 domain + 140 pytest green; ruff/mypy + analyze clean.**
  With the gate passed, **`legacy/web-ts/` has been deleted** (old TS source recoverable from git history).
  Also open in Phase 5: `flutterfire configure` (needs a real project),
  load/observability. Deferred: live ffmpeg/Cloud Run image, an in-app video player, Files-API/ffmpeg
  video-extension fallbacks.
- **Next up:** **Migration landed** — all A–G phases are merged into `main` (PR #1 umbrella, PR #2 Phase F,
  PR #3 Phase G). No new feature phases remain. Deferred/non-blocking **infra follow-ups** (all need GCP
  creds, documented not run):
  (1) deploy the render image to Cloud Run (`infra/cloudrun/README.md`) and set `ASSEMBLY_SERVICE_URL` on the
  Functions — this also activates the Phase-G `RemoteVideoFrameExtractor`; (2) wire the `token_provider`
  OIDC token on both `RemoteMediaAssembler` and `RemoteVideoFrameExtractor` for the private service;
  (3) flip the long-job Functions to true **fire-and-return** (the Cloud Run image now exists to host it);
  (4) the Flutter **job-doc watcher** UI (client watches `jobs/{jobId}`); (5) surface the voiceover
  fine-grained controls (multi-voice/style) in the detail UI; (6) `flutterfire configure` for a real project.
  **Done (post-migration):** the **Gemini rate-limit guard** (changelog (38)).
- **Blockers (local testing):** **Phase A cleared both emulator blockers (2026-12-11).**
  1. ~~Firestore/Auth/Storage emulators need Java 21+~~ — **RESOLVED**: Oracle JDK 21.0.2 is installed; run
     the emulators with `JAVA_HOME=$(/usr/libexec/java_home -v 21)` (the default `java` is still Homebrew 17,
     so set JAVA_HOME per run rather than changing the system default).
  2. ~~Functions emulator discovery times out~~ — **RESOLVED**: `firebase emulators:start` discovers and
     lists all 13 functions incl. `status` (`/__/functions.yaml` → 200; the `status` endpoint returns valid
     JSON). The old `Timeout after 10000` does not reproduce with the complete `functions/venv`
     (firebase-functions 0.7.0 + functions-framework 3.10.3) under firebase-tools 15.39.0.
  - **Both rules suites run green on the emulator**: Firestore Dirty-Dozen **12/12**, storage rules **10/10**.
  - ~~**NEW (2026-12-12, Phase D): emulator blocked again — firebase-tools now requires JDK 25.**~~
    **RESOLVED (2026-12-12):** installed Homebrew **`openjdk@25`** (25.0.5.1, no sudo) and repointed `JAVA_HOME`
    `@17`→`@25` in `~/.zshrc` (new interactive shells now default to JDK 25; Gradle 9.1.0/AGP 9.0.1 verified to
    run on it). firebase-tools 15.39.0 `emulators:exec` now passes: **firestore 14/14 + storage 10/10 green**,
    no "drop support" warning. (firebase-tools 15.39.0 had `fail fast`-refused JDK 21 with _"Please install a
    JDK at version 25 or above."_)
  - Forward note: firebase-tools 16 will require JDK 25 — upgrade the JDK before bumping the CLI.
  - A Firebase CLI token was shared in chat and deliberately NOT used/stored; it should still be revoked.

## Status legend
`✅ done` · `🟡 in progress` · `⬜ pending` · `⛔ blocked` · `➖ n/a`

---

## Phase status
| Phase | Scope | Status |
|---|---|---|
| 0 | Foundation: docs, agentic setup, monorepo + skeletons, reference slice | ✅ done |
| 1 | Auth, allowlist/admin, Character Vault, rules + Dirty‑Dozen tests | ✅ done (rules run green on emulator) |
| 2 | Projects, audio, scripts, song/voiceover, transcription | ✅ done (live keys/emulator deferred) |
| 3 | AI Director (analyze/recommend/direct), starting frames, timeline review | 🟢 complete (analyze + agent-direct ported) |
| 4 | Video generation, Shorts, FFmpeg assembly/exports, ledger + estimates | 🟡 in progress |
| 5 | Web target, hardening, **delete legacy/web-ts** at parity | 🟡 in progress |

## Phase 5 checklist
- [x] Enable Flutter **web** target: `web/` shell scaffolded + branded (ToneCraft title/manifest/theme
      `#2563EB`), `flutter config --enable-web`. `flutter build web --release` compiles clean (Wasm dry
      run passes too) — the app was already web-safe (no `dart:io`/`File`/`Platform` in `lib/` or packages).
      Removed the `flutter create` counter-app boilerplate test; Firebase bootstrap documented web-safe
      (runs on fakes until `flutterfire configure` supplies `firebase_options.dart`).
- [x] Responsive audit across phone/tablet/web. Sign-in / access-denied / status already centre + cap
      their content (verified sign-in live on web at 1280 and 375 widths). Studio + vault grids switched
      from fixed 1/2/3 columns to `maxCrossAxisExtent` so cards keep a readable size and flow 1→N columns
      (phone → wide desktop); create bottom sheets capped at 640px (centred, not a full-width strip);
      detail page content column capped ~820px. Authed screens (grids, detail, sheets) audited in code —
      a live check needs Firebase auth, still deferred.
- [ ] `flutterfire configure` for a real project (web + native options) — deferred (needs a Firebase project)
- [x] Load/cost tests, observability, error budgets — **done (Phase F, 2026-12-12).** Structured per-request
      JSON logging + log-based metrics on the Functions backend, SLOs + error-budget policy
      ([reference/observability.md](./reference/observability.md)), and cost-model + sustained-load budget
      tests for the generation paths.
- [x] **Delete `legacy/web-ts/`** once every capability is at parity and tested (the parity gate) — **done 2026-12-11**

### Legacy parity gate — audit (2026-12-11, re-run): **PASSED → legacy DELETED**
Mapped all 23 legacy `server.ts` API routes to migrated state. **22 of 23 at parity**; the 23rd is a
droppable demo. Every real capability is now ported + tested, so the gate **passes** — `legacy/web-ts/`
can be deleted (held until explicit go-ahead, since deletion is irreversible):
- ~~`/api/projects/:id/analyze` (`local_grid`)~~ — **DONE**: pure Dart `buildLocalBeatGrid` + "Free
  timeline" button (0 credits, no AI); the AI mode is superseded by recommend-scenes.
- ~~**characters:update / projects:update edit UI** (rows 4, 11)~~ — **DONE**: edit sheets on each vault
  card (`controller.updateDetails`) and the project detail page (`controller.save`, incl. the credit
  budget). Firestore-direct, rules-enforced; 3 app tests.
- ~~`/api/projects/:id/agent-direct`~~ — **DONE (2026-12-11)**: the Project Director Agent
  `direct_scenes` Function (scope all/single + custom instruction) refines the timeline without
  re-timing it, versioning the memory file. Server use case + Gemini adapter + handler + Flutter repo +
  controller + "Direct all" / per-scene "Direct" UI; 14 pytest + 4 app tests.
- **`/api/audio/sample`** — server-only demo WAV generator (`isSample`), never wired in the legacy UI.
  **Reclassified as out-of-scope for v1** (a dev-only demo, not a product capability); not a blocker.
Decision (2026-12-11): all distinct capabilities ported; gate PASSED. **`legacy/web-ts/` deleted**
(44 files, 4.7M) with the owner's go-ahead; the old TypeScript source remains recoverable from git
history. Doc references updated (CLAUDE.md, this file, ADR 0007).

## Phase 0 checklist
- [x] Clone + explore legacy app; map domain and backend surface
- [x] Research Flutter clean architecture + Dart/Firebase backend options
- [x] Create migration branch; reorganize `legacy/web-ts/` + `infra/firebase/`
- [x] Planning docs: requirements, architecture, migration plan, ADRs, AI adapters, API contract
- [x] Agentic setup: `CLAUDE.md`, agents, skills, this progress memory
- [x] Monorepo scaffold: Dart workspace (`melos.yaml`) + shared packages
- [x] Flutter app skeleton (clean arch folders, core, design_system, Riverpod) — analyze clean, 3 tests pass
- [x] Shared packages: `tonecraft_domain`, `tonecraft_core` (Result/Failure, entities, ports)
- [x] Functions skeleton (Python layers, ports, container, registry, Gemini client stub) — ruff/mypy clean, 4 tests pass
- [x] `infra/firebase` + root `firebase.json`, `storage.rules`, indexes, emulator config
- [x] Reference vertical slice: `/status` (server use case + handler + Flutter screen + tests, both sides)
- [x] `.env.example` superset; `.gitignore` updated
- [x] Emulator run — **unblocked (Phase A, 2026-12-11)**: Java 21 selected via `JAVA_HOME` + Functions
      discovery working; Firestore Dirty-Dozen (12) + storage rules (10) suites pass on the emulator

---

## Capability matrix (porting tracker)
Legacy endpoint → new state. `svc` = backend, `ui` = Flutter feature, `tests` = unit/contract/integration.

| # | Capability | Phase | Contract | svc | ui | tests | Status |
|---|---|---|---|---|---|---|---|
| 1 | status/health | 0 | ✅ | ✅ | ✅ | ✅ | ✅ |
| 2 | characters:list | 1 | ✅ | ➖ | ✅ | ✅ | ✅ | _(Firestore-direct + rules)_ |
| 3 | characters:create | 1 | ✅ | ➖ | ✅ | ✅ | ✅ | _(Firestore-direct + rules)_ |
| 4 | characters:update | 1 | ✅ | ➖ | ✅ | ✅ | ✅ | _(edit sheet on each vault card → controller.updateDetails; 2 app tests)_ |
| 5 | characters:delete | 1 | ✅ | ➖ | ✅ | ✅ | ✅ |
| 6 | characters:generate (AI) | 1 | ✅ | ✅ | ✅ | ✅ | ✅ | _(fn + Gemini adapter + ledger; live keys deferred)_ |
| 7 | admin:allowlist (list/upsert/remove) | 1 | ✅ | ✅ | ✅ | ✅ | ✅ | _(Phase F: admin UI shipped — `/admin` Access Management page, admin-gated route + app-bar entry; `ApiAdminAllowlistRepository` → the admin-gated `admin_allowlist` Function; invite/pause/resume/change-role/revoke; 9 app tests)_ |
| 7 | audio:upload (+ffprobe) | 2 | ✅ | ✅ | ✅ | ✅ | ✅ | _(detail page: file picker -> Storage -> probe -> AudioAsset; storage.rules per-owner isolated + 10 rule tests, all green on the emulator; ffprobe live run deferred)_ |
| 8 | audio:sample | 2 | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 9 | projects:list | 2 | ✅ | ➖ | ✅ | ✅ | ✅ | _(Firestore-direct + rules)_ |
| 10 | projects:create | 2 | ✅ | ➖ | ✅ | ✅ | ✅ | _(Firestore-direct; full isValidProject shape)_ |
| 11 | projects:update | 2 | ✅ | ➖ | ✅ | ✅ | ✅ | _(edit sheet on the detail page → controller.save; title/concept/style/age + credit budget; 1 app test)_ |
| 12 | projects:delete | 2 | ✅ | ➖ | ✅ | ✅ | ✅ |
| 13 | projects:local-media | 2 | ➖ | ➖ | ➖ | ➖ | ➖ | _(superseded — local-FS recovery not needed with GCS/Firestore)_ |
| 14 | project:analyze | 3 | ➖ | ➖ | ✅ | ✅ | ✅ | _(local_grid "Free timeline" ported as a pure Dart `buildLocalBeatGrid` (0 credits, no AI) + a Scenes-section button that persists via the scene repo; 13 domain + 4 app tests. The AI `analyze` mode is superseded by recommend-scenes (row 19))_ |
| 15 | project:generate-script | 2 | ✅ | ✅ | ✅ | ✅ | ✅ | _(project detail page: Song lyrics / Story script buttons -> API -> persist scriptText; 27 Flutter green)_ |
| 16 | project:generate-song (Lyria) | 2 | ✅ | ✅ | ✅ | ✅ | ✅ | _(clip 6 / full 12 credits. **Phase C live: PASS** — rewired to `lyria-3.5` on the **Interactions API / v1beta** (`interactions.create` → `output_audio`); 2.97 MB mp3 → GeneratedAudio. Accepts custom lyrics + structure tags [Verse 1]/[Chorus] + style preamble)_ |
| 17 | project:generate-voiceover (TTS) | 2 | ✅ | ✅ | ✅ | ✅ | ✅ | _(single 2 / multi 4 credits. **Phase C live: PASS** — rewired to the **Interactions API / v1beta** (`gemini-3.8-flash{,-lite}-tts`). Fine-grained controls live-confirmed: single-voice `speech_config=[{voice}]` (106 KB mp3); multi-speaker 2–10 voices via `{speakers:[…]}` + per-turn speaker annotations (60 KB mp3); per-span mood/expression via `speech_metadata.style`; mime/language configurable. Port + handler extended (structured `turns`/`speakers`/`style`, back-compat); **per-scene multi-voice voice-over** `generate_scene_voiceover` + a **background-music bed** `generate_background_music` now build on it for Shorts — see the 2026-12-13/14 changelog)_ |
| 18 | project:transcribe-song | 2 | ✅ | ✅ | ✅ | ✅ | ✅ | _(detail page "Transcribe audio" -> persists transcriptText. **Phase C live: PASS** — decodes to RawTranscription after fixing the transcribe model `gemini-3.5-transcribe` (404, not in catalog) → `gemini-3.8-flash`; align `gemini-4-hydrogen` valid)_ |
| 19 | project:recommend-scenes | 3 | ⬜ | ✅ | ✅ | ✅ | ✅ | _(fn + Gemini director adapter; pure normalization tested; client: Scene domain + DTO + Firestore repo + recommend action + live timeline UI + agentMemory persisted to project.agentMemory. **Phase C live: PASS** — structured-JSON scene plan decodes to RawSceneRecommendation (`gemini-3.5-flash-lite`))_ |
| 20 | project:agent-direct | 3 | ✅ | ✅ | ✅ | ✅ | ✅ | _(Director Agent `direct_scenes` Function: scope all/single + custom instruction; patches direction fields without re-timing; 14 pytest + 4 app tests)_ |
| 21 | project:generate-frame | 3 | ⬜ | ✅ | ✅ | ✅ | ✅ | _(fn; draft 2 / final by model+size; char-sheet + prev-frame refs + reprompt; client: per-scene draft/final/reprompt + frame preview + approval gate; ffmpeg 640px draft later. **Phase C live: PASS** — `gemini-3.1-flash-lite-image` 1K returned a 924 KB JPEG decoding to GeneratedImage)_ |
| 22 | project:generate-scene (video) | 4 | ⬜ | ✅ | ✅ | ✅ | ✅ | _(fn; omni video from approved keyframe; lip-sync perf direction; 720p default, credits=dur×per-sec; native prev_interaction_id extension. Client: 16:9/9:16 buttons + clip preview + status persistence. **Phase G: inline `chewie` player** on the clip preview (tap-to-play, keyframe poster) + the **ffmpeg last-frame extension fallback** (no native interaction id → extract the previous clip's final frame on Cloud Run `POST /extract-last-frame` → seed a fresh image-conditioned shot; legacy Files-API upload path superseded, ADR-0002). **Phase C live: PASS** — decodes to GeneratedVideo (1.4 MB mp4, 360p/3s) after fixing the model id `gemini-omni-1.2-flash` (404) → `gemini-omni-flash-preview`; `interactions.create` path confirmed correct; **2026-12-13: frames-only references** — requires the approved final starting frame (else refused, nothing billed), never sends character sheets, extension = previous last frame + native chaining id; lean prompt = animation prompt + director notes; client **Direct all** batch-renders every scene)_ |
| 23 | project:assemble (ffmpeg) | 4 | ⬜ | ✅ | ✅ | ✅ | ✅ | _(fn; 16:9/9:16 export, Shorts selection + native_full, chorus reuse, karaoke SRT, animatic fallback; 0 extra credits. **Phase E: the ffmpeg render now runs on the Cloud Run image** — `RemoteMediaAssembler` POSTs the `AssemblySpec` to the service (selected by `ASSEMBLY_SERVICE_URL`), still wrapped in the Phase-D job lifecycle; sample export ffprobe-verified in Docker. Client: Export section + outputs persisted to project.outputs. **Phase G: in-app `chewie` player** on the export output card. GCP deploy later; **optional voice-over + music mix** (voice-overs fitted to their scenes, clip sound + music ducked under speech, music looped/faded; wire v2 only with a mix) — verified on the deployed render service)_ |
| 24 | ledger + cost estimates | 4 | ➖ | ✅ | ✅ | ✅ | ✅ | _(server writes entries + enforces per-project budget before every billed action via BudgetGuard; client: Firestore-direct owner/project ledger read + spend summary, pure credit estimator mirroring backend rates, budget bar; **account-wide view** on the dashboard + `/usage` page, 2026-12-13)_ |

Cross‑cutting:
| Item | Status |
|---|---|
| Google Sign‑In (client) | ✅ (firebase_auth + google_sign_in; needs flutterfire config for live run) |
| Allowlist gate (client self-check) | ✅ (FirestoreAllowlistRepository + router guard) |
| ID‑token verification + allowlist (server) | ✅ AuthorizeRequestUseCase (verify + allowlist); unit-tested via fakes, live Firebase deferred |
| Admin access management | ✅ server: ManageAllowlistUseCase + admin_allowlist function (admin-gated); 8 tests. **client (Phase F):** `/admin` Access Management page (admin-gated route + app-bar entry) → `ApiAdminAllowlistRepository` → the Function; invite/pause/resume/change-role/revoke; 9 app tests |
| Observability + error budgets (Functions) | ✅ (Phase F) structured per-request JSON logging (`infrastructure/observability`) via one `_run`/`_finish` path in main.py → Cloud Logging; fields drive log-based metrics (count/error-rate/latency/credits). SLOs + error-budget policy in reference/observability.md. Cost-model + sustained-load budget tests. Dashboard/alerts-as-IaC + tracing deferred (need GCP project) |
| Dirty-Dozen rules tests | ✅ 12/12 green on the emulator (Java 21, 2026-12-11) + storage rules 10/10 |
| firestore.rules ported + Dirty‑Dozen tests | ✅ ported; 12 Dirty-Dozen cases pass on the emulator |
| Cloud Run ffmpeg image | ✅ `infra/cloudrun/` Dockerfile (python:3.12-slim + ffmpeg) + Flask `server.py` (`/assemble`, `/extract-last-frame`, `/healthz`); `RemoteMediaAssembler` + `RemoteMediaProbe` + `RemoteVideoFrameExtractor` (Phase G) + shared `assembly_wire.py`/`frame_extraction_wire.py`; container selects on `ASSEMBLY_SERVICE_URL`. Built + sample export ffprobe-verified (1280×720 h264+aac). GCP deploy documented, not run (no creds) |
| In-app video player (Phase G) | ✅ `video_player` + `chewie` (web-safe; `video_player_web`). `InlineVideoPlayer` lazy tap-to-play (keyframe poster) on the scene clip preview + the export output card; `flutter build web --release` compiles. 3 app tests |
| Async job pattern (jobs collection + watchers) | 🟡 server done (Job entity + `JobStorePort`/`FirestoreJobStore` + `JobCoordinator`, wired into frames/scenes/assembly; `jobs/{jobId}` rules owner-read + server-only-write; coordinator tests; rules suite now green on JDK 25). Assembly runs through the Cloud Run image via `RemoteMediaAssembler`. Client watcher UI + true fire-and-return flip = follow-ups |
| Model catalog `models.py` (from models.ts) | ✅ full descriptive catalog ported (options/profiles + accessors/validators); credits derived from the tested dicts; live ids; 9 tests |
| CI (Dart + Python + emulator) | ✅ `.github/workflows/ci.yml` on push/PR — functions (ruff+mypy+pytest, clean venv, py3.11), flutter (melos analyze+test, Dart 3.12), rules (firestore 14 + storage 10 on the emulator, Temurin JDK 25). ffmpeg excluded (FakeMediaAssembler) |

---

## Changelog (newest first)

- 2026-12-14 — **Ideate the whole concept** (`feat/voiceover-first-flow`): new Function `ideate_concept` turns a rough idea + length + audio wishes into one package — refined concept, look & continuity bible, a scene outline (camera, mood, audio, enter/exit continuity) and cast/places (the `suggest_cast` shapes). Server: `application/ideation/ideate_concept_use_case.py` (pure prompt + tolerant parser, ledger-billed, budget + rate-limit guarded), `interface/ideation_handler.py`, container + `main.py` wiring. Client: `IdeationRepository` port, `ApiIdeationRepository`, `IdeateCard` at the top of the Cast step (story flow) with editable concept and look; "Use this" saves concept, look (`worldBible`) and outline (`storyArcSummary`), and the first script draft follows the outline. Tests: `test_ideate_concept.py` (5), `ideate_card_test.dart` (2). Not deployed (`ideate_concept` is a new function) and never run against the live model. **Known gaps:** accepting does not create the proposed characters/places (the Cast step's existing panel does that, via "Find cast"); audio wishes shape the outline text only, they don't pick or generate audio; the outline is stored in `storyArcSummary`, which the scene director rewrites after scenes are built.
- 2026-12-14 — **Look & continuity bible + art-directed scenes** (`feat/voiceover-first-flow`): a TCS script may carry a one-line `Look:` header (palette, light, set/props, render finish, continuity rules). The client stores it as `agentMemory.worldBible` on save and re-applies it after every scene recommend/direct run (the director can no longer overwrite it); frame prompts carry up to 1200 chars of it (was 450) and clip prompts a 600-char `Look & Continuity:` line. `generate_script` now asks for `Look:`, a 2–3 sentence `Setting` (place, light sources and colours, palette, 3–4 props), a Camera that agrees with the stated framing, and a distinct `Exit`. Frame prompt no longer forces generic "clean storybook lighting" (follows the scene's own light); the character-prominence rule yields to an explicit overhead/wide framing. Tests: `test_shot_prompt.py` (Look parse), `script_look_test.dart`. Not deployed; not yet seen on a real generation. **Known gap:** no single up-front "ideate" step (concept → bible → cast → scenes in one reviewable package) yet; the bible comes out of the script step.
- 2026-12-14 — **YouTube upload switched OFF for now** (`feat/voiceover-first-flow`): the code stays, tested, but is inert. `YOUTUBE_PUBLISH_ENABLED` (default off) gates it: while off the five YouTube functions are **not deployed** (`main.py` defines them only when it is `true`, so their secrets aren't required either), `publish_youtube`'s use case refuses (`youtube_not_configured`) as a backstop, and the app hides the Publish card (`kYoutubePublishEnabled = false` in `export_section.dart`). To re-enable: set the flag + the YOUTUBE_* values, flip the Dart constant, redeploy.
- 2026-12-14 — **New flow, slice 6: YouTube publishing with scheduling** (`feat/voiceover-first-flow`): the creator links their own YouTube channel once (Google OAuth web flow, scope `youtube.upload` only; `state` is HMAC-signed with a 10-minute expiry; the callback redirects only to a fixed `YOUTUBE_RETURN_URL`) and can then upload a finished export from the Export step, now or scheduled. **Google's refresh token stays on the server** (`youtubeAccounts/{uid}`, no Firestore rule, so unreadable from any client). Server: pure domain (`entities/youtube.py` validation — title ≤100, no `<>`, description ≤5000 bytes, tags ≤500, schedule ≥15 min and ≤1 year and private-only; `oauth_state.py`), three ports (`YoutubeOAuthPort`, `YoutubeUploadPort`, `YoutubeStorePort`), five use cases, a stdlib-urllib Google OAuth adapter and a resumable-upload adapter behind an injectable transport, Firestore store + in-memory fakes (the emulator uses the fakes: nothing is uploaded). Functions `youtube_connect|status|disconnect`, `publish_youtube` (1 GiB, 540 s) and `youtube_oauth_callback`; the YouTube secrets bind to these only. Safety: `madeForKids` must be stated; default private; the project must be the caller's; `videoUrl` must be one of our own `outputs/<projectId>_…` files (no arbitrary fetch); the response reports the privacy YouTube **actually set**, and the app says so when an unaudited API project is forced to private. `firestore.rules`: read-only owner `projects/{p}/publishing/youtube` + a test that the token collection is unreadable (rules suite 38/38). Client: `YoutubePublishRepository` port + API repo, a "Publish to YouTube" card (connect, kids yes/no, private/unlisted/public, schedule picker, confirmation, "public now" warning, result link). Contract entry 17f. Tests: `test_youtube_publish.py` (25), `youtube_publish_card_test.dart` (10). **Not live:** nothing is deployed, no Google call has been made, and none of this works until you (1) create a Google Cloud OAuth *web* client and enable the YouTube Data API v3, (2) register the `youtube_oauth_callback` URL as its redirect URI, (3) set `YOUTUBE_CLIENT_ID`, `YOUTUBE_REDIRECT_URI`, `YOUTUBE_RETURN_URL` and the secrets `YOUTUBE_CLIENT_SECRET` / `YOUTUBE_STATE_SECRET`, and (4) **start YouTube's API compliance audit** — until it passes, every upload stays private whatever was chosen. **Known gaps:** the Export step has no "make the final video" button (it only lists earlier stitched exports), so the card appears only once an export exists; thumbnail and `.srt` are not uploaded to YouTube; no scheduled-publish status check afterwards.
- 2026-12-14 — **New flow, slice 1: `narrationMode`** (`feat/voiceover-first-flow`): story projects now choose who tells the tale — `narrator_only`, `characters_speak`, `mixed` (the old behavior; what a project with none stored gets) or `music_only` (no voice-over at all; told through action + background music). Chosen in the create/edit project forms (story types only; default narrator only for new projects). Effects: script prompt rules per mode; scene planner/director never make narrator-only/music-only scenes on-camera speech; clip prompt becomes silent acting; the scene voice-over refuses a music-only project (and narrator-only character lines / characters-speak Narrator lines); the voice-over UI is hidden for music-only. Client sends `narrationMode` on script, recommend, direct, clip and voice-over calls. `firestore.rules` accepts `narrationMode` (create + update; rules suite 37/37). Tests: `test_narration_mode.py`, `narration_mode_test.dart`, DTO round-trip, rules. Not deployed. **Known gap:** scene timing for a music-only story still comes from whatever audio the project has — timing from script durations is slice 3 (voice-over-first).
- 2026-12-14 — Clip generation capped at 720p, with a 360p draft toggle (`fix/default-720p-draft-preview`): the client defaulted to 1080p (`Deliverables.resolution`, `VideoResolution.fromWire`), so every clip was billed at 7 credits/s instead of 4 even though the server default was 720p and FFmpeg already upscales to 1080p on export. Now the client defaults to 720p and decodes a stored 1080p/4k as 720p; the server (`select_video_resolution`) only accepts 360p/720p and bills 1080p/4k requests at 720p. New session-only **Draft preview (360p)** switch above "Generate all clips" renders 2 credits/s test clips; turn it off and Regenerate approved scenes for the final render (existing confirmed re-render). Not persisted, so no Firestore rules change. Tests: pytest, `video_resolution_test.dart`, `project_dto_test.dart`. Not yet deployed or checked against a real project's stored resolution.
- 2026-12-14 — Production steps restructured (committed 62e9962 on `feat/music-step-and-audio-downloads`): steps are now **Scenes → Artifacts → Background music → Export**. (1) **Scenes** holds only the plan and each scene's visual / animation / camera / voice-over *prompts*; the only generation is the **first frame** (the final-tier frame video is animated from — the draft/final split and Reprompt are gone from the UI) with approval. (2) **Artifacts** (new) makes each scene's clip (and, for Shorts, voice-over audio) one by one or all at once, previews it, and an *Edit animation & camera* dialog saves those prompts (media untouched) and can regenerate the clip. (3) **Background music** is its own step (Shorts only). (4) **Export** no longer stitches or mixes: it downloads every clip + audio file, **one combined `.srt`** (scenes laid end to end, spoken lines split by length), an **AI-written YouTube title / description / tags / thumbnail hook** (new `draft_youtube_metadata` Function + contract entry 17e; 1 agent credit, billed only on success) and a **thumbnail picker** (a first frame with the hook overlaid as a preview; the image downloads without the text — compositing needs a canvas the web build can't read cross-origin, so add the words in an editor). Artifacts/music/export are optional stages: they never gate or count toward progress. Old stitched exports are still listed read-only. Gate: ruff + mypy clean, pytest green (+9), melos-equivalent analyze clean, 362 app + 59 domain tests. **Not done:** `draft_youtube_metadata` is deployed to dev (returns 401 without a token) but has had no live model call; the assembly use case/endpoint stays in the codebase unused by the UI.
- 2026-12-13 — Scene references, deletion, groups, models: (1) `sceneCastFor` resolves a shared `@handle` to the cast/project character (was first match) and each scene card shows tiles for every character + location sent to the model. (2) Delete generated frames/clips per scene or all (`Scene.copyWith` clear flags). (3) Group characters: editor picks Global/project members, server `kind:'group'` (≤5 refs), `Character.memberCharacterIds` (rules + test, immutable); `scenesFromScript` swaps members for a group when a scene has >4 characters. (4) Frame errors: Gemini SDK errors mapped to plain reasons (429/5xx/400/auth), rate limits not retried. (5) Models: per-scene image/video pickers (saved in shared_preferences, keyed project+scene) + project-wide defaults in Edit project + `adviseSceneModels` recommender from Gemini limits (Omni: ≤6 refs, ≤2 characters get identity refs; frames ≤4 characters). Video model is **only** `gemini-omni-1.2-flash` (preview id removed; Veo 3.1 is shut down). Open: re-verify 1.2 live (404'd on 2026-12-11).
- **2026-12-12 (40)** — **Phase G (deferred niceties) DONE — final phase.** Two web-safe slices.
  **(1) In-app video player.** Added `video_player` + `chewie` (`video_player_web` resolved, so it runs on
  web too). New `InlineVideoPlayer` (`apps/tonecraft_app/lib/design_system/video/`) is a lazy tap-to-play
  poster→player — it builds the heavy `VideoPlayerController`/`ChewieController` only on a tap, so a detail
  page with many clips stays cheap. Wired into the per-scene clip preview (`_ClipPreview`, poster = approved
  keyframe) and the final-export output card (`_OutputCard`). Pure `isPlayableVideoUrl` guard + a poster-state
  widget test (3 app tests). `flutter build web --release` compiles; no `dart:io` in `lib/`.
  **(2) ffmpeg last-frame video-extension fallback.** When a scene extends the previous one but no native
  `previous_interaction_id` is available, `GenerateSceneUseCase` now extracts the previous clip's final frame
  and seeds a fresh image-conditioned shot from it, instead of refusing (two-tier continuity: native id →
  last-frame fallback → legacy guard). New `VideoFrameExtractorPort` + `FfmpegVideoFrameExtractor` (local) +
  `RemoteVideoFrameExtractor` (POSTs to the render service) + `frame_extraction_wire` + a `POST
  /extract-last-frame` route on the Cloud Run image; the container selects remote/local on
  `ASSEMBLY_SERVICE_URL`; the handler + Flutter video repo forward the previous clip URLs. The legacy
  **Files-API** upload path is **superseded** by this ffmpeg route (ADR-0002). +12 pytest (6 use-case
  fallback + 6 wire/remote). **Gate:** ruff + mypy clean (110 src files), **177 pytest**; melos analyze
  3/3 + test green. _Deferred:_ an audio waveform scrubber (no concrete package named by the plan; adds
  little over the player). This closes the A–G execution plan.
- **2026-12-12 (39)** — **Phase F (Phase 5 hardening) DONE.** Three workstreams.
  **(1) Admin allowlist UI** (capability #7, the last 🟡 → ✅). A new admin-only **Access Management** screen
  (`features/admin`): `AdminAllowlistPage` at `/admin` with an invite sheet (email + creator/viewer role +
  optional note) and a per-user manage menu (pause / resume / change role / revoke-with-confirm). Clean-arch
  slice mirroring Character Vault: `AdminAllowlistController` (invite/pause/resume/changeRole/revoke, each
  invalidating `allowlistProvider`) → `AdminAllowlistRepository` port → `ApiAdminAllowlistRepository` calling
  the already-built, **admin-gated `admin_allowlist` Function** (GET list / POST upsert / DELETE revoke). The
  previously-unused domain `AllowedUser` + `AdminAllowlistRepository` stubs modelled a different shape
  (displayName/addedBy/timestamps) than the backend actually serves, so they were realigned to the real wire
  contract `{email, role, active, note}`; added `ApiClient.deleteJson`. Admin-gating reuses the existing
  `accessDecisionProvider` (`isAdmin`): an admin-only app-bar entry on the studio page + an admin-gated route
  redirect (a non-admin who reaches `/admin` is bounced to `/projects`). 9 app tests (controller actions +
  email validation + failure state; DTO round-trip). **(2) Observability.** New
  `infrastructure/observability` — a pure, unit-tested `build_request_record` + stdout `emit` that writes **one
  structured JSON line per request** (severity, function, method, status, latencyMs, outcome =
  ok/client_error/server_error, plus creditsUsed·modelUsed·jobId on billed successes and errorCode on
  failures). main.py's 13 near-identical request bodies were collapsed into a single timed `_run`/`_finish`
  path that emits the record. Cloud Logging ingests the line as a structured entry; those fields are exactly
  what **log-based metrics** (request count, error rate, p95 latency, credits spent) read.
  `docs/reference/observability.md` documents the metric filters, per-path-group **SLOs** (control-plane /
  sync-gen / heavy-gen) and the **error-budget policy** — only 5xx spends the availability budget; 4xx is a
  caller problem tracked separately. **(3) Load/cost tests.** `test_generation_costs.py` locks the credit +
  USD cost of every billed path (video resolution×duration matrix, song clip/full, voiceover single/multi,
  draft<final frames, agent single/batch) and a representative full-project-render aggregate — pinned against
  `models.py` as the single source the client estimator + server BudgetGuard both read. `test_generation_
  load.py` drives thousands of guarded generations (fixed, mixed, and no-budget workloads) proving sustained
  spend **never crosses a project budget**, that the guard refuses the exact over-cap action, and that the
  spend-summation path stays linear (20k checks < 5 s). **Gate:** melos analyze 3/3 clean + **105 app tests**
  (+9); ruff + mypy clean, **190 pytest** (+18: 7 metrics, 8 cost, 4 load — parametrized). **Deferred
  (unchanged):** `flutterfire configure` (needs a real Firebase project); the observability dashboard +
  alert policies as IaC and distributed tracing (need a GCP project). **Next: Phase G.**
- **2026-12-12 (38)** — **Gemini rate-limit guard (self-contained, own PR).** Added a `RateLimitGuard`
  (`application/ratelimit/`) enforced at the same call site as `BudgetGuard`, just before each AI use case's
  Gemini call, so the backend refuses with a clean **429** (`code: rate_limited`, `retryAfterSeconds`)
  *before* hitting a provider quota instead of surfacing an opaque 429. Behind a `UsageCounterPort`: the
  `FirestoreUsageCounter` adapter keeps **fixed-window** counters in a server-only `rateLimits/` collection,
  reserved atomically via a transaction (shared across instances so a *global* cap isn't multiplied by the
  instance count); `InMemoryUsageCounter` fake backs tests. Three env-configured request-count limits, all
  default **OFF** (`0`): `GEMINI_RL_GLOBAL_RPM`, `GEMINI_RL_USER_RPM`, `GEMINI_RL_USER_RPD`
  (`RateLimitConfig` in `env_config.py`). Wired through `container.py` into all 9 AI use cases
  (optional `rate_limiter`, default `None`). `firestore.rules` denies all client access to `rateLimits`
  (Dirty-Dozen case 15). Design: [ADR-0008](./adr/0008-gemini-rate-limit-guard.md). **Gate:** ruff + mypy
  clean, **185 pytest** (+20: guard under/at/over, window rollover, multi-dimension, per-user isolation,
  config parsing, HTTP mapping, use-case wiring), rules **15/15** on the JDK-25 emulator.
- **2026-12-12 (37)** — **Phase E (infra: Cloud Run ffmpeg image + CI) DONE.**
  **(1) Cloud Run render image.** `infra/cloudrun/`: a `python:3.12-slim` + ffmpeg Dockerfile and a tiny
  Flask service (`server.py` — `POST /assemble` reconstructs the `AssemblySpec` from the posted wire JSON and
  runs the existing `FfmpegMediaAssembler`, returning the MP4 as the raw body; `GET /healthz`). The image
  ships only the pure `tonecraft` media package — the assembly path imports no firebase/google-genai — so it
  stays slim; build context is the repo root with a `.dockerignore` allowlisting that package + this dir;
  runs unprivileged under gunicorn. **(2) Remote adapter + wiring.** `RemoteMediaAssembler` (implements
  `MediaAssemblyPort`; POSTs the serialized spec to `{ASSEMBLY_SERVICE_URL}/assemble` via stdlib urllib —
  no new runtime dep — with an injectable transport for tests and an optional OIDC `token_provider` for a
  private service; non-200 → RuntimeError → mapped to `ProviderFailure`). `RemoteMediaProbe` reports ffmpeg
  available (it lives on the image) so `AssembleVideoUseCase` renders remotely instead of short-circuiting on
  the "ffmpeg unavailable" deferral. One shared pure wire contract, `assembly_wire.py`
  (`spec_to_payload`/`payload_to_spec`, media inline as base64, version-checked), is imported by both the
  adapter and the service. `container.py` selects `RemoteMediaAssembler`+`RemoteMediaProbe` when
  `ASSEMBLY_SERVICE_URL` is set, else the in-process ffmpeg path; assembly still flows through the Phase-D
  `JobCoordinator` unchanged (the domain stays pure — HTTP only in the adapter). **Done-check:** built the
  image and rendered a sample export — two short lavfi test clips + a sine track POSTed to the running
  container returned a valid **1280×720 h264+aac MP4** (ffprobe-verified); exact build/run/ffprobe commands in
  `infra/cloudrun/README.md`. CI does **not** run ffmpeg (FakeMediaAssembler covers assembly in pytest).
  **(3) GitHub Actions CI** (`.github/workflows/ci.yml`, push/PR, 3 jobs): *functions* — Python 3.11 (matches
  the python311 deploy runtime), clean venv from `requirements-dev.txt`, then ruff + mypy + pytest; *flutter* —
  Flutter 3.44.1 (Dart 3.12), melos 8.1.0, `melos bootstrap` + `run analyze` + `run test`; *rules* —
  firebase-tools 15.39.0 `emulators:exec` for firestore (14) + storage (10), on actions/setup-java **Temurin
  25** (the CLI refuses JDK < 25). **Two fixes required for a genuinely-green CI, not cosmetic:** (a) a fresh
  `pip install -r requirements.txt` now pulls a py.typed werkzeug, so mypy rejected all 12
  `bearer_token(req.headers)` call sites (`Headers` is not `Mapping[str,str]`) — retyped `bearer_token` to a
  structural `HeaderLookup` protocol (both a dict and werkzeug Headers satisfy it); (b) the Dart workspace used
  a legacy `melos.yaml` that **melos 8 (the installed version) ignores** and **melos 6 can't run on Dart 3.12**
  (it prompts about the unsupported SDK and aborts with no TTY), i.e. the workspace was unbuildable — migrated
  it to a **Dart pub workspace** (root `pubspec.yaml` with `workspace:` + the `melos:` config, `resolution:
  workspace` on each member, a single committed root lockfile; legacy `melos.yaml` removed). **Gate:** ruff +
  mypy clean, **165 pytest** (+10: wire round-trip/rejection, adapter post/error/auth, use-case-through-remote);
  `melos run analyze` 3/3 clean + `melos run test` (app + domain) green. **Follow-ups (non-blocking, need GCP
  creds):** deploy the image to Cloud Run + set `ASSEMBLY_SERVICE_URL`; wire the OIDC `token_provider`; flip the
  long jobs to true fire-and-return; the Flutter job-doc watcher UI. **Next: Phase F** (Phase 5 hardening).
- **2026-12-12 (36)** — **Emulator unblock (Phase E prerequisite) DONE.** firebase-tools 15.39.0 was
  `fail fast`-refusing JDK < 25 ("Please install a JDK at version 25 or above"), so the 14 Phase-D Firestore
  rules cases (incl. the 2 new `jobs` cases) couldn't run. Installed Homebrew **`openjdk@25`** (25.0.5.1,
  keg-only, **no sudo**) and repointed `~/.zshrc` `JAVA_HOME` `openjdk@17`→`openjdk@25` (+ refreshed the stale
  "Java 17 for Flutter/Android" comment). Confirmed the deliberately-pinned Flutter/Android toolchain still
  works on 25 before flipping the default: **Gradle 9.1.0 / AGP 9.0.1** launches its daemon on JDK 25
  (`gradlew --version` → `Launcher JVM: 25.0.5.1`). Both rules suites now green via `emulators:exec`:
  **firestore 14/14 + storage 10/10**, and the "firebase-tools@16 will drop JDK < 25" warning is gone.
  Updated `CLAUDE.md` (Commands + Verified toolchain) to JDK 25-as-default. Phase E (Cloud Run ffmpeg + CI)
  is now unblocked.
- **2026-12-12 (35)** — **Phase D (infra: model catalog + async job pattern) — server side DONE.**
  **(1) Model catalog.** Recovered the deleted `legacy/web-ts/src/lib/models.ts` from git history
  (`git show f4323ee^:…`) and ported its full descriptive catalog into `infrastructure/ai/models.py`:
  `AgentModelOption` / `ImageModelOption` / `VideoModelProfile` frozen dataclasses (with `to_contract()`
  camelCase), the `AGENT_MODELS` (3) / `IMAGE_MODELS` (3) / `VIDEO_MODEL_PROFILES` (4) lists, accessors
  (`get_agent_model_option` / `get_image_model_option` / `get_video_model_profile`) and validators
  (`is_valid_image_model` / `…_resolution` / `is_valid_video_model` / `…_resolution`). Every credit field is
  **derived from the existing (tested) credit dicts** (`_AGENT_MODELS`/`_IMAGE_CREDITS`/`_DRAFT_FRAME_CREDITS`/
  `_VIDEO_CREDITS_PER_SEC`) so the UI catalog and the billing math share ONE source — `test_model_catalog.py`
  asserts the equality. Ids reconciled to the live Phase-C ids: the video profiles use
  `gemini-omni-flash-preview` (the legacy `gemini-omni-1.2-flash` 404s), image/agent ids unchanged.
  **(2) Async job pattern** (ARCHITECTURE §6). New `domain/entities/job.py` — `Job` + `JobStatus`
  (generating/ready/error) + `JobType` (frame/scene/assembly); `JobStorePort` (`create`/`mark_ready`/
  `mark_error`); `FirestoreJobStore` (writes `jobs/{jobId}` via the Admin SDK, server timestamps) +
  `InMemoryJobStore` fake; a pure `application/jobs/JobCoordinator` that writes the `generating` doc, runs the
  use case (`Result[T]`), then flips the doc to `ready` (with the result contract) or `error`. Wired into the
  three long-job handlers (frames / scenes-video / assembly) via `container.job_coordinator()`; each response
  now carries `jobId` **plus** the original result keys (back-compatible with the pre-job synchronous
  contract, so the existing Flutter slices keep working). `firestore.rules` gained a `jobs/{jobId}` collection:
  owner-readable (`get`/`list`), **all client writes denied** (Admin SDK is the sole writer) — default-deny
  preserved. Tests: `test_model_catalog.py` (9) + `test_job_coordinator.py` (4: generating→ready with result,
  generating→error returns the failure, doc exists as `generating` before work runs, unique ids) + 2 new
  rules cases (13 ownership isolation on job docs, 14 server-only writes). **Gate: ruff + mypy clean, 155
  pytest pass (+13).** **Blocker:** the firestore-rules emulator suite could NOT be run — firebase-tools
  15.39.0 now refuses JDK < 25 (only JDK 21 installed); rules authored to the existing collection pattern,
  run deferred (see Blockers). **Follow-ups (non-blocking):** the Flutter job-doc **watcher** UI and flipping
  the Functions to true fire-and-return (couples to the Cloud Run image, Phase E). **Next: Phase E.**
- **2026-12-12 (34)** — **Phase C gaps CLOSED — all 7 capabilities now live-confirmed (7/7).** Studied the
  SDK's real endpoint/type definitions (not trial-and-error) and fixed both blocked capabilities against the
  live API. **Root cause:** Lyria + TTS live on the **Interactions API** and are **v1beta-only** (the default
  client is v1); the earlier `generate_content`/`generate_content_stream` + `generationConfig.speechConfig`
  paths were wrong. **generate-song (Lyria):** rewired to `lyria-3.5` via `interactions.create` (v1beta) →
  `output_audio`; live run returned a 2.97 MB mp3 → GeneratedAudio. Accepts custom lyrics + structure tags
  ([Verse 1]/[Chorus]). **generate-voiceover (TTS):** rewired to the Interactions API (v1beta,
  `gemini-3.8-flash{,-lite}-tts`) with full fine-grained controls — single-voice `speech_config=[{voice}]`
  (106 KB mp3 live) and multi-speaker 2–10 voices via `{speakers:[{speaker,voice}]}` + per-turn speaker
  annotations (60 KB mp3 live); per-span **mood/expression** via a `speech_metadata` annotation `style`;
  configurable `mime_type`/`language`. **Changes:** `GeminiClient.sdk(api_version=...)`; rewrote
  `lyria_adapter.py` + `tts_adapter.py`; extended `VoiceoverRequest`/`VoiceTurn` (ports) + the voiceover use
  case + handler to accept structured `turns`/`speakers`/`style` (all optional, single-voice call unchanged);
  `models.py` Lyria id → `lyria-3.5`. Tests updated + 2 new (single-voice style passthrough, structured
  multi-speaker routing). **Gate: ruff + mypy clean, 142 pytest pass.** `docs/reference/api-verification.md`
  updated with the exact request shapes. Note on fine-grained extras: pitch is not a discrete API field —
  pitch/mood/expression are driven by the `style` text; voices are the prebuilt set (Kore/Puck/Zephyr/
  Charon/Fenrir). **Phase C is now fully MET (7/7).** Next: Phase D.
- **2026-12-11 (33)** — **Phase C (live-key wiring) — PARTIAL (5/7 capabilities live-confirmed)**, real
  Gemini key from `.env`, cheapest params per call. **Key auth works**; the live endpoint is real
  (`generativelanguage.googleapis.com`) and forward-dated (old `gemini-2.0`/`1.5` are 404'd in favour of
  `gemini-3.8-flash`). Ran `c.models.list()` for the authoritative live catalog and reconciled every id:
  **PASS (decode into domain types):** director/text (`gemini-3.5-flash-lite`), recommend-scenes
  (RawSceneRecommendation, 2 scenes), transcribe-song (RawTranscription), generate-frame (GeneratedImage,
  924 KB JPEG), generate-scene video (GeneratedVideo, 1.4 MB mp4). **Two live-grounded fixes:** (a) video
  model `gemini-omni-1.2-flash` → **`gemini-omni-flash-preview`** (the real omni id; "only supports
  Interactions API", and `interactions.create` returns `output_video` — adapter path was already correct);
  (b) transcribe model `gemini-3.5-transcribe` (404) → **`gemini-3.8-flash`** (align `gemini-4-hydrogen`
  valid). Updated the two tests that pinned the old video id. **BLOCKED (documented, no live confirm):**
  generate-song (Lyria) — no `lyria-*`/sync music model exists; music is only the **async realtime
  websocket** `client.aio.live.music` (set_weighted_prompts/play/receive), so the `generate_content_stream`
  adapter needs a full async-session rewrite with an unknown realtime model id; generate-voiceover (TTS) —
  no `*-tts` model exists, `generationConfig.speechConfig` is rejected (400), and the omni Interactions
  `response_format:{type:audio}` path accepts but emits no audio (voice/format/modalities/audio params all
  rejected) — real TTS request shape is doc-blocked. **Credit note:** the live API bills via token usage
  metadata, not the app's internal "credit" units (`USD_PER_CREDIT=0.015`, legacy-ported); the credit
  estimates are an app-side economic model and compute correctly, but a live USD reconciliation needs the
  provider's price sheet (deferred). Functions gate green: **ruff + mypy clean, 140 pytest pass**. Findings
  appended to `docs/reference/api-verification.md`. **Next:** finish Phase C's two gaps (async live-music
  for Lyria; TTS request shape) when the API specifics are available, else proceed to Phase D.
- **2026-12-11 (32)** — **Phase B (API & interface verification) — DONE** (no live keys; static SDK
  introspection only). Installed the real SDK to introspect it: **`google-genai` current version is
  `3.9.0`**, not the "1.x" the plan assumed. **Call shapes:** every adapter's `generate_content` /
  `generate_content_stream` payload validates against the SDK's own pydantic models — the camelCase config
  keys work because the `types.*` models set `populate_by_name=True` + a `to_camel` alias_generator, so
  `responseMimeType`/`responseSchema`/`maxOutputTokens`/`responseModalities`/`speechConfig`/`imageConfig`
  and the `{"parts":[{"inlineData":{…}}]}` contents all round-trip cleanly. **Model ids:** every id in
  `models.py` and the adapters is **real** — they all appear in the SDK's `Interaction.model` enum (agent
  `gemini-3.5-flash-lite`/`-4-hydrogen`/`-4-neon`, image `-3.1-flash-lite-image`/`-3-pro-image`/
  `-nano-banana-3`, tts `-3.8-flash-tts`/`-lite-tts`, transcribe `-3.5-transcribe`, lyria
  `lyria-3-{pro,clip}-preview`, video `gemini-omni-1.2-flash`); no alias→real mapping layer is needed.
  **One bug fixed:** `video_adapter` called `sdk.beta.interactions.create(...)` but **`client.beta` does
  not exist** — corrected to `sdk.interactions.create(...)`; its image/text input items, the
  `response_format` video block, `previous_interaction_id` chaining, and the `output_video`
  (`VideoContent.data`/`.mime_type`) decode were all otherwise **correct** (validated against
  `CreateInteractionRequestBody`). **Pins:** `google-genai>=3.9.0,<4`, `firebase-functions>=0.7.0,<1`,
  `firebase-admin>=7.8.0,<8`; the `firebase-functions` handler API (`https_fn.on_request`/`Request`/
  `Response`, `options.set_global_options`/`MemoryOption`) matches the pinned 0.7.0. Findings cached in
  `docs/reference/api-verification.md`. Functions gate green: **ruff + mypy clean, 140 pytest pass**.
  **Residual (Phase C, live):** confirm the Lyria music surface (`generate_content_stream` vs
  `interactions`) and that each capability decodes into its domain type on one cheap live run.
  **Next: Phase C** (live-key wiring + emulator integration).
- **2026-12-11 (31)** — **Phase A (environment unblock) — DONE**. The two long-standing local-testing
  blockers are cleared, so the authored-but-never-run security-rules suites now execute. **(1) Java:** the
  machine already has Oracle **JDK 21.0.2** (the default `java` is Homebrew 17); the emulators run by
  selecting it per-run with `JAVA_HOME=$(/usr/libexec/java_home -v 21)` — no system default changed, no
  install needed. **(2) Functions discovery:** `firebase emulators:start` now discovers and lists all 13
  functions incl. `status` (`/__/functions.yaml` → 200; the `status` endpoint returns valid JSON). The old
  `Cannot determine backend specification. Timeout after 10000` does **not** reproduce with the complete
  `functions/venv` (firebase-functions **0.7.0** + functions-framework **3.10.3**) under firebase-tools
  **15.39.0** — the manifest also generates standalone in ~0.45s, so 0.7.0 is fine as pinned. **(3) Rules
  tests:** ran both suites via `emulators:exec` — **Firestore Dirty-Dozen 12/12** and **storage rules
  10/10** green (firestore-emulator v1.22.0, storage-rules-runtime v1.1.3; harness
  @firebase/rules-unit-testing 4.0.1 / firebase 11.10.0). Recorded the verified toolchain in CLAUDE.md
  "Commands"; gitignored the test `node_modules/` and committed the test lockfile. Forward note:
  firebase-tools 16 will require JDK 25. **Next: Phase B** (API/interface verification, no live keys).
- **2026-12-11 (30)** — Phase 5 **legacy deleted**. With the parity gate passed, removed `legacy/web-ts/`
  (44 files, 4.7M) from the tree; the old React/Express TypeScript source stays recoverable from git
  history. Updated the authoritative references — CLAUDE.md (golden rule #6, repo map, guardrail), this
  file, ADR 0007. The migration's reference app is now fully retired; the Flutter + Python stack stands on
  its own.
- **2026-12-11 (29)** — Phase 5 parity gap #4 (the **last capability**) **ported: the Project Director
  Agent (`agent-direct`)**. Full vertical slice: domain types (`RawScenePatch` / `RawDirectorResult` /
  `SceneDirectionResult`) + `SceneRedirectorPort`; a pure `DirectScenesUseCase` that refines the timeline
  (scope all/single + optional custom instruction) **without re-timing** — it patches only direction
  fields, versioning the Project Memory File and appending the instruction to `userDirectives`; a
  `GeminiSceneRedirectorAdapter` + fake; container wiring; a `direct_scenes` handler + Function. Flutter:
  `SceneDirectionRepository` + `ApiSceneDirectionRepository`, a `directScenes` controller action that
  persists the patched timeline + memory, and UI — a "Direct all (AI)" button plus a per-scene "Direct"
  action, both with an optional-instruction dialog. 14 pytest + 4 app tests; ruff/mypy + analyze clean.
  **Parity gate re-run → PASSED** (22/23; `audio/sample` reclassified out-of-scope). `legacy/web-ts/`
  can now be deleted on the owner's go-ahead.
- **2026-12-11 (28)** — Phase 5 parity gaps #2–3 **ported: the characters/projects edit UIs**. Both are
  non-AI Firestore-direct writes, so they stay client-side (no Function). Character Vault cards get an
  edit (pencil) action opening an edit sheet → new `CharacterVaultController.updateDetails` (name / role /
  style DNA, with validation; id, source and images preserved). The project detail page gets an edit
  action → existing `save`, editing title / concept / visual style / target age **and the credit budget**
  (ties into budget enforcement). 3 app tests (character persist + empty-name guard, project save);
  `FakeCharacterRepository` now records updates. 92 app tests green; analyze clean. Parity now 21/23 — only
  `agent-direct` remains (plus the droppable `audio/sample`). `legacy/web-ts/` still kept.
- **2026-12-11 (27)** — Phase 5 parity gap #1 **ported: local beat-grid "Free timeline"** (the legacy
  `/analyze` `local_grid`). Since it needs no AI/key, it migrated as a **pure Dart** `buildLocalBeatGrid`
  (`tonecraft_domain`) — not a Function — that chunks the audio into 8–12s scenes with section/cast/
  performance defaults (0 credits), persisted via the existing scene repo. New controller method
  `buildLocalTimeline` + a "Free timeline / Rebuild free grid" button beside "Recommend scenes" on the
  detail page. 13 domain + 4 app tests; analyze clean. Parity audit now 19/23; 3 gaps left (agent-direct,
  2 edit UIs). `legacy/web-ts/` still kept.
- **2026-12-11 (26)** — Phase 5 **legacy parity gate run — NOT passed** (analysis only; nothing deleted).
  Mapped all 23 `legacy/web-ts/server.ts` routes to migrated state: 18 resolved (17 at parity + local-media
  superseded by GCS), 5 open. Blockers: `/analyze` local beat-grid (non-AI 0-credit timeline), `/agent-direct`
  (per-scene agentic refinement) — both live legacy features with no migrated equivalent; `/audio/sample`
  (demo WAV, not in legacy UI, droppable); characters/projects **edit UIs** (repos+rules ready, no screen/tests).
  `legacy/web-ts/` kept until these are ported or consciously descoped. Audit recorded in the Phase 5 checklist.
- **2026-12-11 (25)** — Phase 5 **responsive audit** across all screens. Studio + character-vault grids
  moved from fixed 1/2/3 columns (`SliverGridDelegateWithFixedCrossAxisCount` by `Breakpoints`) to
  `SliverGridDelegateWithMaxCrossAxisExtent` (380 / 420) so cards keep a readable width and flow 1→N
  columns from phone to a wide desktop/web window; the now-unused `Breakpoints` import dropped from both.
  Create bottom sheets (new project / new character) capped at 640px so they centre on web instead of a
  full-width strip. Sign-in / access-denied / status were already centred + capped. Verified the web app
  boots and sign-in renders correctly in-browser at 1280 and 375 widths (served the release build; auth is
  invite-only so deeper screens need Firebase config, still deferred — audited in code). 85 app tests
  green; analyze clean; `flutter build web --release` clean.
- **2026-12-11 (24)** — Phase 5 start: **Flutter web target enabled**. Scaffolded `web/` (index.html +
  manifest + icons) via `flutter create --platforms web`, branded for ToneCraft (title, description,
  theme `#2563EB`, `orientation: any`), and ran `flutter config --enable-web`. `flutter build web
  --release` compiles clean and the Wasm dry run passes — the codebase was already web-safe (no
  `dart:io`/`File`/`Platform` in `lib/` or packages). Deleted the `flutter create` boilerplate
  `widget_test.dart` (counter template, would have failed), and documented `FirebaseBootstrap` as
  web-safe (web always needs explicit options, so it runs on fakes until `firebase_options.dart` exists).
  Responsive: project detail page now caps + centers its content column (~820px) on wide viewports
  (`MediaQuery` width → symmetric padding) instead of full-bleed; studio grid already adapted columns.
  85 app tests green (boilerplate removed); analyze clean.
- **2026-12-11 (23)** — Phase 4 **server-side budget enforcement** (Functions): a billed action is
  refused before any paid API call when it would exceed the project's credit budget. New `BudgetGuard`
  (`application/credits/budget_guard.py`) + two ports — `ProjectBudgetPort` (→ `FirestoreProjectBudget`,
  reads `projects/{id}.creditBudget`, owner-checked) and `LedgerReadPort` (→ `FirestoreLedgerRead`, sums
  the project's ledger spend). All 8 billed use cases (frame, scene, character, song, voice-over, director,
  script, transcribe) compute planned credits up front and call `guard.check(...)` before the AI call,
  returning `BudgetFailure` on overrun (no generation, storage or ledger write). Wired to every use case in
  `container.py`; guard is an optional ctor arg (absent = no cap) so existing tests are untouched, and
  unscoped ids (`""`/`project`/`vault`/None, e.g. global character vault) bypass the cap. No-budget and
  `≤0` budgets mean no cap; `==budget` is allowed, `>budget` refused. New `InMemoryLedgerRead` +
  `FakeProjectBudget` fakes, `test_budget_guard.py` (7) + `test_budget_enforcement.py` (5, incl. "paid call
  skipped" + prior-spend). 126 pytest green; ruff/mypy clean. Closes the ledger loop (client read/estimates
  + server write/enforce).
- **2026-12-11 (22)** — Phase 4 **credit ledger + estimates** (Flutter): surfaces spend + projected cost.
  New `CreditLedgerEntry` + `CreditSummary` + `LedgerRepository` (domain) and `FirestoreLedgerRepository`
  (owner/project-scoped read of `/creditLedger`, sorted newest-first in memory — no composite index); the
  Functions already append entries server-side via the Admin SDK. New pure `estimateProjectCost` in
  `credit.dart` mirrors the backend rates exactly (video per-sec by resolution, `_IMAGE_CREDITS`,
  draft/agent credits, chorus-reuse dedup, free reframe + assembly) and returns line-by-line credits +
  USD. UI: a Credits section with a projected-render-cost card (budget bar vs `project.creditBudget`) and
  the live per-project ledger (spend summary + charge list). New `FakeLedgerRepository` +
  `credit_estimate_test.dart` (11 cases) + `ledger_stream_test.dart` (2). 85 app tests green; analyze
  clean. Server-side budget enforcement deferred (the `BudgetFailure` type already exists for it).
- **2026-12-11 (21)** — Phase 4 **assembly client slice** (Flutter): wires the `assemble_video`
  backend. New `AssemblyRepository` port + `AssembledVideo` (domain) and `ApiAssemblyRepository`
  (posts format/audio/scenes/characters + deliverable flags). `Project` gains an `outputs`
  (`ProjectOutputs` of two `ProjectOutput` slots); `ProjectDto` reads/writes the rules-limited
  `outputs` map (keys `long16x9`/`short9x16`, only produced slots written). `assembleVideo` on the
  controller renders one ratio and persists the export onto the matching slot, forwarding subtitles /
  upscale / Shorts mode from the project. UI: an Export section with per-ratio Export/Re-export
  buttons (gated on audio + scenes), an animatic-fallback toggle, and a produced-outputs list with
  mode · duration · copy-link. New `FakeAssemblyRepository` + `assembly_test.dart` (7 cases) + DTO
  outputs round-trip tests (3). 72 app tests green; analyze clean. In-app video player deferred.
- **2026-12-11 (20)** — Phase 4 **video assembly** (backend): `assemble_video` stitches approved
  scene clips + master audio into one finished MP4 (16:9 long / 9:16 Shorts), ported from the legacy
  `/assemble`. New `MediaAssemblyPort` + `AssemblySpec`/`AssemblySegment` (domain); `FfmpegMediaAssembler`
  adapter (normalize each segment to target WxH/fps/yuv420p → slice per-scene audio window → concat →
  mux, burning a karaoke SRT or stream-copying; scratch dir, runs on Cloud Run per ADR-0002) +
  `FakeMediaProbe`/`FakeMediaAssembler`. `AssembleVideoUseCase` (pure planning): Shorts highlight
  selection with `native_full` override, chorus-reuse source mapping, per-scene duration + audio-start,
  cumulative SRT, target dims (1280×720 / 1920×1080 upscale / 1080×1920), clip-vs-animatic sourcing
  (final > draft > lead-char ref), output naming + mode label; no extra credits (no ledger write).
  Handler + `assemble_video` function (2 GB / 540 s) + container wiring. 114 pytest green (15 new);
  ruff + mypy clean. Client export UI + the live ffmpeg/Cloud Run image are deferred.
- **2026-12-11 (19)** — Phase 4 **video client slice** (Flutter): wires the `generate_scene` backend.
  New `VideoGenerationRepository` port + `GeneratedSceneVideo` (domain) and `ApiVideoGenerationRepository`
  (posts scene/previousScene/characters/agentMemory + resolution/videoModel from deliverables). `Scene`
  gains `clip{16x9,9x16}Url` + `videoInteractionId{16x9,9x16}` (+ `hasClip*` getters, copyWith, props);
  `SceneDto` reads/writes them (rules already allow the keys). `ProjectStudioController.generateScene`
  renders one aspect ratio and persists clip URL + native interaction id + `status*: ready`, leaving the
  other ratio untouched; a continuation forwards the previous scene so the server chains from its
  interaction id. UI: per-scene 16:9 / 9:16 clip buttons (gated on a starting frame, "Re-render" once a
  clip exists) + a clip-ready preview (keyframe with a play affordance). New `FakeVideoGenerationRepository`
  + `video_generation_test.dart` (9 cases: per-ratio persistence, resolution/model from deliverables,
  previous-scene chaining, world-bible forward, failure writes nothing). 62 app tests green; analyze clean.
  Deferred: an inline mp4 player (needs a video_player dep).
- **2026-12-11 (18)** — Phase 4 **generate-scene** (backend): per-scene video generation. New
  VideoGenerationPort + VideoGenerationRequest + VideoStoragePort + GeneratedVideo entity; GeminiOmni
  video adapter (v1beta `interactions`, maps inline bytes + interaction id, chains extensions via
  `previous_interaction_id`) + GcsVideoStorage + fakes. GenerateSceneUseCase: validates scene; selects
  model/resolution; clamps duration (extension 3–10s, fresh 3–15s); builds the fresh-vs-extension prompt
  with world-bible + reference notes; performance direction by lipSyncIntensity; locks the approved
  starting keyframe (final > draft) + up to character sheets as references; bills duration × per-sec
  (models.py select_video_model/select_video_resolution/clamp_video_duration/video_credits). Handler +
  generate_scene function + container wiring (video provider + video storage). 99 pytest green (12 new:
  validation, fresh 720p credits, 1080p per-sec, duration clamps, extension chaining + guard, aspect-aware
  prev id, provider failure, performance variants). ruff + mypy clean. Files-API/ffmpeg extension fallbacks
  + client slice deferred.
- **2026-12-11 (17)** — Phase 3 **director-memory persistence** (Flutter): close out the AI director loop.
  `Project` gains an optional `agentMemory` (ProjectMemory); `ProjectDto` reads/writes it as the
  rules-compat `agentMemory` map (every isValidAgentMemory key, ISO-string `updatedAt` — not a Firestore
  timestamp). `recommendScenes` now persists the director's memory onto the project alongside sceneCount,
  and `generateFrame` forwards `project.agentMemory.worldBible` to `generate_frame` so keyframes get
  world-bible continuity across sessions. 56 app tests green (DTO memory round-trip + required keys + ISO
  updatedAt; memory persisted on recommend; world-bible forwarded on frame). analyze + format clean. Phase
  3 app work complete; only ffmpeg 640px draft compaction stays deferred.
- **2026-12-11 (16)** — Phase 3 **frame + approval client** (Flutter): the per-scene review gate. New
  `FrameGenerationRepository` port + `GeneratedFrame`; `ApiFrameGenerationRepository` → `generate_frame`
  (builds the scene/previousScene/characters/agentMemory body). Controller `generateFrame` (draft/final,
  reprompt uses the current draft as base + bumps history) persists the URL + status onto the scene;
  `toggleSceneApproval` flips the gate. Each scene card gains Draft/Redraft + Final-frame buttons, a
  Reprompt dialog, an inline 16:9 frame preview, and an Approve toggle (enabled once a frame exists).
  Scene characters are matched from the vault by `characterIds` and passed as reference sheets. 52 app
  tests green (draft/final persistence, reprompt-as-base + history, previous-scene forwarding, provider
  failure, approval toggle). analyze + format clean.
- **2026-12-11 (15)** — Phase 3 **scenes client** (Flutter): the AI director surfaced in the app. New
  `Scene` + `ProjectMemory` domain entities and `SceneRepository` / `SceneRecommendationRepository`
  ports; a rules-compat `SceneDto` (every `isValidScene` hasAll key, null-for-optional strings, server
  timestamps — a test caught the missing `clip16x9Url`/`clip9x16Url` required keys); `FirestoreSceneRepository`
  (live `watchScenes`, atomic `replaceScenes` batch); `ApiSceneRecommendationRepository` →
  `recommend_scenes`. Controller `recommendScenes(project)` plans → stamps owner/project id → persists →
  syncs `sceneCount`. Project detail page gains a live scene timeline + "Recommend scenes" button. 47 app
  tests green (recommend action + DTO rules-compat). Director-memory persistence + per-scene frame/approval
  UI are the next slice.
- **2026-12-11 (14)** — Phase 3 **generate-frame** (backend): scene starting-keyframe generator. Draft
  (cheap: lite 2 / pro 3 / nano 4 credits, 1K) + final (model+size: e.g. pro 2K = 7) tiers via the
  ImageGenerationPort (extended with multimodal `reference_images`). Assembles up to 5 reference images —
  current frame (reprompt base), up to 4 locked character sheets, previous-scene keyframe — with the
  matching reference notes, plus worldBible/singer/camera/reprompt prompt lines (ported verbatim).
  select_frame_model/select_frame_size/frame_credits helpers. GenerateFrameUseCase + handler +
  generate_frame function + container wiring. 87 pytest green (10 new). ruff + mypy clean. (ffmpeg 640px
  draft compaction + live keys deferred.)
- **2026-12-11 (13)** — Phase 3 **recommend-scenes** (backend): the AI director. Scene domain
  (SectionType/LipSyncIntensity enums, RawScene, ScenePlan mirroring firestore.rules isValidScene,
  ProjectMemory, SceneRecommendationResult). SceneDirectorPort + Gemini structured-output adapter
  (16k tokens, JSON schema; attaches audio inline when transcript < 30 chars via MediaFetchPort) + fake.
  Pure, verbatim-ported normalization: contiguous 0..totalDuration partition, duration clamp (15s, or
  10s when extendPreviousScene), section/lip-sync/singer resolution, offscreen-singer clearing, chorus
  reuse (songs only), last-scene gap close; + resolve_total_duration/suggested_scene_count/planner
  (hydrogen default, neon on request) + ProjectMemory seeding. Bills agent_credits(planner,'all')
  (hydrogen 2 / neon 4). Handler + recommend_scenes function + container wiring. 77 pytest green (18 new),
  ruff + mypy clean. (Live keys deferred.)
- **2026-12-11 (12)** — Security: **storage.rules per-owner isolation**. Replaced the Phase-0
  authenticated-only baseline with default-deny + ownership isolation for client audio uploads
  (`audio/{uid}/**`) + upload hygiene (audio/* MIME, <50 MB). Generated media (Admin SDK, public URL)
  is unaffected; the allowlist stays in firestore.rules (Storage rules can't read Firestore). Added
  10 adversarial storage-rules tests (default-deny, isolation on read/write/delete, MIME + path hygiene)
  and a `test:emulator:storage` script. Emulator run deferred (Java 21).
- **2026-12-11 (11)** — Phase 2 **transcribe / song / voice-over** (client): project detail page gains
  "Transcribe audio" (when audio attached -> persists transcriptText), "Generate song" (from lyrics ->
  attaches AudioAsset) and "Voice-over" (from script -> attaches AudioAsset). New domain ports
  TranscriptionRepository (+ GeneratedTranscript) and AudioGenerationRepository (+ GeneratedAudioAsset);
  Api{Transcription,AudioGeneration}Repository adapters; providers; controller.transcribe / generateSong /
  generateVoiceover (guard clauses: audio / lyrics / script required). 37 Flutter green (6 new). analyze clean.
  Phase 2 AI capabilities now wired end to end (live keys/emulator deferred).
- **2026-12-11 (10)** — Phase 2 **audio upload** (client): project detail page gains an audio card.
  File picker (file_picker) -> upload bytes to Firebase Storage (`audio/{ownerId}/{projectId}/{file}`)
  -> probe via `audio_probe` (best-effort; attaches with durationSec 0 if ffprobe unavailable) ->
  AudioAsset persisted onto the project. New domain ports AudioUploader + AudioProbeRepository (+ AudioMetadata),
  FirebaseAudioUploader + ApiAudioProbeRepository adapters, providers, controller.uploadAudio. Added
  firebase_storage ^14 + file_picker ^8. 31 Flutter green (4 new). analyze clean. (storage.rules per-owner
  tightening + ffprobe live deferred.)
- **2026-12-11 (9)** — Phase 2 **client slice**: project detail page. Tapping a project card opens
  `/projects/:id`; "Song lyrics" / "Story script" buttons call `generate_script` via
  ApiScriptGenerationRepository and persist the draft onto `project.scriptText`. New domain port
  ScriptGenerationRepository (+ GeneratedScript / ScriptCastMember), provider, controller.generateScript,
  go_router route. 27 Flutter tests green (2 new: persist-on-success, failure-writes-nothing), analyze clean.
- **2026-12-11 (8)** — Phase 2 **audio backend** complete: audio_probe (MediaFetch→ffprobe metadata;
  client uploads to Storage direct), generate_song (Lyria: clip-preview 6 / pro-preview 12 credits,
  streaming adapter), generate_voiceover (TTS: lite 2 / multi 4 credits, voice allowlist Kore/Puck/Zephyr/
  Charon/Fenrir). New ports: AudioProbe, AudioStorage, MusicGeneration, Voiceover + StoredAudioResult/
  AudioMetadata/GeneratedAudio domain. Gemini Lyria + TTS adapters, GcsAudioStorage, ffprobe adapter,
  in-memory fakes. 3 functions wired. 59 pytest green, ruff + mypy clean. (ffprobe + live model keys deferred.)
- **2026-12-11 (7)** — Phase 2 **generate-script** (backend): Script domain (ScriptDocType lyric/
  storyscript, ScriptResult); GenerateScriptUseCase with pure, unit-tested prompt building (lyric vs
  storyscript templates ported verbatim, cast list w/ styleDna cap, user notes) + fence cleaning + agent-
  model credit billing (flash-lite 1 / hydrogen 2 / neon 4). TextGenerationPort + Gemini text adapter +
  fake. Agent-model catalog (select_agent_model, agent_credits) added to models. generate_script function
  wired. 43 pytest green, ruff + mypy clean.
- **2026-12-11 (6)** — Phase 2 **transcribe-song** (backend): Transcript domain (RawSegment/
  RawTranscription → normalized TranscriptSegment/TranscriptResult); TranscribeSongUseCase with pure,
  unit-tested segment normalization (contiguous, clamped, 0..total) + mm:ss transcript formatting + 2-credit
  ledger. MediaFetchPort + TranscriptionPort; two-step Gemini adapter (gemini-3.5-transcribe + gemini-4-
  hydrogen w/ JSON schema), GcsMediaFetch (http + gs://), in-memory fakes. transcribe_song function wired.
  33 pytest green, ruff + mypy clean.
- **2026-12-11 (5)** — Phase 2 **Projects CRUD** (client): shared domain Project + Deliverables + AudioAsset
  value objects and ProjectRepository port (mirrors isValidProject); Firestore-direct repo + DTO (full
  create shape, update-key discipline, optional-enum omission so null never fails an enum rule), providers
  (+newProjectId, projectProvider family), Project Studio page (list/create/delete, entry-method toggle)
  as the new landing route; added NotFoundFailure to core. 25 Flutter tests green, analyze clean.
- **2026-12-11 (4)** — Phase 1 **backend** done: server authorize gate (TokenVerifier + Allowlist ports →
  AuthorizeRequestUseCase; verify ID token + invite-only allowlist, admin short-circuit) and
  `characters_generate` function (ImageGeneration/ImageStorage/Ledger ports; ported legacy prompt +
  model/size selection + credit math at 0.015/credit; Gemini image adapter, GCS storage, Firestore
  append-only ledger). Admin allowlist management (`admin_allowlist` function, ManageAllowlistUseCase,
  admin-gated) with validation + admin-immutability. Dirty-Dozen rules suite authored (12 adversarial
  cases, infra/firebase/test) — emulator run deferred (Java 21 blocker). 24 pytest green, ruff + mypy clean.
- **2026-12-11 (3)** — Phase 1 **client** done: shared domain for auth/allowlist/characters (entities + ports);
  Google sign-in (firebase_auth + google_sign_in) + allowlist gate (Firestore self-check) + router guard;
  Character Vault (Firestore-direct CRUD + API-backed AI generation repo) with list/create/delete UI. Added
  dio auth-token interceptor + POST. 15 Flutter tests green, analyze clean. Also captured the owner's
  creative-intelligence requests in docs/FEATURE_BACKLOG.md. Backend authorize gate + generation function next.
- **2026-12-11 (2)** — Phase 0 **complete**: scaffolded Dart workspace (app + `tonecraft_core` +
  `tonecraft_domain`) and Python Functions backend (clean layers, ports, registry, container, Gemini client
  stub). Built the `/status` reference vertical slice end‑to‑end. Flutter: analyze clean, 3 tests pass.
  Functions: ruff + mypy clean, 4 tests pass. Added `firebase.json`/emulator config, `storage.rules`,
  `.env.example`, `.gitignore`, root README. Emulator run deferred (Java 21+ / firebase-tools version).
- **2026-12-11 (1)** — Phase 0 kickoff: explored legacy app; created branch; reorganized legacy/infra; wrote
  planning docs (requirements, architecture, migration, 6 ADRs, AI adapters, API contract, agentic workflow);
  authored `CLAUDE.md`, 7 agents, skills, and this progress memory.
- 2026-12-13 — Cast suggestion + Ideate/Manual script step. **Server:** new `suggest_cast` Function (contract in API_CONTRACT.md) — `SuggestCastUseCase` reads the concept, matches the creator's unused Global Characters and proposes new ones for gaps; pure prompt + tolerant JSON parser (drops invented ids, dedupes names, unknown role → Co-Star), 1 credit on the agent model, ledgered, no charge on provider/parse failure; ruff + mypy clean, +11 pytest. **Client:** `CastSuggestionRepository` port + `ApiCastSuggestionRepository`; Characters step gets a "Suggested cast" panel (Find characters → fits with role/reason + Add / Add all, missing characters + Create into the project) — nothing is saved until the creator taps, and the existing add/edit/remove UI is unchanged. Story **Script** step is now two chips: **Ideate** (project title/concept/cast already known; tap a cast chip to tag `@Name` in your thoughts → Generate → review/edit → Revise with AI → Done saves only a valid script) and **Manual** (Download template `.txt` via `TextFileSaver`, Upload script file, Done). melos analyze + test green (app 189, domain 29). _Not yet done:_ the same Ideate/Manual split for the song-flow Lyrics step.
- 2026-12-13 — Structured concept, character variants, song-flow Ideate/Manual. **Deployed** `suggest_cast` to `tonecraft-vklabs-dev` (`firebase deploy --only functions:suggest_cast --project dev`; returns 401 without a token). **Song Lyrics step** now mirrors the story Script step: Ideate (thoughts → Generate → review/edit → Revise with AI → Done) / Manual (template `.txt` + upload); `ideateLyrics` controller method; server lyric prompt now honours `currentScript` revisions (+1 pytest) — **needs `generate_script` redeploy to take effect**. **Concept** is a type-specific form (`concept_template.dart`/`concept_form.dart`): audience (target age), characters (type `@` or "Add character" → picker dialog; new names comma-separated, no `@`), plus questions per project type (rhyme/song/story/shorts); stored as labelled lines in the same `concept` string (old free-form concepts load into the first question); characters picked at create are pre-cast. **Character variants**: `Character.parentCharacterId` (domain, DTO, `firestore.rules` optional create-only key, rules suite 28/28); long-press a vault or cast card (or the outfit button) → "Develop new character from this" → editor opens pre-filled from the original, "What do you want to change?" edits the original image, save as Global or project, Done blocked until the look changes. melos analyze + test green (app 200, domain 29), pytest + ruff + mypy clean, storage rules 12/12. **Deployed to dev (2026-12-13):** `suggest_cast`, `generate_script`, and `firestore.rules`.
- 2026-12-13 — `@` mentions everywhere: reusable `CharacterMention` wrapper (typing `@` at a word start opens the character picker and inserts `@Tag`s at the cursor; mid-word `@` ignored; offers Global + this project's characters). Applied to the concept sections, story script (thoughts / editor / revise), song lyrics (thoughts / editor / revise) and the director-instruction and frame-refine dialogs. +4 widget tests.
- 2026-12-13 — Ideation limits: once a draft exists the first-draft inputs and 'Generate a new draft' are hidden (the revise box takes over) on the story Script and song Lyrics steps. An ideation window allows 10 AI rounds (first draft + revisions); at the cap Revise is replaced by 'Compact & start new ideation', which carries the latest text over as the starting point (revisions already send the full current text) and opens a fresh 10-round window (`IdeationSession`, client-side). +3 tests.
- 2026-12-13 — Generated scripts now tag characters with `@Tag`. Cause: the tagging rule only existed in the *locations* prompt block, and the story/lyric format examples showed bare names. Fix: the prompts always require `@Tag` for cast (Cast header, Characters, speakers, Action subjects, Setting/Action prose; never inside spoken/sung words), and a deterministic post-pass `tag_cast_mentions` (`domain/formats/script_tagging.py`) tags those positions even when the model used bare names (idempotent; longest name wins; unknown names untouched); inline-tag validation now knows cast handles. Client: building scenes resolves characters named by `@Tag` as well as display name (variants like `@MimiKitchen`). +8 pytest, +1 Flutter test. **`generate_script` needs a dev redeploy to take effect.**
- 2026-12-13 — Cast step now also recommends **props** and missed characters for visual consistency. `suggest_cast` takes the saved script/lyrics (song flow casts after lyrics) and the current cast names, and returns `newCharacters[].kind` = `character`|`prop` (props: recurring objects like a red toy / basket, ≤ 4, no role); `characters_generate` gains `kind: 'prop'` (single-object reference template). Panel: "Missing for consistency" list with Prop/Character chips and **Create** (description only) / **Generate** (AI reference image, image credits) → added to the project cast. After saving a story script, the snackbar offers "Check cast for missing". +3 pytest (suggest) +1 (prop image), +3 Flutter (props/script/existing-cast).
- 2026-12-13 — **Places** join the cast suggestions and the concept. `suggest_cast` now also receives the place library (`places`: Global + this project's) and returns `newPlaces[{name, description}]` (≤ 4, never a name/tag already in the library); the panel lists them with **Create** (description only) / **Generate** (AI 16:9 reference via `characters_generate` `kind:'location'`) and saves a project-scoped Location with its `@Tag`. The structured concept gains **Places you have in mind**: an *Add place* picker over Global places (→ `Places: @Tag` line) and a comma-separated *New places* box where typing `@` opens the same picker (→ `New places:` line). The `@` mention picker now offers characters **and** places (global + this project's) in one list, so tags work everywhere. Picker dialog height now follows the screen. +3 pytest, +3 Flutter cast_section, +3 concept_form, +2 mention tests. Docs: API_CONTRACT (`places`, `newPlaces`). Not done: place *variants* (e.g. kitchen at night).
- 2026-12-13 — **Deployed to dev (`tonecraft-vklabs-dev`):** `suggest_cast` (props + places), `characters_generate` (`kind:'prop'`), `generate_script` (@Tag characters fix). Unauthenticated POSTs answered, not live-tested with Gemini.
- 2026-12-13 — Fix: cast suggestions reported no props even when the concept named them. The prompt now has a dedicated required `props` output list (scan line by line, one prop per distinct item, e.g. red toy / blue toy) instead of one rule inside `newCharacters`; the parser reads it as roleless props (≤ 6, deduped against the cast). The API response shape is unchanged. Empty-state text now says "characters, props or places". +2 pytest. Not verified against live Gemini (key is in Secret Manager); **`suggest_cast` needs a dev redeploy**.
- 2026-12-13 — **Reference images for generation.** The character/location/prop editor now has **Add reference image** (≤ 3, thumbnails with remove) next to the existing **Upload** (which still sets the final image). `characters_generate` accepts `referenceImageUrls` (Storage URLs only, SSRF-guarded), attaches them to the image model with a "use as visual guidance" instruction. "Image model did not return an image" now reports why (safety filter / text-only reply) via a new `ImageGenerationError` and logs the cause server-side; nothing is billed on that path. +5 pytest, +4 Flutter. **`characters_generate` needs a dev redeploy.**
- 2026-12-13 — **Project details: ~200-word overview.** The structured concept now starts with an **Overview (about 200 words)** box for every project type ("Story overview…" / "Song overview…"), with a live `N / about 200 words` counter that only warns when far over (never blocks). Stored as an `Overview:` line in the concept string (no schema/rules change; total cap is still 2000 words); an old free-form concept now lands in Overview. +2 Flutter tests, 1 updated.
- 2026-12-13 — **Deployed to dev (`tonecraft-vklabs-dev`):** `suggest_cast` (props list fix) and `characters_generate` (reference images + clear no-image reason). Unauthenticated POSTs return 401; not live-tested with Gemini.

## How the orchestrator uses this file
1. Read **Current phase / focus / next up / blockers** + the capability matrix.
2. Pick the next `⬜`/`🟡` capability from the current phase in `MIGRATION_PLAN.md` order.
3. Delegate per `AGENTIC_WORKFLOW.md` (porter → backend/adapter → flutter → guardian/auditor).
4. On completion, update the matrix cells, check the phase checklist, append a changelog line, and bump the
   header fields. Never let this file drift from reality.
- 2026-12-13 — Added emulator-only `USE_FAKE_AI` flag (container binds fakes; refuses outside emulator) + tests; documented in ENV_SETUP.
- 2026-12-13 — Client nav rework (web/tablet): official Google-branded sign-in button; Dashboard shell with modern drawer (Dashboard, Global Characters, Profile; permanent on ≥1024px); new Profile page (account, Access Management for admins, logout); sub-pages use push + Back/Dashboard fallback. +4 widget tests (112 pass, analyze clean).
- 2026-12-13 — Characters: image gallery (main + back/left/right/front; `referenceImageViews`, Storage `characters/{uid}/**`); role removed from Character and moved to per-project `Project.castRoles` (rules + DTOs + API bodies); shared `confirmAction` dialog now guards every dangerous action (added to access-pending Sign out and admin Pause; delete/logout/revoke refactored onto it). Rules suites 18/18 + storage 11/11; app 119 + domain 13 pass, analyze clean.
- 2026-12-13 — Project Cast picker (`CastSection` on project detail): add vault characters, assign per-project role (`castRoles`), remove with confirm. +3 widget tests (122 app pass, analyze clean).
- 2026-12-13 — Fix: auto-dispose controllers (project/character/admin/sign-in) threw `Bad state: Future already completed` on slow actions (provider disposed mid-await, nothing listening); `_withState`/`_run` now hold `ref.keepAlive()` for the action. Regression test added.
- 2026-12-13 — New-project form: project type (rhyme/song/short story 2–5 min/long story 5–10 min → `Project.projectType`), 2000-word concept with copy icon, visual-style + target-age dropdowns, frame target (16:9 / 9:16 / both / audio-only → deliverables flags), credit budget; same controls in the edit sheet. Rules: `projectType` key + concept limit 4000→20000 chars (rules 18/18 pass). +4 tests (app analyze clean).
- 2026-12-13 — Flows slice 1: ToneCraft Transcript Format (TCT v1: lullaby/text/humming/instrumental, exact contiguous durations) and Script Format (TCS v1: per-scene duration/mood/characters/camera/dialogue/actions) — pure parsers+validators with line-numbered errors in `functions/tonecraft/domain/formats/`, spec in docs/FORMATS.md, +4 pytest (full suite, ruff, mypy clean). Also: flat app bar/no-shadow theme, project card overflow fix. NEXT: wire validate endpoints + AI emit TCS/TCT, then song flow steps, then story flow steps.
- 2026-12-13 — Flows slice 2 (backend): `validate_format` function + use case, `transcribe_song` returns `tctText`, `generate_script` storyscript emits TCS v1 and returns validation `issues`. +3 pytest (all green, ruff/mypy clean). NB: an over-broad `ruff format` touched unrelated functions/ files — revert those (git checkout) before commit, keeping only the six files for this slice. NEXT: Flutter song flow + story flow steps.
- 2026-12-13 — Flows slice 3 (app, song flow): rhyme/song projects now run Lyrics & audio → Transcript → Characters → Scenes → Export. Lyrics & audio: upload .txt / type / AI ideate lyrics, then upload or AI-generate audio (done only when BOTH exist). Transcript: generates the timed TCT (`tctText`), shows typed segments with durations, editable with server-side `validate_format` (line-numbered issues; saved only if valid). New: `FormatValidationRepository` port+API impl, `transcript_view.dart`, `song_steps.dart`, flow-aware `ProjectProgress.steps`. Stories/legacy keep the old four steps. +10 tests (139 app pass, analyze clean). NEXT: story flow (TCS script step + per-scene video/audio with lip sync).
- 2026-12-13 — Flows slice 4 (story flow): stories run Characters → Script → Scenes & video → Export. Script step: AI ideate (TCS v1 with the project cast) / upload / paste, server validation with line-numbered issues, only a valid script is saved. Scenes are built free from the script (duration, characters, who-does-what-when visual prompt, dialogue, audio direction, camera). New `speaking` lip-sync mode (backend prompt + rules + Director keeps it); story export keeps each clip's own speech (`useClipAudio`, real-ffmpeg-tested). +20 app tests (150 pass), +8 pytest (full suite green, ruff/mypy clean), rules 20/20. NOT yet verified live: Omni actually producing lip-synced speech from the prompt; scene adjustments reuse the existing scene editor/Director.
- 2026-12-13 — Render service (dev): Functions now send an OIDC identity token to the private Cloud Run render service (`infrastructure/media/oidc.py`, wired for assembler + frame extractor; +2 pytest). Render image builds and renders story-mode (clip audio, no master) locally in Docker (video+audio verified). Added `infra/cloudrun/deploy_dev.sh` + `cloudbuild.yaml` (dev-only guard). PENDING: run the script (needs gcloud login) then redeploy Functions.
- 2026-12-13 — Render service DEPLOYED to dev: private Cloud Run `tonecraft-render` (us-central1), invoker = Functions SA, ASSEMBLY_SERVICE_URL set in functions/.env.dev and Functions redeployed. Verified: anon 403, authed reaches /assemble (400 on empty spec). NB Cloud Run reserves /healthz (404). Not yet verified: a real export from the app.
- 2026-12-13 — Export is optional + clips always downloadable: the Export row is never locked; its page leads with 'Download clips' (every generated scene clip, per file or 'Download all', named `<project>_sceneNN_16x9.mp4`) via the OS share sheet (web: opens the URL), independent of the render server; stitching is labelled optional and a failure points the creator to the clip downloads. New `ClipDownloader` port + `ShareClipDownloader` (share_plus, url_launcher). +5 tests (154 app pass). Not yet tried on a device.
- 2026-12-13 — Per-scene download: each scene card shows a download icon once a clip exists (saves that scene's 16:9/9:16 clips). Fixed two existing scene-card bugs found on the way: a `Spacer` inside a `Wrap` (layout assertion in debug) and the scene number showing index+1 (rules/beat-grid indices are already 1-based). +1 test (155 app pass).
- 2026-12-13 — Bug: adding characters failed on dev — Storage rejected character image uploads (403) because the new `characters/{uid}/**` storage rule was never deployed. Deployed storage rules (11/11 tests) + re-released Firestore rules to dev; added a rules regression test for the project cast update shape (rules 21/21). Lesson: deploy `storage` rules whenever storage.rules changes.
- 2026-12-13 — Project-specific characters: the Characters step now offers 'New character for this project' (stored with projectId, shown as 'This project only') and 'Add from Global Characters'; project-only characters get a 'Save to global' action (clears projectId, keeps the id so the cast still resolves); removing a project-only character from the cast deletes it (confirmed). Global Characters page lists only global characters; the cast picker offers only global ones. +3 widget tests (158 app), +1 rules test (22/22). No backend/rules change, nothing to deploy.
- 2026-12-13 — Character image rules: PNG/JPEG/WebP only (by magic bytes), ≤5 MB, short side ≥512 px, long side ≤2048 px (client downscales), main image square→3:4. Enforced in the client (`CharacterImagePolicy` + `CharacterImagePreparer`, exact per-rule messages incl. actual size/format, validated at pick time and again before upload), `storage.rules` (png/jpeg/webp, ≤5 MB; rules test 12), and Functions (`domain/character_images.py`: frame/scene character references that are unsupported/oversized are skipped, mislabeled mime corrected). Contract updated. Tests: domain 24, app 162, functions 251, storage rules 12/12. **Storage rules need redeploying to dev.**
- 2026-12-13 — Story script re-ideation: once the Script step has a script, a 'Ask AI to change the script' box + 'Re-ideate with changes' sends the current script and the requested changes (`generate_script` gains `currentScript`; the model revises instead of rewriting). Cast and concept are always taken from the project's own characters/concept; first-time ideation is unchanged ('Start over with AI' regenerates from scratch). Tests: functions prompt test, app widget test. **Functions need redeploying to dev.**
- 2026-12-13 — Bug: Scenes page showed 'Could not load scenes / You do not have access to these scenes'. The scenes `list` rule checks `resource.data.ownerId`, so Firestore denies any scenes query that does not constrain `ownerId`; `watchScenes` and `replaceScenes` queried unconstrained. Both now use `where('ownerId' == uid)`; rules unchanged (new rules test proves unconstrained list is denied, constrained owner list allowed, other users denied). Client-only fix: rebuild the app, no deploy needed.
- 2026-12-13 — Character consistency in frames + batch frame actions. Frames now send ALL of a character's views (main first, round-robin across characters, one slot reserved for the previous keyframe), the prompt carries a CHARACTER CONSISTENCY lock (references override text, only listed characters appear; previous keyframe is palette-only), and the client refuses to generate a frame for a character with no image (no credits spent) and falls back to the project cast when a scene lists no characters. Scenes tab gains 'Draft all frames' (sequential, skips existing drafts, 'Redraft all' when all exist, stops at first failure with progress) and 'Approve all'. Scene video still sends only the main image. **Functions need redeploying to dev.**
- 2026-12-13 — Character/Location @Tags, slice 1 (backend): pure `domain/tags.py` (`make_tag`, `extract_tags`, `unresolved_tags`); TCS script format accepts `@Mimi` names, optional `Location:` field, and validates unknown `@Tag`s / locations against caller-supplied libraries; `validate_format` + `generate_script` take `locations`, script prompt lists `@Tag = name: description`. +6 pytest. _Pending:_ Location entity + Firestore rules, `tag` on characters, Flow-style character editor, global/project move page, tag context in scene/frame/audio prompts.
- 2026-12-13 — @Tags slice 2: `locations` Firestore collection + `tag` on characters (rules + storage path; rules suites firestore 26/26, storage 12/12 green); Dart `Tag`, `Location`, `LocationRepository`, Firestore repo + providers (tag-uniqueness check); Functions: shared `domain/locations.py` (`LocationRef`, `locations_block`), tag/location context injected into recommend/direct scenes, frame (resolves `@Tag` mentions, adds location reference image) and scene-video prompts; client sends character `tag`. Tests: pytest all green (+9 in test_tags), dart domain 27, app 168. _Pending:_ Flutter locations vault UI + sending `locations`, Flow-style character editor, move-to-global page, client-side unknown-tag block before scene generation.
- 2026-12-13 — @Tags slice 3 (client UI): Flow-style `AssetEditorView` (name + @tag preview, info, hero image, 'What do you want to change?' bar with image-model dropdown, version history, Global/project scope) shared by new `CharacterEditorPage` (`/vault/:id`) and `LocationEditorPage` (`/locations/:id`); `LocationVaultPage` + drawer entry; project `PlacesSection`; `MoveToGlobalPage` (`/vault/move`: pick a project → move its characters/locations to global) replaces the per-project 'Save to global' button; API repos send `locations` via an injected supplier; validate_format sends names+tags+location tags; `recommendScenes`/`directScenes` refuse unknown `@Tag`s (`unresolvedTagFailure`). Server: `characters_generate` gains `kind:'location'` + edit mode (`baseImageUrl`+`editInstruction`). Tests: pytest green (+3), dart domain 27, app 174. _Not done:_ per-scene `locationTag` picker in the scene editor, tag autocomplete in the script editor, live-model/emulator check of edit mode.
- 2026-12-13 — Per-scene location picker: `Scene.locationTag` (domain, Firestore DTO, `firestore.rules` scene validation + update allow-list; rules suite 27/27), chip-style picker on each scene card (this project's places + Global, 'No location', warns when the tag no longer resolves), `Location:` from scripts carried onto scenes, `locationTag` sent in frame/video/direction payloads. Tests: pytest green, dart domain 29, app 174. _Not done:_ the director agent doesn't yet assign `locationTag` itself.
- 2026-12-13 — Director assigns `locationTag`: `recommend_scenes`/`direct_scenes` prompts list locations and ask for one tag per scene; `locationTag` added to both Gemini JSON schemas, `RawScene`/`RawScenePatch`/`ScenePlan` (+ contract); pure `resolve_location_tag` validates against the library (drops hallucinated tags, infers from `@Tag` in the prompt); direct merge keeps/sets/infers and never clears. Tests: pytest green (+4), app 175. Branch `feat/director-location-tag`.
- 2026-12-13 — YouTube Shorts project types: `ProjectType.rhymeShort`/`storyShort` (`rhyme_short`/`story_short`; 9:16 only, 20–60 s) in domain + `firestore.rules` allow-list (rules suite 27/27) + UI locks the frame picker to 9:16; `validate_format` takes optional `projectType` and rejects scripts outside 20–60 s for Shorts types (pytest + client tests green).
- 2026-12-13 — Rhyme Shorts 20–60 s enforcement: shared `domain/shorts.py`; `generate_song` (optional `projectType`) rejects full tracks and out-of-window songs before storing/billing; `transcribe_song` rejects out-of-window audio before billing; client sends `projectType`, `ProjectType.durationProblem` blocks over/under-length uploads and generated songs (pytest + 179 Flutter tests green). Not yet deployed.
- 2026-12-13 — **Video generation is frames-only; "Direct all" now generates the videos.** Pipeline: scenes from script (visual + animation prompts) → draft frames → user edits/regenerates → final starting frames → approve → **Direct all** → final video. Server (`generate_scene_use_case.py`): a clip **requires the scene's approved final starting frame** (draft doesn't count) — otherwise `ValidationFailure` before budget/rate/storage/ledger; **character sheets are never sent to the video model** (they are only for frame generation); max two images — the starting frame + (extensions) the previous clip's last frame (ffmpeg `VideoFrameExtractorPort` on the Cloud Run render image); native `previous_interaction_id` chaining is sent too when known (an extension needs the id or the last frame, else "generate the previous scene first"); prompt trimmed to art style + reference roles + animation prompt (scene action if none) + director notes + performance + camera (no world bible / location / prominence blocks). Client: `generateScene` refuses early without a final frame; new `generateAllClips` + **Direct all** button (enabled only when every scene has an approved final frame; confirm dialog shows clip count and estimated credits via new domain `clipCredits`; sequential, skips existing clips, stops on budget/auth/rate/network, per-scene failures don't stop the run); **regular projects render 16:9 only** (`directAllRatios`; Shorts types 9:16) — the vertical Shorts flow is a later, out-of-scope slice; the old AI director button is now **Refine prompts (AI)**. `ASSEMBLY_SERVICE_URL` already set on dev (`functions/.env.dev`, live on `generate_scene`; render service up). Deployed `generate_scene` to `tonecraft-vklabs-dev` (frames-only + chaining + lean prompt); Direct all is client-only. pytest/ruff/mypy clean, Flutter analyze clean, app tests 267 green. Not live-tested with real generation. PR #13.
- 2026-12-13 — **Account-wide usage ledger (client only).** The server already wrote every billed action to `/creditLedger` (vault charges as "Global Character Vault"), but the UI only showed it per project. Added `accountLedgerStreamProvider` (owner-scoped, reuses `LedgerRepository`), a dashboard `UsageSummaryCard` (credits used · ~USD · request count + Details) and a `UsagePage` at `/usage` (drawer entry "Usage & Credits"): totals, per-project spend chips incl. the global vault, project filter, and every request newest-first (action, time, project, model, credits, signed-in email). No backend, rules or contract changes; nothing to deploy. Ledger has no actor field beyond `ownerId`, so an all-users admin view needs a new admin-only endpoint (not built); failed/blocked calls aren't ledgered. +1 Flutter test; analyze clean, app tests 264 green. PR #12.
- 2026-12-13 — **Generate all final frames + live status + timeouts.** New **Generate/Regenerate all final frames** action (`generateFinalFrames`, shares the draft batch via `_generateFrames(tier)`; confirm dialog with estimated credits). **Status**: per-scene clip run state (`clipRunsProvider`, queued/generating/ready/failed + Retry on the scene card, same banner as frames) and a batch progress banner (`batchRunProvider`: done/failed/total bar, summary + dismiss) for Draft all / Final all / Direct all. **Ratio rule**: `primaryRatio` — Shorts type or vertical-only deliverables ⇒ 9:16, else 16:9; used by frames, per-scene Direct and Direct all (`directAllRatios`). Per-scene **Direct** now renders that scene's clip (needs the final frame); the AI director action is **Refine**; clip buttons need the *final* frame. **Timeouts**: deployed `generate_scene` and `generate_frame` were at the 60 s Functions default (video generation exceeds it) → `generate_scene` 540 s, `generate_frame` 300 s; client `receiveTimeout` raised per call (9 / 5 min) via `ApiClient.postJson(receiveTimeout:)`. **Known gap (scoped, not built):** the client — not the server — writes the generated clip/frame URL onto the scene, so closing the app mid-generation leaves the file stored and credits billed but the scene unattached; fix = server-side persistence (see the PR). +3 Flutter tests, 269 green; pytest/ruff clean.
- 2026-12-13 — **Server-side save of generated media + resumable Direct all.** New domain port `ScenePersistencePort` (`domain/entities/scene_media.py` pure claim decision; `FirestoreScenePersistence` adapter w/ transactional claim; `InMemoryScenePersistence` fake). `generate_scene` now claims the scene (`status*: generating`), writes `clip{ratio}Url` / `videoInteractionId{ratio}` / `ready` onto the scene doc itself (survives the client closing), returns an already-`ready` clip for **0 credits without calling the model** unless `force` (explicit re-render), refuses a concurrent run with **409 `in_progress`** (stale after 10 min), and releases the claim on failure (`error`, or back to `ready` if a clip existed); owner-checked, missing scene doc degrades to the client write. `generate_frame` persists draft/final frames the same way (+ `finalFrameSize`, reprompt count). `jobs` docs record `sceneId`; stored file names include the scene id (orphans re-attachable). Client: picks up the server-written scene (`SceneRepository.getScene`) and only writes the URL itself if the server didn't; `Scene.updatedAt` + `isClipGenerating/isFrameGenerating`; **Direct all** generates only the remaining clips (skips existing + in-flight; button reads `Generate N remaining clip(s)` / `All clips generated`); per-scene **Re-render** confirms and sends `force`; scenes show a server-side `generating` note after reopening. Not covered (by choice): Direct all does **not** keep running with the app closed — the in-flight clip finishes and is saved, remaining scenes wait (no Cloud Tasks queue). Clips already lost before this change can't be re-attached (no scene id recorded) — regenerate once. No rules change (Admin SDK writes; `generating`/`error`/`errorMessage` already allowed). +14 pytest, +5 Flutter tests.
- 2026-12-13 — **Lost final frames: cause, restore, and guard rails.** A user's final frames vanished because **Rebuild from script** (`buildScenesFromScript`) overwrites the whole timeline (new scenes carry no frames/clips) with no confirmation. The four files were still in Storage; they were re-attached to scenes 1–4 in dev (`proj_cc0bb3e4fe`) after matching each image to its scene prompt. Fixes: (1) **confirmation with counts** before every timeline replace (Rebuild from script / Rebuild free timeline / Re-plan) — `confirmReplaceTimeline` + `generatedWorkIn` ("deletes N frame(s) and M clip(s)"), skipped when there's nothing to lose; confirmed rebuilds clear the scene media in Firestore (files in Storage are kept). (2) **Media-safe writes:** `SceneRepository.updateScene/replaceScenes(includeMedia)` — `SceneDto.toUpdateMap` no longer writes frames/clips/status unless a deliberate action asks (user delete, confirmed rebuild, generation fallback); **Refine prompts** (director) passes `includeMedia: false`, so a stale copy can never overwrite server-attached media. New rule recorded in CLAUDE.md: generated media is attached by the backend and deleted only by explicit user action. (3) **Video errors no longer swallowed:** `generate_scene` logs the provider exception and returns a short, key-redacted reason (`Video model did not return a scene clip (RuntimeError: …)`); every clip attempt so far on that project had failed in ~1 s with the opaque message. Deployed `generate_scene` to dev. +3 pytest-style checks (pytest 1, Flutter 6).
- 2026-12-13 — **Voice-over & music, slice 1 (backend): who says what.** New `generate_scene_voiceover` (contract entry added). A scene's voice-over is `Speaker: text` rows (`Speaker [style]: text`); every line must name its speaker — `Narrator` or a character in the scene — so a multi-voice scene is never ambiguous; each speaker gets a **distinct** voice (5 TTS voices ⇒ ≤5 speakers/scene), the creator's choice honoured; 1 speaker ⇒ single-voice (2 cr), 2+ ⇒ one multi-speaker call (4 cr). Pure domain `voiceover.py` (parse/resolve/assign) + `GenerateSceneVoiceoverUseCase` (composes the existing TTS use case) + server-side attach to the new **`projects/{p}/voiceovers/{sceneId}`** doc via `ScenePersistencePort.claim/save/fail_voiceover` (same claim semantics as clips: identical script ⇒ 0 credits, 409 while running, stale >10 min reclaimable, failure releases the claim). Rules: that doc lets the creator write **only `script`** (media fields are server-only, so audio can't be forged) — kept off the scene doc because the scene rule is already at the 1000-expression limit (a 5-field whitelist alone broke the budget test). +12 pytest voiceover tests (+8 speaker-model), +1 rules test (34/34). Also: raised `generate_scene`/`generate_frame` to 1 GiB (a clip run was OOM-killed at 256 MiB → HTTP 503), and the video adapter now uses `v1beta` (gemini-omni 404 otherwise). _Next slices:_ Flutter voice-over UI + voice cast, music prompt + generation, assembly mixing (VO + ducked music), render-service redeploy.
- 2026-12-13 — **Voice-over & music, slice 2 (Flutter UI).** Per-scene **Voice-over** box on every scene card of a Shorts-targeted project (`voiceoverEnabled`: 9:16 primary ratio): a `Speaker: text` editor with Narrator + the scene's cast as one-tap speaker chips, live validation (unknown speaker / line without a speaker / >5 voices / >2000 chars — mirrors the server, so nothing is spent on a bad script), "Draft from scene" (Narrator lines only; on-camera speech stays in the clip), a **voice picker per speaker** (remembered on `projects.voiceCast`, stable project-wide defaults so a character sounds the same in every scene), credit estimate (2 / 4), Generate / confirmed Re-render, status (generating / failed + reason + Retry / ready + Play + duration), a *script changed since voiced* notice and an *overruns the clip* warning. Header bar: **Draft N scripts** + **Generate N remaining voice-overs** (scene order, skips voiced/invalid/in-flight, stops on budget/auth/network/rate limit; confirm shows the credit estimate). The client writes **only the script** (`FirestoreVoiceoverRepository`, merge-set); the server attaches the audio, so a closed app loses nothing. A confirmed timeline rebuild and *Delete all generated content* now also clear voice-overs (scene ids are reused) and the rebuild warning counts them. Rules: `projects.voiceCast` (+ test, 35/35). Fixed along the way: the box read characters with `ref.read`, so the speaker chips never appeared if characters loaded after the first frame. Tests: domain +13, app +22 (controller 10, UI 12) → 304. _Next:_ music prompt + generation, assembly mixing (VO + ducked music), render-service redeploy.
- 2026-12-13 — **Voice-over & music, slice 3 (music + assembly mixing).** *Music:* new `generate_background_music` (contract 17c): the creator edits a short prompt (the app **drafts an engaging one** from the concept, scene titles, audience and style), the server appends fixed rules (instrumental, hook in the first 2 s, steady build, room for a narrator, loopable) and makes a Lyria 30 s clip (6 cr). Same safety net as clips/voice-overs: attached **server-side** to the new `projects/{p}/music/track` doc (`ScenePersistencePort.claim/save/fail_music`; creator writes only `prompt`, rules +1 test → 36/36), identical prompt ⇒ 0 credits, 409 while running, stale >10 min reclaimable, a failed regenerate keeps the old track. *Mixing:* `AssemblySpec` gains `voiceovers` + `music`; new pure `audio_mix.py` builds the ffmpeg graph — each voice-over **starts with its scene on the cut timeline** and is **fitted to the scene** (≤1.25× speed-up, else cut), the **clips' sound and the music duck under speech** (sidechain), music looped to length at −18 dB with fades, limiter on the sum; the mix is a second **stream-copy pass** so video isn't re-encoded. Wire format **v2 only when a mix is attached** (an older render service rejects it loudly rather than drop the voice-over). Flutter: **Background music** card above the scene list of a Shorts project (draft / edit / generate / confirmed re-make / play / delete, status + failure reason + retry, "prompt changed" notice) and an export note ("mixes in N voice-overs and the background music"); export forwards voice-overs + music url. *Verified against real ffmpeg 7.1* (4 tests, skipped when no binary): clip tone ducks −24 → −34 dB under the voice, voice only audible in its own scene, music loops past its 1 s source and fades, video length preserved. Tests: pytest +33 (mix 7, use-case 9, music 10, wire 3, ffmpeg 4), domain +5, app +13 → 317. **Deploy to dev:** `generate_background_music`, `assemble_video`, rules, and the `tonecraft-render` Cloud Run image (needed for the mix). Not yet exercised with a live Lyria/TTS call or a full export in the app.
- 2026-12-14 — **Fix: mixed export's audio stopped after the last voice-over.** Testing the mix against the deployed renderer showed the audio track was 3.2 s of a 4.0 s video: `sidechaincompress` ends when its key (the voice-over bus) ends, so everything after the last voice-over — clip sound, music, the fade-out — went silent. The earlier real-ffmpeg tests only compared the container (video) duration. Fix: pad the voice-over bus to the full video length (`apad=whole_dur`); tests now assert the **audio stream** spans the video and that clip sound + music are still audible after the last voice-over (both fail on the old graph). Also: granted the dev user `run.invoker` on `tonecraft-render` to smoke-test (token must be minted without `--audiences` for a user account).
- 2026-12-14 — **Voice-over / music / mixing: shipped and checked on dev.** #17 (voice-over UI + music + mixing) and #18 (audio-length fix) merged. Dev now runs: `generate_scene_voiceover`, `generate_background_music`, `assemble_video` (accepts `voiceovers`/`music`), the Firestore rules for the voice-over and music docs, and `tonecraft-render` revision 00003 (with the fix). A synthetic mixed export (tones, not real speech) was run against the deployed renderer: 200 OK, H.264/AAC, audio 4.00 s of a 4.00 s video, voice only in its own scene, clip sound ducks 10 dB under it and returns afterwards, music loops past its source and stays audible after the last voice-over. The temporary `run.invoker` grant used for that test was **removed** (only the functions' service account can call the renderer). _Not yet done:_ a real Shorts export in the app with generated TTS + Lyria audio; prod deploy (only dev has these). Known limits: music is one 30 s clip looped (no full track for Shorts); voice-over/music are Shorts-only (`voiceoverEnabled`); the mix applies to every export of such a project.
- 2026-12-14 — **AI-written music prompt.** The rule-based draft only used the concept, the first four scene titles, audience and style — not the voice-overs, the moods or the length. New `draft_music_prompt` (contract 17d): a text model reads **every scene in time order** (mood, what happens, length) and **each scene's voice-over**, and writes the music brief (emotional arc over time, engaging hook/build/finish, tempo + instruments, steady where the narration is dense / melodic where sparse, instrumental). Text only (nothing generated or saved), 1 credit **billed only on success**, budget + rate-limit guarded, scene text delimited as data against prompt injection, reply cleaned + capped to 1000 chars. Flutter: the **Background music** card now **writes its own prompt on first open** (scenes present, voice-overs loaded, nothing stored or typed), **saves it** so a reopen doesn't draft/bill again, shows progress while it writes (field locked), never overwrites stored or typed text, and **falls back to the free rule-based draft** (with the reason shown) if the AI is unavailable. "Write with AI · ≈1 credit" / "Rewrite with AI" (asks before replacing) re-runs it after the scenes or voice-overs change. The rule-based draft also now reads every scene mood, the length and the voice-over pacing (used as the fallback). Fixed along the way: the card re-read the stale stream value right after saving and blanked the field (it now follows the stream only when the stored value changes). Tests: pytest +12, domain +3, app +8 → 327. Merged as #20; `draft_music_prompt` is **deployed to dev** (revision 00001; unauthenticated and bad-token calls return 401, `GEMINI_API_KEY` access granted). _Not yet exercised against a live model_ — it needs a signed-in call from the app; until verified, a failure shows the free fallback draft with the reason. Not on prod.
- 2026-12-14 — **Music moved to step 4 (Download & export); voice-overs and music are downloadable.** The Background music card moved from the Scenes step to the Download & export step (step 4 of the Shorts/story flow: Characters → Script → Scenes → Download & export), above the downloads, because the AI prompt is drafted from the scenes and voice-overs that exist by then; the per-scene voice-over controls and the batch bar stay on Scenes. New **Download audio** section on the export step (Shorts only): each scene's voice-over and the music track, "Download all audio (N)" or one at a time, named `<project>_sceneNN_voiceover.<ext>` / `<project>_music.<ext>` so they sort next to the clips; a download button also sits next to Play on every voice-over and on the music card. Same downloader as the clips (share sheet on mobile/desktop, browser download on web), now with a per-file MIME type (audio/mpeg, wav, ogg… instead of always video/mp4); extension taken from the stored URL, mp3 by default. Regular (non-Shorts) projects are unchanged. Client-only: nothing to deploy. Tests: app +11 → 338. Not yet checked in the running app.
- 2026-12-14 — New flow slice 2 (beat script, `feat/voiceover-first-flow`): TCS v1 gains optional `Enter`/`Exit`/`Transition` per scene and a leading `(emotion, pace)` delivery cue on Dialogue lines; `generate_script` prompts for them (timed beats that tile the whole scene, one move per beat, one camera move per scene, scene N's Enter continues N-1's Exit) and takes optional `targetDurationSec` to set the scene count; `validate_format` returns the new fields plus non-fatal `warnings` (dialogue longer than its scene at ~2.2 words/s; gaps over 1.5 s in timed actions) via new pure `domain/beats.py`. Shorts window widened 20–60 → 20–120 s (server `shorts.py`, client `ProjectType`). Not yet consumed downstream: the director, clip prompts and voice-over still ignore Enter/Exit/Transition/delivery until slices 3–4; the client does not send `targetDurationSec` yet. Not deployed.
- 2026-12-14 — New flow slice 3 (voice-over first, `feat/voiceover-first-flow`): a script's dialogue delivery cue now travels `validate_format → scenesFromScript → scene.lyrics` as `Narrator [warm, slow]: text`, so the drafted voice-over script carries it as the TTS `[style]` (new shared `parseLyricsRow`/`formatLyricsRow`; `draftVoiceoverScript`, the animation prompt and server `generate_scene` all read cued rows). New pure `planSceneFits`/`applySceneFits` (`voiceover_fit.dart`): once voice-overs exist, the Artifacts step offers "Fit N scene(s) to narration" — lengthens scenes whose measured narration + 0.6 s tail overruns (≤15 s), shifts later scenes, never shortens, never touches a scene that already has a clip (flags those, and >15 s narration, instead). `audio_mix` `MAX_SPEEDUP` 1.25→1.1 so voices are not audibly squeezed. Pytest + 74 domain + 363 app tests green. Gaps: the order voice-over → fit → clips is offered, not enforced; no widget test for the new button; clips for a music-only story still take the script's durations; no real voice-over measured against the new cues yet. Not deployed.
- 2026-12-14 — New flow slice 4 (cinematographer step, `feat/voiceover-first-flow`): `generate_scene`'s clip prompt is now a structured shot brief (shot + style → references → `MAIN CHARACTER` highlighted → animation beats → performance → one camera move → Audio line, effects only/no music unless singing → Avoid list), with the hold-the-last-pose rule in `ANIMATION_RULES`. A script scene's `Enter`/`Exit` become `Opening frame:`/`Closing frame:` in `animationPrompt`; a predecessor's `Transition: continuous` sets `extendPreviousScene` (scene ≤ 10 s), and the voice-over fit caps such scenes at 10 s. Decision: the three new scene fields (openingState/closingState/transition) were built and then dropped — the scene rule is already at Firestore's 1000-expression limit (the rules budget test caught it), so the states ride in `animationPrompt` instead. Gaps: the `Transition` value is not stored, so `crossfade`/`match-cut` are not rendered at assembly (slice 5 needs a home for it, e.g. a separate subcollection or a cheaper rule); no QC pass or start/end-frame conditioning yet; the director (`recommend`/`direct`) does not yet write opening/closing frames for AI-planned scenes; no real clip generated with the new prompt. Pytest + 78 domain + app tests green. Not deployed.
- 2026-12-14 — New flow slice 5 (final video, `feat/voiceover-first-flow`): (1) **Captions never burned in** — the stored `deliverables.burnSubtitles` defaulted to `true` and was forwarded on every export (that is what made captions fill the screen); the client now always sends `false` (default also `false`), the `.srt` is the caption deliverable. (2) **Dissolves that keep the timeline exact** — new `video_join.py`: each shot change gets a 0.4 s `xfade` where the outgoing clip holds its last frame, so scene starts/voice-over placement/the `.srt` do not move; a scene that continues the previous clip (`extendPreviousScene`) is a hard join. (3) **Mastering** — the audio is always rebuilt in a final pass and normalised to −14 LUFS (two-pass loudnorm, TP −1.5; silence skipped). (4) **`-shortest` removed** from the master-audio flow (it cut the video when the audio ran short): audio is padded/cut to the video. (5) `_run` now raises with ffmpeg's stderr tail and logs it. **Export-failure diagnosis:** read the dev project's Cloud Run logs (14 days): no `assemble-video` or `tonecraft-render` ffmpeg errors exist — the only errors were `generate-scene` running out of 256 MiB on 2026-12-13 (since raised to 1 GiB), and my own smoke-test auth warnings; the original failure cannot be reproduced from logs. 12 new real-ffmpeg tests (dissolve blends at the seam while length stays 4.0 s; −14 LUFS ±1; silent clips; short audio no longer trims video) + 14 pure tests; the old mix test's absolute dB thresholds became relative. Gaps: `Transition` types are not stored, so `cut`/`match-cut` dissolve too (only `continuous` is exempt); loudness is not measured on a real TTS+music export; no upload/queue work yet (slice 6); not deployed — the render image (`tonecraft-render`) must be redeployed for any of this to take effect.

