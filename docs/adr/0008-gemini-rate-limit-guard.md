# ADR‑0008: Gemini rate-limit guard

**Status:** Accepted · **Date:** 2026-12-12 · **Owner:** VKLabs

## Context
Every AI capability reaches Gemini through one SDK boundary
(`infrastructure/ai/gemini/client.py`) via per-capability adapters. Gemini enforces account-wide RPM/RPD/TPM
quotas; when traffic exceeds them the provider returns hard `429`/quota errors that surface to the user as
opaque failures. We want the backend to **degrade gracefully** — track usage and refuse *before* a Gemini
call when a configured limit would be exceeded, returning a clean typed `429` instead of letting the
provider reject us. The codebase already has the right shape for this in `BudgetGuard`
(`application/credits/budget_guard.py`): an application-layer policy that reads durable state through a port
and returns a typed `Failure` before any paid call.

## Decision
Add a **`RateLimitGuard`** (application layer) enforced at the same call site as `BudgetGuard`, just before
the provider call in each AI use case. It reserves one request slot per enabled window through a domain port
**`UsageCounterPort`**; the production adapter **`FirestoreUsageCounter`** keeps fixed-window counters in a
server-only `rateLimits/` collection, atomically via a Firestore transaction. A fake `InMemoryUsageCounter`
backs tests.

Three decisions, settled:

1. **Counters live in Firestore (fixed-window), not in-memory.** Cloud Functions scale to many instances and
   cold-start often; in-memory counters are per-instance, so a *global* cap would be multiplied by the
   instance count (the exact failure we are preventing) and reset on every cold start. Firestore is shared
   and durable, supports atomic check-and-increment, costs ~one small read+write per guarded call, and is
   already the store for the ledger/jobs/budgets. Fixed-window (one doc per `scope|window|bucket`) keeps the
   reserve a single atomic transaction. Each doc carries `expiresAt` so a Firestore TTL policy can reap
   stale buckets (no cleanup code).

2. **Limits are request-count caps across three env-configured dimensions, default OFF** (`0` = disabled,
   mirroring `BudgetGuard`): `GEMINI_RL_GLOBAL_RPM` (all users/models — the primary provider-429 shield),
   `GEMINI_RL_USER_RPM`, and `GEMINI_RL_USER_RPD` (per-user fairness + an abuse/cost cap). Config is a
   `RateLimitConfig` dataclass built from env in `infrastructure/config/env_config.py`. The counter scope
   carries the model so per-model caps are a later config change, not a redesign. **Token-per-day is out of
   scope**: there is no reliable pre-call token count and the system meters in *credits*, not tokens.

3. **Breach hard-refuses, uniformly.** The guard returns a `RateLimitFailure` (`code="rate_limited"`,
   `http_status=429`, `retry_after_seconds`) before the call; the use case returns `Err(...)`. A "warn" that
   still calls the provider would not prevent the 429 — the point is to *not* call. Gracefulness is in the
   payload, not soft-degrading: the failure carries a human message + `retry_after_seconds` (time to window
   reset), surfaced by `error_response` as `{ error, code, retryAfterSeconds }` so the Flutter client can
   show "try again in Ns".

## Placement
The guard sits in the **use cases**, not wrapping `GeminiClient` or the adapters. Per-user enforcement needs
the `uid` (`AuthenticatedUser`), which exists only in the use case — `client.sdk()` and
`adapter.generate(prompt, model)` have no user identity, and threading a uid through every AI port would be
an invasive cross-cutting change. One `check_and_reserve(owner_id, model)` call checks the global *and*
per-user dimensions, so a single call site covers both without a second enforcement point.

## Consequences
- Each AI use case gains an optional `rate_limiter` (default `None`, so untouched call paths and tests are
  unaffected) and a 3-line check, mirroring the budget check — uniform and reviewable.
- Residual risk: a new AI use case could forget to wire the guard. This is the same accepted risk as
  `BudgetGuard`, and both are wired together in `container.py`.
- One extra Firestore read+write per guarded Gemini call when any limit is enabled; none when all are `0`.
- `rateLimits/` is server-only; `firestore.rules` denies all client read/write (Dirty-Dozen case 15).
