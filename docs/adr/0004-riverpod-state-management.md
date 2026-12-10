# ADR‑0004: Riverpod for client state management & DI

**Status:** Accepted · **Date:** 2026-12-11 · **Owner:** VKLabs

## Context
The client is greenfield and async‑heavy (many long AI calls, live Firestore streams). We need one
state‑management + dependency‑injection solution that doubles as the composition root for Clean Architecture.

## Decision
Use **Riverpod** (with `@riverpod` codegen) for state and DI. Providers are the composition root where
ports are bound to implementations. One state solution app‑wide.

## Rationale
- 2026 guidance favors Riverpod for greenfield, async‑heavy apps; best ergonomics for app‑wide async state.
- Compile‑safe DI without a separate service locator; integrates with `AsyncValue` for AI job states.
- Bloc is better for large/regulated teams needing auditable event logs — not our current profile.

## Consequences
- Team adopts Riverpod codegen conventions (build_runner).
- If auditable, replayable state transitions become a requirement later, revisit Bloc for specific features.
