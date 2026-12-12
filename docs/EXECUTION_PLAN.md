# ToneCraft — Finishing Plan (one session per phase)

> **Why this file exists:** the migration code is ~93% ported. What remains is environment unblock,
> live verification, infra, hardening, and niceties. To stay token-efficient, **each phase below runs in
> its own fresh session**, does only that phase, updates [PROGRESS.md](./PROGRESS.md) + this file, then
> the session is cleared/compacted before the next phase. **Do not do more than one phase per session.**

## How each session runs (the loop)
1. **Read first (cold start):** this file (your phase only), [PROGRESS.md](./PROGRESS.md) header +
   capability matrix, [CLAUDE.md](../CLAUDE.md) golden rules.
2. **Do only your phase's scope.** Honor Clean Architecture / ports / no-secrets rules. Small vertical
   slices + tests.
3. **Before ending:** run `melos run analyze` + `melos run test` (Dart) and `ruff + mypy + pytest`
   (Functions) for anything you touched. Commit each coherent slice.
4. **Update truth:** flip the matrix/checklist in PROGRESS.md, append a changelog line, bump "Last
   updated" + "Current focus"; tick this file's phase box; update any skill docs under `.claude/` the
   phase changed.
5. **Hand off:** end with a one-line status naming the next phase. The user clears/compacts; the next
   session starts cold from step 1.

## Dependency order
`A → B → C` are a chain (environment → API correctness → live run). `D, E, F, G` can follow in any order
after A, but keep them one-at-a-time to bound tokens. Suggested order: **A, B, C, D, E, F, G**.

---

## Phase A — Environment unblock (Java 21 + emulators)  ✅
**Goal:** make the Firebase emulators actually run so rules/integration tests can execute.
- [x] JDK 21+ — **Oracle JDK 21.0.2 already installed**; no install needed. Default `java` is Homebrew 17,
      so emulators select 21 per-run via `JAVA_HOME=$(/usr/libexec/java_home -v 21)` (system default unchanged).
- [x] **Functions emulator discovery** — works under firebase-tools 15.39.0 + `functions/venv`
      (firebase-functions 0.7.0, functions-framework 3.10.3): `emulators:start` lists all 13 functions incl.
      `status` (`/__/functions.yaml` → 200; `status` returns valid JSON). Old `Timeout after 10000` did not
      reproduce; the manifest also generates standalone in ~0.45s — 0.7.0 stays as pinned.
- [x] Ran the emulator rules suites via `emulators:exec` — **Dirty-Dozen 12/12** + **storage rules 10/10**
      green (`infra/firebase/test`; firestore-emulator v1.22.0, storage-rules-runtime v1.1.3).
- [x] Recorded the exact working versions in CLAUDE.md "Commands".
**Done when:** emulators boot, rules test suites pass, Functions discovery succeeds. — **MET (2026-12-11).**
**Token note:** shell/debug heavy; no web research. Keep it to the toolchain only.

## Phase B — API & interface verification (NO live keys yet)  ✅
**Goal:** guarantee we're not on deprecated APIs or wrong request/response decoding *before* spending keys.
- [x] Verified current **`google-genai`** SDK — real current version is **3.9.0** (not "1.x"); pinned
      `>=3.9.0,<4`. Call shapes for `generate_content`, `generate_content_stream`, image, TTS,
      transcription, and the Omni **video (`interactions`)** path all validate against the SDK's pydantic
      models (camelCase config works via `populate_by_name` + `to_camel` aliases).
- [x] Checked every `infrastructure/ai/gemini/*_adapter.py`: **every model id is real** (present in the
      SDK's `Interaction.model` enum). Fixed one decoding/path bug — `video_adapter` used
      `sdk.beta.interactions` (no `client.beta`) → `sdk.interactions`; payload + `output_video` decode
      were otherwise correct. Lyria music surface flagged for live confirmation in Phase C.
- [x] Confirmed `firebase-functions` handler API matches the pinned runtime **0.7.0**
      (`https_fn.on_request`/`Request`/`Response`, `options.set_global_options`/`MemoryOption`). Pinned
      `firebase-functions>=0.7.0,<1`, `firebase-admin>=7.8.0,<8`.
- [x] Wrote findings to [`docs/reference/api-verification.md`](./reference/api-verification.md).
**Done when:** every adapter maps to a current, non-deprecated API with correct decode, unit tests green.
— **MET (2026-12-11):** ruff + mypy clean, 140 pytest green.
**Token note:** did NOT need live web research — the installed SDK's own pydantic models + model enum were
authoritative; findings cached in the doc so Phase C doesn't re-research.

## Phase C — Live-key wiring + emulator integration test  ✅ (7/7 live)
**Pre-req:** Phase A (emulator) + Phase B (correct APIs) + user's `.env` ready (see ENV_SETUP.md).
**Goal:** run each AI capability once, for real, against the real Gemini key.
- [x] Loaded `.env`; smoke-tested director/text + recommend-scenes end-to-end (key auth works; live endpoint
      is real + forward-dated — pulled the authoritative catalog via `models.list()`).
- [x] Exercised the capabilities through their real adapters, cheapest params:
      - **PASS (decode into domain types):** director/text, recommend-scenes (RawSceneRecommendation),
        transcribe-song (RawTranscription), generate-frame (GeneratedImage, 924 KB JPEG), generate-scene
        video (GeneratedVideo, 1.4 MB mp4).
      - **Fixes shipped (live-grounded):** video id `gemini-omni-1.2-flash` → `gemini-omni-flash-preview`;
        transcribe id `gemini-3.5-transcribe` (404) → `gemini-3.8-flash`. Updated the 2 tests pinning the
        old video id. ruff + mypy clean, 140 pytest pass.
      - **gaps closed (2026-12-12), after studying the SDK endpoints:** generate-song (Lyria) → `lyria-3.5`
        via the **Interactions API / v1beta** (`interactions.create` → `output_audio`, 2.97 MB mp3);
        generate-voiceover (TTS) → Interactions API / v1beta (`gemini-3.8-flash{,-lite}-tts`) with
        fine-grained controls — single-voice `speech_config=[{voice}]` (106 KB mp3), multi-speaker 2–10
        voices via `{speakers:[…]}` + per-turn speaker annotations (60 KB mp3), per-span mood/expression via
        `speech_metadata.style`, configurable mime/language. Root cause of the earlier block: both surfaces
        are **v1beta-only** and live on the **Interactions API**, not `generate_content`.
- [x] Credit costs: the live API bills via token usage metadata, not the app's internal credit units; the
      `models.py` estimates compute correctly and showed no estimate/decoding mismatch. A live USD
      reconciliation needs the provider price sheet (deferred).
**Done when:** each capability returns a correctly-decoded domain result from a live call. **7/7 MET
(2026-12-12).** Tracked in PROGRESS changelog (34)+(33) + `docs/reference/api-verification.md`.

## Phase D — Infra: model catalog + async job pattern  🟡 (server done; emulator rules-run blocked by JDK)
- [x] Port `legacy/web-ts/src/lib/models.ts` → `functions/.../infrastructure/ai/models.py` (ids, tiers,
      credits, capabilities) — recovered models.ts from git history (`git show f4323ee^:…`). Added the
      descriptive catalog (`AgentModelOption`/`ImageModelOption`/`VideoModelProfile` + `AGENT_MODELS`/
      `IMAGE_MODELS`/`VIDEO_MODEL_PROFILES` + accessors/validators). Credit fields are DERIVED from the
      existing tested credit dicts (single source; a test asserts equality). Ids reconciled to the live
      Phase-C ids (video → `gemini-omni-flash-preview`, not legacy `gemini-omni-1.2-flash`).
- [x] Implement the **async job pattern** (ARCHITECTURE §6): `Job` entity + `JobStatus`/`JobType`,
      `JobStorePort` + `FirestoreJobStore` (writes `jobs/{jobId}`) + `InMemoryJobStore`; a pure
      `JobCoordinator` that writes a `generating` doc → runs the use case → flips to `ready`/`error`;
      wired into the frames / scenes (video) / assembly handlers (response now carries `jobId` + the
      result). `firestore.rules`: `jobs/{jobId}` owner-readable, **server-only writes**.
      _Follow-ups (not blocking):_ the Flutter job-doc **watcher** UI, and flipping the Functions to
      true fire-and-return (Cloud Run always-on CPU / Firestore-trigger worker — couples to Phase E).
- [x] Tests: `test_model_catalog.py` (9) + `test_job_coordinator.py` (4); +2 jobs rules cases (13–14).
      ruff + mypy clean, **155 pytest** pass.
- [x] ✅ Rules suite emulator run: **green on JDK 25** (2026-12-12) — installed Homebrew `openjdk@25`
      (25.0.5.1) + repointed `JAVA_HOME`; `emulators:exec` now runs **firestore 14/14 + storage 10/10**
      (the 2 new `jobs` cases included). firebase-tools 15.39.0's JDK < 25 refusal is cleared.

## Phase E — Infra: Cloud Run ffmpeg image + CI  ✅ (2026-12-12)
- [x] Built the **Cloud Run ffmpeg** image (`infra/cloudrun/`: Dockerfile + Flask `server.py`) running the
      existing `FfmpegMediaAssembler` behind `POST /assemble`; added `RemoteMediaAssembler` (implements
      `MediaAssemblyPort`) + `RemoteMediaProbe` + a shared `assembly_wire.py`, selected in `container.py` on
      **`ASSEMBLY_SERVICE_URL`**. Assembly still runs through the Phase-D `JobCoordinator`. Built locally and
      rendered a sample export — 1280×720 h264+aac MP4, ffprobe-verified (commands in `infra/cloudrun/README.md`).
- [x] **CI pipeline** (`.github/workflows/ci.yml`, push/PR): Dart (`melos analyze/test`) + Python
      (`ruff/mypy/pytest`, clean venv) + emulator rules tests (firestore 14 + storage 10 on **Temurin JDK 25**).
      GitHub Actions. ffmpeg excluded (FakeMediaAssembler covers assembly).
- Prereqs fixed for a genuinely-green CI: retyped `bearer_token` to a `HeaderLookup` protocol (py.typed
  werkzeug broke mypy on a fresh venv); migrated the Dart workspace from legacy `melos.yaml` to a Dart pub
  workspace (melos 8 / Dart 3.12).
**Done when:** ffmpeg assembles a sample export; CI is green on a push.
**Not done here (needs GCP creds):** deploy the image to Cloud Run + set `ASSEMBLY_SERVICE_URL`; wire the
OIDC `token_provider`; flip the long jobs to true fire-and-return.

## Phase F — Phase 5 hardening  ✅ (2026-12-12; flutterfire deferred)
- [x] **Admin allowlist UI** (backend done; cap #7 `ui` 🟡 → ✅) — invite/pause/resume/change-role/revoke
      screen. `features/admin`: `AdminAllowlistPage` at `/admin` (admin-gated route + admin-only app-bar entry
      via `isAdmin`) → `AdminAllowlistController` → `AdminAllowlistRepository` → `ApiAdminAllowlistRepository`
      calling the admin-gated `admin_allowlist` Function (GET/POST/DELETE). Realigned the unused domain
      `AllowedUser`/port stubs to the real backend contract `{email, role, active, note}`; added
      `ApiClient.deleteJson`. 9 app tests; melos analyze clean, 105 app tests green.
- [x] Load/cost tests, observability (structured logs/metrics), error budgets. `infrastructure/observability`
      emits one structured JSON request record (severity/function/status/latencyMs/outcome + credits/model/job);
      main.py routed through one timed `_run`/`_finish` path. SLOs + error-budget policy + log-based-metric
      filters in `docs/reference/observability.md`. `test_generation_costs.py` (cost model) +
      `test_generation_load.py` (sustained-load budget enforcement). ruff + mypy clean, 190 pytest.
- [ ] `flutterfire configure` — **deferred/blocked:** needs a real Firebase project the user hasn't provided.
**Done when:** admin UI shipped + tested; basic observability in place. — **MET (2026-12-12).**

## Phase G — Deferred niceties (use good Flutter packages)  ✅ (2026-12-12)
- [x] In-app **video player**: added `video_player` + `chewie` (both web-safe; `video_player_web`
      resolved). `InlineVideoPlayer` (`lib/design_system/video/`) is a lazy, tap-to-play poster →
      player — it builds the heavy controllers only on tap, so a detail page with many clips stays
      cheap. Wired into the per-scene clip preview (`_ClipPreview`, poster = approved keyframe) and the
      final-export output card (`_OutputCard`). Pure `isPlayableVideoUrl` guard + a poster-state widget
      test (3 app tests).
- [x] **ffmpeg video-extension fallback**: when a scene extends the previous one but no native
      `previous_interaction_id` is available, the use case extracts the previous clip's final frame
      (`VideoFrameExtractorPort` → ffmpeg on the Cloud Run render image, `POST /extract-last-frame`) and
      seeds a fresh image-conditioned shot from it, instead of refusing. Native chaining stays preferred;
      with neither source the legacy guard still fires. The legacy **Files-API** upload path is
      **superseded** by this ffmpeg route (ADR-0002: ffmpeg already runs on Cloud Run) — not a separate
      implementation. +12 pytest (use-case fallback + wire/remote adapter).
- [x] Keep everything web-safe (no `dart:io` in `lib/`) — verified; `flutter build web --release` compiles.
- _Deferred (no concrete package named by the plan):_ an audio **waveform** scrubber. It needs another
      native-leaning package and adds little over the existing player; left out to keep Phase G bounded
      and the gate reliable. Revisit if a product need surfaces.

---

## Status
| Phase | Scope | Status |
|---|---|---|
| A | Java 21 + emulators + Functions discovery | ✅ |
| B | API/interface verification (no keys) | ✅ |
| C | Live-key wiring + emulator integration | ✅ (7/7 live) |
| D | models.py + async job pattern | ✅ |
| E | Cloud Run ffmpeg + CI | ✅ |
| F | Phase 5 hardening (admin UI, observability) | ✅ (flutterfire deferred) |
| G | Deferred niceties (Flutter packages) | ✅ |
