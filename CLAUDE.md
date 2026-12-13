# CLAUDE.md — ToneCraft (VKLabs)

Operating rules for agents working in this repo. Read this before writing code. Full rationale in
[`docs/`](./docs); start with [ARCHITECTURE.md](./docs/ARCHITECTURE.md) and [MIGRATION_PLAN.md](./docs/MIGRATION_PLAN.md).

## What this is
**ToneCraft** (codename *LullabyCut Studio*), a VKLabs product: an agentic AI studio that turns a
nursery‑rhyme song/story into character‑consistent 16:9 + 9:16 videos. We are **migrating** it from a
legacy React/Express **TypeScript** app to a **Flutter** client + **Firebase Cloud Functions (Python)** backend.

## Golden rules
1. **Clean Architecture, Dependency Rule, no exceptions.** Dependencies point inward. The **domain layer
   is pure** — no `firebase`, `dio`, `google-genai`, `flutter`, or HTTP imports in domain/use cases.
2. **Adapter pattern for every external system.** AI providers, Firestore, Storage, FFmpeg are reached
   only through **ports** (abstract interfaces). Use cases depend on ports, never on SDKs.
   See [AI_MODEL_ADAPTERS.md](./docs/AI_MODEL_ADAPTERS.md).
3. **No secrets on the client.** API keys live in Firebase Secret Manager (prod) / `.env` (emulator).
   The Flutter app never holds an AI key. Never commit `.env` (only `.env.example`).
4. **Contract first.** Before porting an endpoint, add/confirm its shape in [API_CONTRACT.md](./docs/API_CONTRACT.md).
5. **Vertical slices + tests.** Port a capability through all layers and write its tests in the same change.
   A capability is not "done" without tests (see MIGRATION_PLAN "Definition of Done").
6. **Legacy TS is gone.** `legacy/web-ts/` was deleted on 2026-12-11 once the parity gate passed. Behavior
   has been ported (prompts, credit math, ffmpeg flags); the git history holds the old source if ever needed.
7. **Preserve the security model.** Allowlist gate + `firestore.rules` + append‑only ledger + ownership
   isolation. Verify the Firebase ID token server‑side on every privileged call.
8. **Keep the progress memory truthful.** [`docs/PROGRESS.md`](./docs/PROGRESS.md) is the single source of
   truth for migration state. The `orchestrator` agent reads it first every run; **every agent updates it on
   completion** (flip the capability matrix, check phase items, append a changelog line, bump the header).
   Never let it drift from reality.

## Repo map
- `apps/tonecraft_app/` — Flutter client. Feature‑first: `lib/features/<f>/{data,domain,presentation}`,
  shared `lib/core/` and `lib/design_system/`.
- `packages/tonecraft_domain/`, `packages/tonecraft_core/` — shared pure‑Dart packages.
- `functions/` — Firebase Cloud Functions (Python 3.12). Layers under `src/tonecraft/`:
  `domain/` → `application/` (use cases) → `infrastructure/` (adapters) → `interface/` (handlers);
  wired in `container.py`.
- `infra/firebase/` — `firebase.json`, `firestore.rules`, `storage.rules`, emulator config.
- `docs/`, `.claude/` — planning + agentic tooling.
- `legacy/web-ts/` — **removed** (2026-12-11, parity gate passed); recover old source from git history if needed.

## Conventions
### Flutter / Dart
- State & DI: **Riverpod** (`@riverpod` codegen). Providers are the composition root.
- Routing: `go_router` with an auth guard. Models: `freezed` + `json_serializable`.
- Networking: `dio` with an interceptor attaching the Firebase ID token; map errors to `Failure`.
- Return `Result`/`Either<Failure,T>` across layers; presentation never throws raw exceptions.
- Responsive: breakpoints (`compact`/`medium`/`expanded`); never hard‑code phone pixel layouts.
- Run `melos run analyze` and `melos run test` before claiming done. `dart format` all Dart.

### Python Functions
- Python 3.12, type hints everywhere, `dataclass`/`pydantic` for DTOs. `ruff` + `mypy` clean.
- Ports are `abc.ABC`. Adapters live in `infrastructure/<area>/<provider>/`. Fakes in `.../fakes/`.
- One use case per studio action (`application/<capability>/<verb>_use_case.py`, `execute()`).
- Tests with `pytest`; adapters get contract tests using fakes/recorded fixtures (no live keys in CI).
- Long jobs (frames/scenes/assembly) use the async job pattern (ARCHITECTURE §6), not blocking calls.

### Firestore rules
- Edit `infra/firebase/firestore.rules`. Every change re‑runs the **Dirty‑Dozen** rules tests
  (docs/reference/legacy-security-spec.md) on the emulator before merge.

## Commands
```bash
melos bootstrap           # resolve the Dart workspace
melos run analyze         # analyze all Dart packages
melos run test            # test all Dart packages
dart format .             # format Dart
# Functions (from functions/):
python -m venv .venv && source .venv/bin/activate && pip install -r requirements.txt
ruff check . && mypy . && pytest
# NB: the Firebase CLI serves/discovers functions from functions/venv/ (not .venv/).

# Firebase emulators — firebase.json is at the REPO ROOT; run from there.
# Emulators need a JDK. As of firebase-tools 15.39.0 (2026-12-12) the CLI REFUSES JDK < 25
# ("Please install a JDK at version 25 or above"). RESOLVED 2026-12-12: Homebrew `openjdk@25`
# (25.0.5.1) is installed and `~/.zshrc` now defaults JAVA_HOME to it, so a fresh terminal is ready.
# NB: openjdk@25 is keg-only (not in /Library/Java), so `/usr/libexec/java_home -v 25` will NOT find it;
# point at the Homebrew libexec path directly if you ever need to set it explicitly:
#   export JAVA_HOME=/opt/homebrew/opt/openjdk@25/libexec/openjdk.jdk/Contents/Home
firebase --project demo-tonecraft emulators:start            # all emulators (Functions discovery OK)
# Security rules tests (install once: npm --prefix infra/firebase/test install):
firebase --project demo-tonecraft emulators:exec --only firestore \
  "node --test infra/firebase/test/firestore-rules.test.mjs"   # 14 cases (12 Dirty-Dozen + 2 jobs)
firebase --project demo-tonecraft emulators:exec --only storage \
  "node --test infra/firebase/test/storage-rules.test.mjs"      # storage rules (10) — green
```

**Verified toolchain (2026-12-12 — Functions discovery + both rules suites pass):**
**JDK 25.0.5.1 (Homebrew `openjdk@25`, now the shell default)** · Node v24.18.0 · firebase-tools 15.39.0 ·
`functions/venv` (Python 3.11.13): firebase-functions 0.7.0, firebase-admin 7.8.0, functions-framework 3.10.3 ·
emulators: firestore-emulator v1.22.0, storage-rules-runtime v1.1.3 ·
test harness: @firebase/rules-unit-testing 4.0.1, firebase 11.10.0.
_Note:_ **firebase-tools 15.39.0 requires JDK ≥ 25** (2026-12-12). Resolved by installing `openjdk@25` and
defaulting `JAVA_HOME` to it in `~/.zshrc`; both rules suites now run green (firestore 14/14 + storage 10/10).
The earlier Phase A JDK 21.0.2 no longer runs the emulators.

## Definition of Done (every capability)
Contract entry → server domain+use case (tested) → port+adapter (contract‑tested) → handler wired →
emulator/integration test (or documented skip) → Flutter slice (tested) → legacy endpoint marked superseded.

## Guardrails for agents
- Do not weaken security rules, the allowlist, or ownership checks to "make it work."
- Do not put an AI SDK call inside a use case or a widget — only inside an adapter.
- Do not introduce a second state‑management library or a service locator alongside Riverpod.
- Prefer small, reviewable vertical slices over large horizontal layers.
- **Generated media is sacred.** A generated frame/clip is attached to its scene by the *backend* the moment
  it exists (`ScenePersistencePort`). It is deleted only by an explicit, confirmed user action (delete,
  rebuild) — never by an ordinary edit. Client scene writes exclude media (`SceneDto.toUpdateMap`
  `includeMedia: false`); only delete/rebuild/generation-fallback pass `includeMedia: true`.
