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

## Phase C — Live-key wiring + emulator integration test  ⬜
**Pre-req:** Phase A (emulator) + Phase B (correct APIs) + user's `.env` ready (see ENV_SETUP.md).
**Goal:** run each AI capability once, for real, against the emulator + real Gemini key.
- [ ] Load `.env`; smoke-test one cheap call (transcription or director) end-to-end through the emulator.
- [ ] Then exercise: generate-song, voiceover, recommend-scenes, generate-frame, generate-scene — one
      cheap run each, confirm the response decodes into the domain types.
- [ ] Record real credit costs vs. the `models.py` estimates; fix mismatches.
**Done when:** each capability returns a correctly-decoded domain result from a live call. Keep runs
minimal — one per capability — to protect the user's token/credit spend.

## Phase D — Infra: model catalog + async job pattern  ⬜
- [ ] Port `legacy/web-ts/src/lib/models.ts` → `functions/.../infrastructure/ai/models.py` (ids, tiers,
      credits, capabilities) — recover models.ts from git history (legacy was deleted).
- [ ] Implement the **async job pattern** (ARCHITECTURE §6): `jobs` collection + status watchers for
      long jobs (frames/scenes/assembly) instead of blocking calls. Client watches job docs.
- [ ] Tests for both. Update matrix rows.

## Phase E — Infra: Cloud Run ffmpeg image + CI  ⬜
- [ ] Build the **Cloud Run ffmpeg** image (Dockerfile) implementing `MediaAssemblyPort`; wire
      `ASSEMBLY_SERVICE_URL`. Functions enqueue/invoke it.
- [ ] **CI pipeline**: Dart (`melos analyze/test`) + Python (`ruff/mypy/pytest`) + emulator rules tests,
      on push/PR. (GitHub Actions.)
**Done when:** ffmpeg assembles a sample export; CI is green on a push.

## Phase F — Phase 5 hardening  ⬜
- [ ] **Admin allowlist UI** (backend done; cap #7 `ui` still 🟡) — invite/pause/revoke screen.
- [ ] Load/cost tests, observability (structured logs/metrics), error budgets.
- [ ] `flutterfire configure` — **only after** the user provides a real project (deferred until then).
**Done when:** admin UI shipped + tested; basic observability in place.

## Phase G — Deferred niceties (use good Flutter packages)  ⬜
- [ ] In-app **video player**: `video_player` + `chewie` for clip/export preview.
- [ ] Files-API / ffmpeg video-extension fallbacks; any waveform/polish packages.
- [ ] Keep everything web-safe (no `dart:io` in `lib/`).

---

## Status
| Phase | Scope | Status |
|---|---|---|
| A | Java 21 + emulators + Functions discovery | ✅ |
| B | API/interface verification (no keys) | ✅ |
| C | Live-key wiring + emulator integration | ⬜ |
| D | models.py + async job pattern | ⬜ |
| E | Cloud Run ffmpeg + CI | ⬜ |
| F | Phase 5 hardening (admin UI, observability) | ⬜ |
| G | Deferred niceties (Flutter packages) | ⬜ |
