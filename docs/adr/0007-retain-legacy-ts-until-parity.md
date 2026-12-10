# ADR‑0007: Retain legacy TypeScript as reference until parity, then delete

**Status:** Accepted · **Date:** 2026-12-11 · **Owner:** VKLabs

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
