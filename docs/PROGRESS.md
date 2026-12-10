# ToneCraft — Project Progress Memory

> **Single source of truth for migration state.** The `orchestrator` agent reads this first every run to
> know what is done, how far along we are, what is pending, and what is next. **Every agent updates this
> file when it completes work** (check items, update the capability matrix, append to the changelog, bump
> "Last updated" + "Current focus"). Keep it accurate over pretty.

- **Last updated:** 2026-12-11
- **Branch:** `feat/flutter-clean-architecture-migration`
- **Current phase:** Phase 0 — Foundation
- **Overall completion:** ~26% (Phase 0 done; Phase 1 client done — auth gate + Character Vault; Phase 1 backend in progress)
- **Current focus:** Phase 1 — client auth + vault committed (15 Flutter tests green). Next: backend authorize gate, `characters_generate` function + Gemini image adapter, admin use cases, Dirty-Dozen rules tests.
- **Next up:** Finish Phase 1 backend, then Phase 2 (projects, audio, scripts).
- **Blockers (local testing, deferred per owner):**
  1. **Firestore/Auth/Storage emulators need Java 21+** — system has Java 17. Install JDK 21+/25 to run them.
  2. **Functions emulator discovery times out** (`Cannot determine backend specification. Timeout after 10000`)
     — likely a firebase-tools ↔ firebase-functions 0.7.0 version mismatch. `main.py` imports fine under the
     venv and exposes `status`; unit tests (pytest) pass. Revisit when planning local testing.
  - A Firebase CLI token was shared in chat and deliberately NOT used/stored; it should be revoked.

## Status legend
`✅ done` · `🟡 in progress` · `⬜ pending` · `⛔ blocked` · `➖ n/a`

---

## Phase status
| Phase | Scope | Status |
|---|---|---|
| 0 | Foundation: docs, agentic setup, monorepo + skeletons, reference slice | ✅ done |
| 1 | Auth, allowlist/admin, Character Vault, rules + Dirty‑Dozen tests | 🟡 in progress (client done) |
| 2 | Projects, audio, scripts, song/voiceover, transcription | ⬜ pending |
| 3 | AI Director (analyze/recommend/direct), starting frames, timeline review | ⬜ pending |
| 4 | Video generation, Shorts, FFmpeg assembly/exports, ledger + estimates | ⬜ pending |
| 5 | Web target, hardening, **delete legacy/web-ts** at parity | ⬜ pending |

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
- [~] Emulator run — blocked by Java/version issues above (deferred per owner); code validated via unit tests

---

## Capability matrix (porting tracker)
Legacy endpoint → new state. `svc` = backend, `ui` = Flutter feature, `tests` = unit/contract/integration.

| # | Capability | Phase | Contract | svc | ui | tests | Status |
|---|---|---|---|---|---|---|---|
| 1 | status/health | 0 | ✅ | ✅ | ✅ | ✅ | ✅ |
| 2 | characters:list | 1 | ✅ | ➖ | ✅ | ✅ | ✅ | _(Firestore-direct + rules)_ |
| 3 | characters:create | 1 | ✅ | ➖ | ✅ | ✅ | ✅ | _(Firestore-direct + rules)_ |
| 4 | characters:update | 1 | ✅ | ➖ | ✅ | ⬜ | 🟡 | _(repo done; edit UI next)_ |
| 5 | characters:delete | 1 | ✅ | ➖ | ✅ | ✅ | ✅ |
| 6 | characters:generate (AI) | 1 | 🟡 | ⬜ | ✅ | ⬜ | 🟡 | _(client calls fn; fn + adapter next)_ |
| 7 | audio:upload (+ffprobe) | 2 | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 8 | audio:sample | 2 | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 9 | projects:list | 2 | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 10 | projects:create | 2 | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 11 | projects:update | 2 | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 12 | projects:delete | 2 | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 13 | projects:local-media | 2 | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 14 | project:analyze | 3 | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 15 | project:generate-script | 2 | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 16 | project:generate-song (Lyria) | 2 | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 17 | project:generate-voiceover (TTS) | 2 | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 18 | project:transcribe-song | 2 | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 19 | project:recommend-scenes | 3 | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 20 | project:agent-direct | 3 | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 21 | project:generate-frame | 3 | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 22 | project:generate-scene (video) | 4 | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 23 | project:assemble (ffmpeg) | 4 | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 24 | ledger | 4 | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |

Cross‑cutting:
| Item | Status |
|---|---|
| Google Sign‑In (client) | ✅ (firebase_auth + google_sign_in; needs flutterfire config for live run) |
| Allowlist gate (client self-check) | ✅ (FirestoreAllowlistRepository + router guard) |
| ID‑token verification + allowlist (server) | 🟡 next (authorize gate for Functions) |
| Admin access management | 🟡 next (backend use cases) |
| firestore.rules ported + Dirty‑Dozen tests | ⬜ (rules file present from legacy) |
| Cloud Run ffmpeg image | ⬜ |
| Async job pattern (jobs collection + watchers) | ⬜ |
| Model catalog `models.py` (from models.ts) | ⬜ |
| CI (Dart + Python + emulator) | ⬜ |

---

## Changelog (newest first)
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

## How the orchestrator uses this file
1. Read **Current phase / focus / next up / blockers** + the capability matrix.
2. Pick the next `⬜`/`🟡` capability from the current phase in `MIGRATION_PLAN.md` order.
3. Delegate per `AGENTIC_WORKFLOW.md` (porter → backend/adapter → flutter → guardian/auditor).
4. On completion, update the matrix cells, check the phase checklist, append a changelog line, and bump the
   header fields. Never let this file drift from reality.
