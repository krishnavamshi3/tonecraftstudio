# ADR‑0002: Backend on Firebase Cloud Functions (Python, gen2) + Cloud Run for FFmpeg

**Status:** Accepted · **Date:** 2026-12-11 · **Owner:** VKLabs

## Context
AI API keys cannot ship in a mobile app, and FFmpeg rendering + AI video jobs are server workloads. The
user directed: *"Write firebase server functions and all."* TypeScript must be removed entirely. The app
already uses Firebase (Firestore, Google Auth, security rules).

## Decision
Implement the Studio API as **Firebase Cloud Functions, 2nd gen, in Python 3.12**. Keep **Firestore**
(data), **Firebase Auth** (Google sign‑in + allowlist), and **Cloud Storage** (media). Run heavy
**FFmpeg assembly on a Cloud Run service** (ffmpeg in the image) invoked by a Function.

## Rationale
- Firebase Functions support **Node (TS/JS) or Python**; Python is the clean non‑TypeScript choice and
  has a first‑class Firebase Admin SDK + Secret Manager + Emulator Suite.
- Keeps the existing Firestore security model (`firestore.rules`) and Google auth intact.
- Avoids an unofficial server‑side Firebase Dart SDK (Admin Dart Auth is still experimental).
- Cloud Functions have execution/timeout/runtime limits unsuited to long ffmpeg renders → Cloud Run.

## Alternatives considered
- **All‑Dart (Dart Frog / Serverpod):** elegant shared models, but no first‑class Firebase Functions,
  and Admin‑Dart auth is experimental. Rejected given the explicit "firebase functions" directive.
- **Node/TypeScript Functions:** violates "remove TypeScript entirely."

## Consequences
- No shared Dart domain package with the server; the **API contract** is the shared source of truth
  (`API_CONTRACT.md`), later codegen'd via JSON Schema/OpenAPI.
- Two language toolchains (Dart client, Python server) — mitigated by strict contracts + tests.
- FFmpeg lives in a separate Cloud Run image; Functions enqueue/invoke it (async job pattern).
