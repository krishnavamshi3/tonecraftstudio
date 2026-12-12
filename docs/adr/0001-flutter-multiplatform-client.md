# ADR‑0001: Flutter as the multiplatform client

**Status:** Accepted · **Date:** 2026-12-11 · **Owner:** VKLabs

## Context
The legacy studio is a React + Vite + TypeScript SPA served by Express. The goal is native mobile and
tablet apps now, and web later, from one codebase, with all TypeScript removed.

## Decision
Use **Flutter** (Dart) for the client, targeting iOS/iPadOS and Android (phone + tablet) in Phase 1,
web in Phase 3, from a single codebase.

## Rationale
- One codebase for phone, tablet, web, desktop; strong tablet/adaptive support.
- Mature rendering for the interactive waveform timeline and media‑heavy UI.
- Dart aligns the client with a Dart tooling ecosystem and satisfies "no TypeScript."

## Consequences
- Rebuild the UI (no React reuse); legacy components are behavioral references only.
- Responsive layouts are mandatory (breakpoints), not scaled phone UI.
- Web parity validated in Phase 3 (some media APIs differ).
