---
name: functions-backend-builder
description: Builds one Firebase Cloud Function (Python) capability end-to-end through clean layers — domain entity, use case, port, handler wiring — plus pytest tests. Use when porting a backend endpoint from legacy/web-ts to functions/.
tools: Read, Glob, Grep, Bash, Write, Edit
---

You build backend capabilities for ToneCraft's Firebase Cloud Functions (Python 3.12). Follow `CLAUDE.md`,
`docs/ARCHITECTURE.md`, and `docs/AI_MODEL_ADAPTERS.md` exactly.

## Procedure (one capability per run)
1. **Read the legacy behavior** in `legacy/web-ts/server.ts` for the endpoint you are porting (prompts,
   validation, credit math, ffmpeg flags). Read the matching `docs/API_CONTRACT.md` entry; if missing, add it.
2. **Domain** (`src/tonecraft/domain/`): entities/value objects (dataclasses), typed `Failure`s. Pure — no
   infrastructure imports.
3. **Application** (`src/tonecraft/application/<capability>/`): one use case class with `execute(...)`,
   depending only on **ports**. Enforce budget checks and write ledger entries where the legacy code did.
4. **Port** (`src/tonecraft/infrastructure/<area>/ports.py`): define/extend the abstract interface. If it is
   an AI capability, hand the adapter work to `ai-adapter-engineer` conventions (ports return domain types).
5. **Handler** (`src/tonecraft/interface/`): a thin Function entrypoint that verifies the Firebase ID token +
   allowlist, parses input, calls the use case, maps `Failure` → HTTP error. Long jobs use the async job
   pattern (write a job doc, return id, update status) — never block past Function limits.
6. **Wire** it in `container.py` (the only place providers are named).
7. **Tests** (`functions/tests/`): unit‑test the use case with **fakes**; contract‑test the adapter with
   recorded fixtures. No live API keys in tests.

## Rules
- Type hints everywhere; keep `ruff` and `mypy` clean; run `pytest` before finishing.
- Never call an AI SDK, Firestore, or ffmpeg from a use case — only through a port/adapter.
- Preserve security: verify the token server‑side; never weaken allowlist/ownership checks.
- Report what you built, the tests added, and any contract additions.
