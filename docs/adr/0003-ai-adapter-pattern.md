# ADR‑0003: Adapter pattern for all AI providers

**Status:** Accepted · **Date:** 2026-12-11 · **Owner:** VKLabs

## Context
Legacy `server.ts` calls `@google/genai` directly inside route handlers (10+ sites). The user wants to
*"follow adapter pattern — may want to use different models in future"* and modular services for
transcription, image generation, video generation, etc.

## Decision
Define a **port** (abstract interface) per AI capability. Each provider is an **adapter** implementing the
port. A **registry/factory** at the composition root selects the adapter by provider + model id. Use cases
depend only on ports and return **domain** result types (never SDK objects).

See [AI_MODEL_ADAPTERS.md](../AI_MODEL_ADAPTERS.md) for the full design.

## Rationale
- Swapping/adding a model = new adapter + registry line; zero changes to domain/use cases/UI.
- Enables deterministic **fakes** for tests (no keys, no network).
- Model catalog (ids/credits/capabilities) is data in `models.py`, not branching logic in business code.

## Consequences
- Slight upfront boilerplate (ports + adapters) vs. direct SDK calls.
- Model ids from legacy (some fictional/aliased) are mapped to real provider ids inside adapter config.
