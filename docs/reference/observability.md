# Observability & Error Budgets — ToneCraft Functions

> Phase F (Phase 5 hardening). How the Python Cloud Functions backend is observed
> in production: structured request logs, the log-based metrics built from them,
> and the SLOs + error-budget policy those metrics feed.

## 1. Structured request logging

Every function call emits **one** structured JSON line to stdout via
`tonecraft.infrastructure.observability` (`log_request`), from the single
`_run` / `_finish` path in [`functions/main.py`](../../functions/main.py). Cloud
Logging ingests a stdout JSON line as a structured entry: the reserved
`severity` / `message` keys are promoted, and every other key lands in
`jsonPayload`.

Fields on each record (see `request_metrics.build_request_record`):

| Field | Meaning |
|---|---|
| `severity` | `INFO` (<400) · `WARNING` (4xx) · `ERROR` (5xx) |
| `logType` | always `"request"` (filter key for the metrics below) |
| `function` | function name, e.g. `generate_scene` |
| `method` | HTTP verb |
| `status` | HTTP status code |
| `latencyMs` | server-side handler latency, rounded to 0.1 ms |
| `outcome` | `ok` · `client_error` (4xx) · `server_error` (5xx) |
| `ok` | boolean convenience for counters |
| `creditsUsed` / `modelUsed` / `jobId` | present on billed successes (spend + model-mix metrics) |
| `errorCode` | failure `code` on 4xx/5xx (error-breakdown metric) |

Telemetry never raises into the request path (`emit` swallows its own errors),
and `latencyMs` is handler time only (the platform also records request latency).

## 2. Log-based metrics (Cloud Monitoring)

Create these as **log-based metrics** over the `logType="request"` entries (no
code deploy needed — they read the fields above):

- **`request_count`** (counter) — filter `jsonPayload.logType="request"`, label by
  `function`, `outcome`. Drives request rate and the error-rate SLI.
- **`server_error_count`** (counter) — add `jsonPayload.outcome="server_error"`.
  Numerator of the availability error budget.
- **`request_latency`** (distribution) — value `jsonPayload.latencyMs`, label by
  `function`. p50/p95/p99 per path.
- **`credits_spent`** (distribution/counter) — value `jsonPayload.creditsUsed`,
  label by `function`, `modelUsed`. Cost + model-mix dashboard.

## 3. SLIs, SLOs & error budgets

Only **`server_error`** (5xx) spends the availability budget. `client_error`
(4xx) is a caller problem (bad input, not on the allowlist, over budget) and is
tracked separately, not counted against availability.

| Path (group) | Availability SLO | Latency SLO (p95) | Window |
|---|---|---|---|
| Control-plane: `status`, `admin_allowlist` | 99.9 % non-5xx | 800 ms | 28 d |
| Sync generation: `generate_script`, `recommend_scenes`, `direct_scenes`, `generate_voiceover`, `audio_probe` | 99.5 % non-5xx | 8 s | 28 d |
| Heavy generation (jobs): `generate_frame`, `generate_scene`, `generate_song`, `characters_generate`, `assemble_video` | 99.0 % non-5xx | 60 s | 28 d |

**Error budget = 1 − SLO**, over the 28-day window. E.g. heavy generation at
99.0 % → a **1.0 %** budget of 5xx responses.

**Policy**
- **Budget healthy (>25 % remaining):** ship normally.
- **Budget <25 %:** freeze risky changes to that path group; prioritize
  reliability fixes; alert on-call.
- **Budget exhausted (0 %):** change freeze on the path group except reliability
  work until the trailing-window budget recovers.

**Alerts** (Cloud Monitoring policies on the metrics above)
- Fast burn: 5xx rate > 2 % for 5 min on any heavy-generation function → page.
- Slow burn: path group projected to exhaust its 28-day budget → ticket.
- Latency: p95 above the path's SLO for 15 min → ticket.

## 4. Cost control

`creditsUsed` × `modelUsed` on success records gives live spend per path and
model without parsing response bodies. The credit rates themselves are pinned by
[`tests/test_generation_costs.py`](../../functions/tests/test_generation_costs.py)
(single source of truth: `infrastructure/ai/models.py`), and sustained-load
budget enforcement is proven by
[`tests/test_generation_load.py`](../../functions/tests/test_generation_load.py).
Per-project spend is additionally capped **before** any paid call by the
`BudgetGuard` (`application/credits/budget_guard.py`).

## 5. Not here yet

- Distributed tracing (Cloud Trace / OpenTelemetry spans across function →
  Gemini → Cloud Run) — deferred; the per-request record + `jobId` correlation
  is the current floor.
- A Cloud Monitoring dashboard + alert policies as IaC — the definitions above
  are ready to apply once a GCP project exists (`flutterfire configure` /
  deploy are still blocked on a real project).
