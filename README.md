# ToneCraft — VKLabs

**ToneCraft** (codename *LullabyCut Studio*) is an agentic AI video studio that turns a nursery‑rhyme song
or story script into a character‑consistent YouTube video in **16:9** and **9:16**, with an audio‑synced
timeline, reusable character cast, and per‑project credit budgets.

> **Status:** migrating from a legacy React/Express **TypeScript** app to a **Flutter** client
> (mobile · tablet · future web) + **Firebase Cloud Functions (Python)** backend. See
> [`docs/`](./docs) for the full plan. This is a VKLabs project.

## Architecture (one line)
Flutter client (clean architecture + Riverpod) → Firebase Cloud Functions (Python, clean architecture +
**adapter pattern** for swappable AI models) → Firestore / Auth / Storage, with heavy FFmpeg assembly on
Cloud Run. Secrets never ship to the client. Full detail: [docs/ARCHITECTURE.md](./docs/ARCHITECTURE.md).

## Repository layout
```
apps/tonecraft_app/   Flutter client (Dart)
packages/             shared pure-Dart packages (tonecraft_core, tonecraft_domain)
functions/            Firebase Cloud Functions (Python 3.11) — the Studio API
infra/firebase/       firestore.rules, storage.rules, indexes
docs/                 requirements, architecture, ADRs, migration plan, API contract, progress
.claude/              agentic dev: agents, skills  (+ CLAUDE.md at root)
legacy/web-ts/        old TypeScript app — reference only, deleted at parity (ADR-0007)
```

## Key docs
- [REQUIREMENTS.md](./docs/REQUIREMENTS.md) · [ARCHITECTURE.md](./docs/ARCHITECTURE.md) ·
  [MIGRATION_PLAN.md](./docs/MIGRATION_PLAN.md) · [AI_MODEL_ADAPTERS.md](./docs/AI_MODEL_ADAPTERS.md)
- [PROGRESS.md](./docs/PROGRESS.md) — live migration state (the orchestrator's memory)
- [adr/](./docs/adr) — architecture decisions · [CLAUDE.md](./CLAUDE.md) — agent rules

## Develop

### Client (Flutter)
```bash
cd apps/tonecraft_app
flutter pub get
flutter analyze && flutter test
flutter run --dart-define=TONECRAFT_API_BASE_URL=http://127.0.0.1:5001/demo-tonecraft/us-central1
```

### Backend (Python Functions)
```bash
cd functions
python3.11 -m venv .venv && source .venv/bin/activate
pip install -r requirements-dev.txt
ruff check . && mypy tonecraft main.py && pytest
```

### Firebase emulator (local, offline)
```bash
cp .env.example .env            # add your GEMINI_API_KEY for live AI
firebase emulators:start --project demo-tonecraft
```
Requires `firebase-tools` and Java. Uses a `demo-` project id so no real Firebase project is touched.

## Prerequisites
Flutter ≥ 3.44 · Dart ≥ 3.12 · Python 3.11 · Java 17 (emulator) · FFmpeg · firebase-tools.
