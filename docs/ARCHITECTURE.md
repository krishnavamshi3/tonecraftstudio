# ToneCraft — Architecture

> Clean Architecture (Uncle Bob) end‑to‑end. **Dependencies point inward.** The domain knows nothing
> about Flutter, Firebase, Gemini, or HTTP. Infrastructure is swappable behind ports.

---

## 1. System Topology

```
┌───────────────────────────────────────────────────────────────────────────┐
│  Flutter Client (iOS · Android · tablet · future Web)                       │
│  feature-first · clean layers · Riverpod DI/state · go_router              │
│                                                                             │
│   presentation ─▶ domain (use cases, entities, repo PORTS) ◀─ data         │
│                                     │ repo impls call ▼                      │
└─────────────────────────────────────┼──────────────────────────────────────┘
                                       │ HTTPS (callable / https functions)
                      Firebase ID token│ (verified server-side)
                                       ▼
┌───────────────────────────────────────────────────────────────────────────┐
│  Firebase Cloud Functions (Python, gen2)  — the Studio API                  │
│                                                                             │
│   interface (fn handlers) ─▶ application (use cases) ─▶ domain (entities)   │
│                                     │                                        │
│                                     ▼  via PORTS (adapter pattern)           │
│   ┌──────────── infrastructure / adapters ─────────────────────────────┐    │
│   │ AI providers (Gemini…)  Firestore repos  Storage  FFmpeg(CloudRun) │    │
│   └────────────────────────────────────────────────────────────────────┘    │
└───────────────────────────────────────────────────────────────────────────┘
        │              │               │                 │
        ▼              ▼               ▼                 ▼
   Gemini API     Firestore       Cloud Storage     Cloud Run (ffmpeg)
  (Secret Mgr)   (+ rules)        (media assets)    (assembly/render)
```

**Why a backend at all?** API keys must never ship in a mobile app, and long FFmpeg renders + AI
video jobs are server workloads. The client orchestrates; the server executes and holds secrets.

---

## 2. The Dependency Rule

Inner layers never import outer layers. Concretely:

- **Domain** (pure Dart / pure Python): entities, value objects, `Failure` types, **ports** (abstract
  interfaces), use‑case contracts. No `firebase`, no `dio`, no `google-genai` imports. Ever.
- **Application / Use cases**: orchestrate domain + ports. One class per use case (`call()` / `execute()`).
- **Infrastructure / Data / Adapters**: implement ports using real tech (Gemini, Firestore, FFmpeg, HTTP).
- **Interface / Presentation**: Flutter widgets + Riverpod providers; Function HTTP handlers.

Wiring happens only at the **composition root** (Riverpod providers on the client; a DI container /
factory module on the server). Everything else depends on abstractions.

---

## 3. Monorepo Layout

```
tonecraftstudio/
├── apps/
│   └── tonecraft_app/            # Flutter client (Dart)
│       └── lib/
│           ├── core/             # env, theme, router, result, network, di
│           ├── design_system/    # tokens, components (responsive)
│           └── features/<name>/  # data / domain / presentation per feature
├── packages/                     # shared Dart packages (client-side)
│   ├── tonecraft_domain/         # pure Dart entities + repo ports (mirror of API contracts)
│   └── tonecraft_core/           # Result/Either, failures, value objects, utils
├── functions/                    # Firebase Cloud Functions (Python, gen2) = Studio API
│   └── src/tonecraft/
│       ├── domain/               # entities, ports (ABCs), failures  — pure
│       ├── application/          # use cases (one per studio action)
│       ├── infrastructure/
│       │   ├── ai/               # adapter ports + provider adapters (gemini/, …)
│       │   ├── persistence/      # Firestore repositories
│       │   ├── storage/          # Cloud Storage adapter
│       │   └── media/            # FFmpeg / Cloud Run assembly client
│       ├── interface/            # Function entrypoints (http/callable handlers)
│       └── container.py          # composition root (DI factory)
├── infra/firebase/               # firebase.json, firestore.rules, storage.rules, emulator config
├── docs/                         # this folder
├── .claude/                      # agentic dev: agents, skills, settings
├── CLAUDE.md                     # agent rules & conventions
├── melos.yaml / pubspec.yaml     # Dart workspace
└── legacy/web-ts/                # old TS app (reference only, deleted at parity)
```

**Shared contracts:** the Flutter `tonecraft_domain` entities and the Python `domain` entities are two
views of **one API contract**. The contract is defined once in [`docs/API_CONTRACT.md`](./API_CONTRACT.md)
(and, in a later phase, as JSON Schema / OpenAPI to codegen both sides). Until then they are kept in lockstep by hand and tests.

---

## 4. Backend Modular Services (ports)

Every AI capability is a **port** (abstract interface) with a provider adapter. The use case depends on
the port, never on Gemini. Swapping a model = new adapter + one line in the container.

| Service / Port | Responsibility | Today's adapter | Legacy endpoint(s) |
|---|---|---|---|
| `LlmDirectorPort` | scene planning, prompt authoring, memory sync | Gemini (flash‑lite/4) | `/analyze`, `/recommend-scenes`, `/agent-direct` |
| `TranscriptionPort` | song audio → timestamped segments | Gemini | `/transcribe-song` |
| `ScriptPort` | lyrics/storyscript generation | Gemini | `/generate-script` |
| `MusicPort` | music generation | Gemini Lyria | `/generate-song` |
| `VoiceoverPort` | text‑to‑speech narration | Gemini TTS | `/generate-voiceover` |
| `ImageGenerationPort` | draft/final starting frames | Gemini (Nano‑Banana) | `/generate-frame` |
| `VideoGenerationPort` | per‑scene clips, extend, lip‑sync | Gemini Omni (Veo) | `/generate-scene` |
| `MediaAssemblyPort` | concat, sync, upscale, subtitles | FFmpeg on Cloud Run | `/assemble` |
| `CharacterRepository` | character vault persistence | Firestore | `/characters*` |
| `ProjectRepository` | project persistence | Firestore | `/projects*` |
| `CreditLedgerPort` | append‑only spend log + budget check | Firestore | `/ledger` |
| `AuthGatePort` | verify ID token + allowlist check | Firebase Admin | (gate) |
| `StoragePort` | upload/serve media | Cloud Storage | `/studio-files` |

See [AI_MODEL_ADAPTERS.md](./AI_MODEL_ADAPTERS.md) for the adapter/factory/registry design.

---

## 5. Client Architecture (Flutter)

- **State & DI:** Riverpod (codegen `@riverpod`) as the composition root. One state solution, app‑wide.
  (Bloc considered; Riverpod chosen for a greenfield, async‑heavy app — ADR‑0004.)
- **Routing:** `go_router` with auth‑guard redirect.
- **Models:** `freezed` + `json_serializable` for immutable entities/DTOs.
- **Networking:** `dio` + interceptor that attaches the Firebase ID token and maps errors to `Failure`.
- **Error handling:** `Result<T>` / `Either<Failure, T>` across layers; no raw exceptions in presentation.
- **Responsive:** `LayoutBuilder` + breakpoints (`compact` / `medium` / `expanded`) for phone vs tablet;
  no fixed pixel layouts. Design tokens in `design_system`.
- **Feature layering:** each feature = `presentation` (widgets + notifiers) → `domain` (use cases, ports)
  ← `data` (repo impls + DTOs). Presentation never touches `data` directly.

---

## 6. Async AI Jobs

AI generation (frames, scenes, assembly) is long‑running. Pattern:

1. Client calls the Function → server validates budget, writes a `job` doc (`status: generating`), returns job id.
2. Server runs the provider adapter (or enqueues Cloud Run for FFmpeg), updates the job + entity status.
3. Client **watches** the Firestore doc (snapshot stream) for `ready` / `error`.

This keeps Functions within timeout limits and gives the UI live progress without polling loops.

---

## 7. Security Model (preserved & extended)

- **Two‑layer gate:** app login allowlist check **and** Firestore rules `isApprovedUser()`.
- **Server‑side token verification:** every privileged Function verifies the Firebase ID token and
  re‑checks the allowlist; never trusts client claims.
- **Secrets:** `GEMINI_API_KEY` and service credentials in Firebase Secret Manager (prod) / `.env` (emulator).
- **Append‑only ledger**, **ownership isolation**, **shadow‑field rejection** — carried from `firestore.rules`.
- No PII (invited emails, user data) leaves to third parties; AI calls send only project content.

---

## 8. Testing Strategy

| Layer | Test type | Tooling |
|---|---|---|
| Domain / use cases (both sides) | unit | `flutter test` / `pytest` |
| Ports ↔ adapters | contract tests (fakes + recorded responses) | `pytest`, `mocktail` |
| Firestore rules | rules unit tests (Dirty‑Dozen payloads) | `@firebase/rules-unit-testing` on emulator |
| Functions end‑to‑end | integration on **Firebase Emulator Suite** | emulator + `pytest` |
| Flutter UI | widget + golden | `flutter test` |

Legacy security spec's **Dirty Dozen adversarial payloads** become the rules test suite.
