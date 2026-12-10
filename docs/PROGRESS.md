# ToneCraft — Project Progress Memory

> **Single source of truth for migration state.** The `orchestrator` agent reads this first every run to
> know what is done, how far along we are, what is pending, and what is next. **Every agent updates this
> file when it completes work** (check items, update the capability matrix, append to the changelog, bump
> "Last updated" + "Current focus"). Keep it accurate over pretty.

- **Last updated:** 2026-12-11
- **Branch:** `feat/flutter-clean-architecture-migration`
- **Current phase:** Phase 0 — Foundation
- **Overall completion:** ~18% (Phase 0 foundation complete; reference slice green; no studio capabilities at parity yet)
- **Current focus:** Phase 0 complete and committed. Ready to start Phase 1.
- **Next up:** Phase 1 — Google Sign-In + allowlist gate (client + server token verification), then Character Vault.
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
| 1 | Auth, allowlist/admin, Character Vault, rules + Dirty‑Dozen tests | ⬜ pending |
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
| 2 | characters:list | 1 | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 3 | characters:create (+upload) | 1 | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 4 | characters:update | 1 | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 5 | characters:delete | 1 | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
| 6 | characters:generate (AI) | 1 | ⬜ | ⬜ | ⬜ | ⬜ | ⬜ |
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
| Google Sign‑In (client) | ⬜ |
| ID‑token verification + allowlist (server) | ⬜ |
| Admin access management | ⬜ |
| firestore.rules ported + Dirty‑Dozen tests | ⬜ (rules file present from legacy) |
| Cloud Run ffmpeg image | ⬜ |
| Async job pattern (jobs collection + watchers) | ⬜ |
| Model catalog `models.py` (from models.ts) | ⬜ |
| CI (Dart + Python + emulator) | ⬜ |

---

## Changelog (newest first)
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
