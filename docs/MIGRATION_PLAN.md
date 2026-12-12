# ToneCraft — Migration Plan (TypeScript → Flutter + Firebase Functions)

> Strategy: **strangler‑fig, contract‑first, vertical slices.** Keep the legacy TS app as the behavioral
> reference (`legacy/web-ts/`) and port capability‑by‑capability until parity, then delete it.
> Executed by the agentic workflow in [AGENTIC_WORKFLOW.md](./AGENTIC_WORKFLOW.md).

---

## Guiding Principles
1. **Contract first.** Freeze each endpoint's request/response in `API_CONTRACT.md` before porting it.
2. **Vertical slices.** Port one capability through *all* layers (Function → domain → Flutter UI) and test it,
   rather than building whole layers horizontally.
3. **Parity before deletion.** A legacy endpoint is deleted only when its replacement passes tests.
4. **Adapter isolation.** Every AI/infra touch goes through a port from day one — no Gemini calls in use cases.
5. **Secrets never on device.** Enforced structurally (client has no keys to leak).

---

## Phase 0 — Foundation ✅ (this branch)
- [x] Repo reorganized: legacy TS → `legacy/web-ts/`, Firebase config → `infra/firebase/`.
- [x] Migration branch `feat/flutter-clean-architecture-migration`.
- [x] Planning docs: requirements, architecture, ADRs, AI adapter design.
- [x] Agentic setup: `CLAUDE.md`, `.claude/agents`, `.claude/skills`.
- [x] Monorepo scaffold: Flutter app + shared packages + Python Functions skeleton + emulator config.
- [x] AI adapter **ports** defined; Gemini adapter stubs; DI container.
- [x] `.env.example` superset; `.gitignore` updated.
- [x] Reference vertical slice (status/health + characters read) to prove the architecture + tests.

## Phase 1 — Auth, Access & Characters
- Google Sign‑In + allowlist gate (client + server token verification).
- Admin access management (invite/pause/revoke).
- Character Vault: CRUD, image upload → Storage, AI character generation (`ImageGenerationPort`).
- Firestore rules ported + **Dirty‑Dozen** rules tests green on emulator.

## Phase 2 — Projects, Audio & Scripts
- Project CRUD, credit budget, Project Memory File.
- Audio upload + ffprobe metadata (Cloud Run) + sample audio.
- Script generation, song generation (Lyria), voiceover (TTS), transcription — each behind its port.

## Phase 3 — AI Director & Frames
- `analyze`, `recommend-scenes`, `agent-direct` via `LlmDirectorPort` with Project Memory.
- Draft/final starting‑frame generation via `ImageGenerationPort`; reprompt history.
- Timeline review gate + waveform UI; per‑scene approval.

## Phase 4 — Video, Assembly & Exports
- Per‑scene video via `VideoGenerationPort` (extend, lip‑sync, chorus reuse).
- Shorts modes; FFmpeg assembly on Cloud Run via `MediaAssemblyPort`; subtitles; upscale.
- Credit ledger + cost estimation fully wired; budget enforcement.

## Phase 5 — Web, Hardening & Legacy Removal
- Enable Flutter **web** target; responsive audit across phone/tablet/web.
- Load/cost tests, observability, error budgets.
- **Delete `legacy/web-ts/`** once every capability is at parity and tested.

---

## Risk Register
| Risk | Mitigation |
|---|---|
| Firebase Functions Python cold starts on heavy AI calls | gen2 + min instances for hot paths; async job pattern. |
| FFmpeg not available in Functions runtime | Dedicated **Cloud Run** image with ffmpeg; Functions enqueue/invoke it. |
| Gemini model names in legacy are fictional/aliased | Treat as config; map to real model IDs in adapter config, not code. |
| Shared contract drift (Dart ↔ Python) | Single `API_CONTRACT.md` now; JSON‑Schema/OpenAPI codegen in Phase 2. |
| Local emulator needs Java/login | Attempt; if blocked, document and defer (per user) — not a blocker for scaffolding. |
| On‑device video rendering expectation | Explicitly server‑side; client only orchestrates + previews. |

---

## Definition of Done (per capability)
1. Contract entry in `API_CONTRACT.md`.
2. Domain entities + use case (server) with unit tests.
3. Port + adapter (Gemini/Firestore/FFmpeg) with contract tests.
4. Function handler wired in the container; emulator integration test (or documented skip).
5. Flutter feature slice (data/domain/presentation) with widget + unit tests.
6. Legacy endpoint marked superseded; removed in Phase 5.
