# ToneCraft Security Specification (Phase 0 — Payload-First TDD)

## 1. Data Invariants
1. **Private Allowlist Gate (`isApprovedUser`)**: Only the bootstrapped studio Admin (`vamshidude77@gmail.com` with `email_verified == true`) or verified Google accounts listed in `/allowedUsers/{email}` with `active == true` may read or write any studio collection (`characters`, `projects`, `scenes`, `creditLedger`).
2. **Admin-Only Permission Management**: Only `isAdmin()` may list, create, update, or delete `/allowedUsers/{email}` documents. Non-admin verified users may only `get` their own exact `/allowedUsers/{request.auth.token.email.lower()}` document to verify membership (zero PII exposure of other invited emails).
3. **Strict Ownership Isolation**: Within approved accounts, users can only read, write, or delete their own `characters`, `projects`, `scenes`, and `creditLedger` records (`ownerId == request.auth.uid`).
4. **Safe Non-Existent Document Checks**: `allow get` permits checking existence (`resource == null`) for approved users so `getDoc` checks before upserts or deletes return `{ exists: false }` instead of crashing on null `resource.data`. `allow delete` strictly enforces `resource != null && isOwner(existing().ownerId)`.
5. **Project Credit Budget & Scoped Characters**: `StudioProject.creditBudget` is optional (`null` or number `0..1000000`). `CharacterProfile.projectId` is optional (`null` for Global Vault or valid project ID string `<= 128`).
6. **Master Gate on Scenes**: Subcollection `/projects/{projectId}/scenes/{sceneId}` verifies parent project ownership via `ownsExistingProject(projectId)` / `ownsProjectAfter(projectId)`.

## 2. Dirty Dozen Adversarial Payloads (Must Return PERMISSION_DENIED)
1. **Uninvited Google Account Read**: Verified user `stranger@gmail.com` (not in `/allowedUsers`) attempts `list /projects` -> DENIED (`isApprovedUser()` fails).
2. **Unverified Admin Email Spoof**: User with `email: "vamshidude77@gmail.com"` and `email_verified: false` attempts `list /allowedUsers` -> DENIED (`isVerifiedUser()` fails).
3. **Self-Invite Privilege Escalation**: Non-admin user attempts `create /allowedUsers/stranger@gmail.com` -> DENIED (`isAdmin()` required).
4. **PII Leak Attempt**: Invited user `friend@gmail.com` attempts `get /allowedUsers/other@gmail.com` or `list /allowedUsers` -> DENIED (self-get only; list is admin-only).
5. **Paused User Access**: User in `/allowedUsers` with `active: false` attempts `create /projects/p1` -> DENIED (`active == true` required).
6. **Cross-Owner Project Theft**: Approved user A attempts `update /projects/userB_proj` -> DENIED (`isOwner()` fails).
7. **Shadow Field Injection**: Approved user attempts `update /projects/p1` with extra ghost field `isAdmin: true` -> DENIED (`hasOnly` & `affectedKeys` fail).
8. **Invalid Credit Budget Poisoning**: Approved user sets `creditBudget: -500` or `"unlimited"` -> DENIED (`isOptionalNumber` fails).
9. **ID Poisoning**: User attempts `create /characters/../../../evil` -> DENIED (`isValidId` regex fails).
10. **Timestamp Spoofing**: User sends `createdAt: Timestamp(2020)` instead of `serverTimestamp()` -> DENIED (`incoming().createdAt == request.time` fails).
11. **Ledger Tampering**: Approved user attempts `update` or `delete` on `/creditLedger/led_1` -> DENIED (append-only `allow update, delete: if false`).
12. **Orphan Scene Creation**: Approved user creates `/projects/nonexistent/scenes/s1` without owning parent project -> DENIED (`ownsProjectAfter` fails).
