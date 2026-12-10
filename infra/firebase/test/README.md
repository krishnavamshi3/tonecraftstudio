# Firestore rules tests (Dirty Dozen)

Adversarial tests for [`../firestore.rules`](../firestore.rules), codifying the
security model in `docs/reference/legacy-security-spec.md`: default-deny, the
invite-only allowlist gate, ownership isolation, strict entity validation, an
immutable `ownerId`, and the append-only credit ledger.

Per `CLAUDE.md`, these must pass on the emulator before any rules change merges.

## Run

```bash
npm --prefix infra/firebase/test install
# From the repo root (firebase.json already points at the rules + emulator):
firebase --project demo-tonecraft emulators:exec --only firestore \
  "node --test infra/firebase/test"
```

`emulators:exec` boots the Firestore emulator, sets `FIRESTORE_EMULATOR_HOST`,
runs the tests, and tears the emulator down.

## Status

⚠️ **Authored but not yet executed in this environment.** The Firebase emulator
requires **Java 21+** and the local machine has Java 17, so the emulator could
not be started here (same blocker documented in `docs/PROGRESS.md`). The suite is
written against `@firebase/rules-unit-testing` v4 and is ready to run once a
JDK 21+ is available. Update `docs/PROGRESS.md` when it has been run green.

## Coverage (12 cases)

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
