# ADR‑0005: Monorepo (Dart workspace + Firebase Functions)

**Status:** Accepted · **Date:** 2026-12-11 · **Owner:** VKLabs

## Context
We have a Dart client, shared Dart packages, a Python Functions backend, Firebase config, docs, and
agentic tooling. They should version and evolve together.

## Decision
Single Git monorepo:
- `apps/tonecraft_app` (Flutter) and `packages/*` (shared Dart) form a **Dart pub workspace** (Dart ≥ 3.10),
  with **Melos** for task orchestration.
- `functions/` is the Python Firebase Functions project (its own venv/requirements).
- `infra/firebase` holds `firebase.json`, rules, and emulator config.

## Rationale
- Atomic cross‑cutting changes (contract + client + server) in one PR.
- Dart workspace gives shared resolution for app + packages; Melos runs analyze/test/format across packages.
- Python backend stays isolated with its own tooling but lives beside the contract it serves.

## Consequences
- Two dependency managers (pub + pip) — documented in README and CLAUDE.md.
- CI runs Dart and Python pipelines; emulator for integration.
