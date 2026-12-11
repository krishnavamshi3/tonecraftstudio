# ADR‑0007: Retain legacy TypeScript as reference until parity, then delete

**Status:** Fulfilled (legacy deleted 2026-12-11) · **Date:** 2026-12-11 · **Owner:** VKLabs

> **Outcome (2026-12-11):** the parity gate passed — all 23 legacy routes are at parity (22 ported, the
> `audio/sample` dev-demo reclassified out-of-scope) — and `legacy/web-ts/` was removed with
> `git rm -r legacy/web-ts` (44 files, 4.7M). The old TypeScript source remains recoverable from git
> history. This ADR is kept for the record; the decision below is now history.

## Context
The directive is to *remove TypeScript entirely*. But the legacy app (`server.ts`, `src/`) is the only
precise specification of current behavior (prompts, credit math, ffmpeg args, scene rules).

## Decision
Move the legacy app to `legacy/web-ts/` (done, history preserved via `git mv`). Keep it as the **porting
reference** during migration. **Delete it in Phase 5** once every capability is at parity and tested.

## Rationale
- "Remove TypeScript entirely" is the end state; deleting before parity would destroy the spec and risk
  silent behavior loss (prompt wording, credit tables, ffmpeg flags).
- Clearly fenced under `legacy/` so it is never built or shipped and is trivially removable.

## Consequences
- Repo temporarily contains TypeScript under `legacy/` (not compiled, not shipped).
- Phase 5 includes an explicit `git rm -r legacy/web-ts` step and a parity checklist gate.
