# Security rules tests (Firestore Dirty Dozen + Storage)

Adversarial tests for [`../firestore.rules`](../firestore.rules) and
[`../storage.rules`](../storage.rules), codifying the security model in
`docs/reference/legacy-security-spec.md`: default-deny, the invite-only allowlist
gate, ownership isolation, strict entity validation, an immutable `ownerId`, the
append-only credit ledger, and per-owner isolation for client audio uploads.

Per `CLAUDE.md`, these must pass on the emulator before any rules change merges.

## Run

```bash
npm --prefix infra/firebase/test install
# Firestore rules:
firebase --project demo-tonecraft emulators:exec --only firestore \
  "node --test infra/firebase/test/firestore-rules.test.mjs"
# Storage rules:
firebase --project demo-tonecraft emulators:exec --only storage \
  "node --test infra/firebase/test/storage-rules.test.mjs"
```

`emulators:exec` boots the emulator, sets the `*_EMULATOR_HOST` env var, runs the
tests, and tears the emulator down.

## Status

⚠️ **Authored but not yet executed in this environment.** The Firebase emulator
requires **Java 21+** and the local machine has Java 17, so the emulator could
not be started here (same blocker documented in `docs/PROGRESS.md`). The suite is
written against `@firebase/rules-unit-testing` v4 and is ready to run once a
JDK 21+ is available. Update `docs/PROGRESS.md` when it has been run green.

## Firestore coverage (12 cases)

1. Unauthenticated read denied (default-deny).
2. Signed-in but non-allowlisted user denied (allowlist gate).
3. Approved owner can read own character.
4. Approved user cannot read another owner's character (isolation).
5. Create with spoofed `ownerId` denied.
6. Create missing a required key denied (anti-update-gap).
7. Create with invalid `role` enum denied.
8. Create with client-forged `createdAt` denied (must equal `request.time`).
9. Update cannot reassign `ownerId` (immutable owner).
10. Credit ledger is append-only (create ok; update/delete denied).
11. Cannot create a ledger entry billed to another owner.
12. Only the admin may manage `/allowedUsers` (non-admin write denied, admin ok).

## Storage coverage (10 cases)

1. Unauthenticated upload denied (default-deny).
2. Unauthenticated read denied.
3. Owner can upload audio into `audio/{uid}/…`.
4. Owner can read own audio.
5. Cannot upload into another owner's namespace (isolation).
6. Cannot read another owner's audio (isolation).
7. Non-`audio/*` content type rejected (upload hygiene).
8. Path outside `audio/` denied even for the owner (default-deny).
9. Owner can delete own audio.
10. Cannot delete another owner's audio (isolation).

Not covered here: generated media (songs, voice-overs, character images) — written
by Cloud Functions via the Admin SDK (bypasses rules) and served by public URL.
