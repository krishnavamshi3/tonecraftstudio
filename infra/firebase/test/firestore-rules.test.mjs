/**
 * Dirty-Dozen adversarial firestore.rules tests.
 *
 * Codifies docs/reference/legacy-security-spec.md: default-deny, invite-only
 * allowlist gate, ownership isolation, strict entity validation, immutable
 * owner, and the append-only credit ledger. CLAUDE.md requires these to pass on
 * the emulator before any rules change merges.
 *
 * Run:  firebase emulators:exec --only firestore "npm --prefix infra/firebase/test test"
 * (needs firebase-tools + Java 21+; see README.md.)
 */
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';
import test, { before, after } from 'node:test';
import {
  initializeTestEnvironment,
  assertFails,
  assertSucceeds,
} from '@firebase/rules-unit-testing';
import {
  doc,
  getDoc,
  setDoc,
  updateDoc,
  deleteDoc,
  serverTimestamp,
} from 'firebase/firestore';

const here = dirname(fileURLToPath(import.meta.url));
const RULES = readFileSync(join(here, '..', 'firestore.rules'), 'utf8');
const ADMIN_EMAIL = 'vamshidude77@gmail.com';

let env;

const verified = (uid, email) =>
  env.authenticatedContext(uid, { email, email_verified: true });

const validCharacter = (uid, id) => ({
  id,
  ownerId: uid,
  name: 'Luna',
  role: 'Lead Singer',
  source: 'uploaded',
  styleDna: 'teal cloak, starry owl girl',
  lipSyncStyle: 'full_singing',
  accentColor: '#14b8a6',
  referenceImages: [],
  usedInProjects: 0,
  createdAt: serverTimestamp(),
  updatedAt: serverTimestamp(),
});

const validLedgerEntry = (uid, id) => ({
  id,
  ownerId: uid,
  projectId: 'vault',
  projectTitle: 'Global Character Vault',
  action: 'Generated global character "Luna" (1K)',
  model: 'gemini-3.1-flash-lite-image',
  credits: 3,
  estimatedUsd: 0.04,
  createdAt: serverTimestamp(),
});

async function seed(fn) {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await fn(ctx.firestore());
  });
}

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-tonecraft',
    firestore: { rules: RULES },
  });
});

after(async () => {
  if (env) await env.cleanup();
});

test.beforeEach(async () => {
  await env.clearFirestore();
  // The standard approved creator used across tests.
  await seed(async (db) => {
    await setDoc(doc(db, 'allowedUsers', 'creator@example.com'), {
      email: 'creator@example.com',
      displayName: 'Creator',
      role: 'creator',
      active: true,
      addedBy: 'adminUid',
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    });
  });
});

// 1. Default-deny: anonymous cannot read characters.
test('1: unauthenticated read is denied', async () => {
  const db = env.unauthenticatedContext().firestore();
  await assertFails(getDoc(doc(db, 'characters', 'char_1')));
});

// 2. Signed-in but NOT on the allowlist is denied.
test('2: signed-in non-allowlisted user cannot read', async () => {
  await seed((db) => setDoc(doc(db, 'characters', 'char_1'), validCharacter('intruderUid', 'char_1')));
  const db = verified('intruderUid', 'intruder@example.com').firestore();
  await assertFails(getDoc(doc(db, 'characters', 'char_1')));
});

// 3. Approved user can read their own character.
test('3: approved owner can read own character', async () => {
  await seed((db) => setDoc(doc(db, 'characters', 'char_1'), validCharacter('creatorUid', 'char_1')));
  const db = verified('creatorUid', 'creator@example.com').firestore();
  await assertSucceeds(getDoc(doc(db, 'characters', 'char_1')));
});

// 4. Ownership isolation: approved user cannot read another user's character.
test('4: approved user cannot read another owners character', async () => {
  await seed((db) => setDoc(doc(db, 'characters', 'char_2'), validCharacter('someoneElse', 'char_2')));
  const db = verified('creatorUid', 'creator@example.com').firestore();
  await assertFails(getDoc(doc(db, 'characters', 'char_2')));
});

// 5. Owner spoofing: cannot create a character owned by someone else.
test('5: cannot create character with spoofed ownerId', async () => {
  const db = verified('creatorUid', 'creator@example.com').firestore();
  const data = { ...validCharacter('creatorUid', 'char_3'), ownerId: 'victimUid' };
  await assertFails(setDoc(doc(db, 'characters', 'char_3'), data));
});

// 6. Anti-update-gap: a character missing a required key is rejected.
test('6: create with missing required key is denied', async () => {
  const db = verified('creatorUid', 'creator@example.com').firestore();
  const data = validCharacter('creatorUid', 'char_4');
  delete data.accentColor;
  await assertFails(setDoc(doc(db, 'characters', 'char_4'), data));
});

// 7. Enum validation: invalid role value is rejected.
test('7: create with invalid role enum is denied', async () => {
  const db = verified('creatorUid', 'creator@example.com').firestore();
  const data = { ...validCharacter('creatorUid', 'char_5'), role: 'Supervillain' };
  await assertFails(setDoc(doc(db, 'characters', 'char_5'), data));
});

// 8. Server timestamp enforcement: client-set createdAt (not request.time) is rejected.
test('8: create with client-forged createdAt is denied', async () => {
  const db = verified('creatorUid', 'creator@example.com').firestore();
  const data = { ...validCharacter('creatorUid', 'char_6'), createdAt: new Date('2020-01-01') };
  await assertFails(setDoc(doc(db, 'characters', 'char_6'), data));
});

// 9. Immutable owner: update cannot change ownerId.
test('9: update cannot reassign ownerId', async () => {
  await seed((db) => setDoc(doc(db, 'characters', 'char_7'), validCharacter('creatorUid', 'char_7')));
  const db = verified('creatorUid', 'creator@example.com').firestore();
  await assertFails(
    updateDoc(doc(db, 'characters', 'char_7'), { ownerId: 'creatorUid2', updatedAt: serverTimestamp() }),
  );
});

// 10. Append-only ledger: owner may create, but never update or delete.
test('10: credit ledger is append-only', async () => {
  const db = verified('creatorUid', 'creator@example.com').firestore();
  await assertSucceeds(setDoc(doc(db, 'creditLedger', 'led_1'), validLedgerEntry('creatorUid', 'led_1')));
  await assertFails(updateDoc(doc(db, 'creditLedger', 'led_1'), { credits: 0 }));
  await assertFails(deleteDoc(doc(db, 'creditLedger', 'led_1')));
});

// 11. Ledger owner spoofing: cannot bill another user.
test('11: cannot create ledger entry for another owner', async () => {
  const db = verified('creatorUid', 'creator@example.com').firestore();
  const data = { ...validLedgerEntry('creatorUid', 'led_2'), ownerId: 'victimUid' };
  await assertFails(setDoc(doc(db, 'creditLedger', 'led_2'), data));
});

// 12. Allowlist is admin-only: non-admin cannot write it; admin can.
test('12: only admin may manage the allowlist', async () => {
  const nonAdmin = verified('creatorUid', 'creator@example.com').firestore();
  await assertFails(
    setDoc(doc(nonAdmin, 'allowedUsers', 'victim@example.com'), {
      email: 'victim@example.com',
      displayName: 'V',
      role: 'creator',
      active: true,
      addedBy: 'creatorUid',
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    }),
  );

  const admin = verified('adminUid', ADMIN_EMAIL).firestore();
  await assertSucceeds(
    setDoc(doc(admin, 'allowedUsers', 'invitee@example.com'), {
      email: 'invitee@example.com',
      displayName: 'Invitee',
      role: 'creator',
      active: true,
      addedBy: 'adminUid',
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    }),
  );
});

// --- Async jobs collection (ARCHITECTURE §6): owner-watchable, server-only writes ---
const serverJob = (uid, id) => ({
  id,
  ownerId: uid,
  projectId: 'proj_1',
  type: 'frame',
  status: 'generating',
  result: null,
  error: null,
  createdAt: serverTimestamp(),
  updatedAt: serverTimestamp(),
});

// 13. Ownership isolation on job docs: the owner can watch their own job; a
//     different approved user cannot read it.
test('13: job docs are owner-readable, isolated across owners', async () => {
  await seed((db) => setDoc(doc(db, 'jobs', 'job_1'), serverJob('creatorUid', 'job_1')));

  const owner = verified('creatorUid', 'creator@example.com').firestore();
  await assertSucceeds(getDoc(doc(owner, 'jobs', 'job_1')));

  await seed(async (db) => {
    await setDoc(doc(db, 'allowedUsers', 'other@example.com'), {
      email: 'other@example.com',
      displayName: 'Other',
      role: 'creator',
      active: true,
      addedBy: 'adminUid',
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    });
  });
  const other = verified('otherUid', 'other@example.com').firestore();
  await assertFails(getDoc(doc(other, 'jobs', 'job_1')));
});

// 14. Jobs are server-written only: a client cannot create, update, or delete a
//     job doc (the Admin SDK, which bypasses rules, is the sole writer).
test('14: clients cannot write job docs (server-only)', async () => {
  await seed((db) => setDoc(doc(db, 'jobs', 'job_2'), serverJob('creatorUid', 'job_2')));
  const db = verified('creatorUid', 'creator@example.com').firestore();

  await assertFails(setDoc(doc(db, 'jobs', 'job_3'), serverJob('creatorUid', 'job_3')));
  await assertFails(updateDoc(doc(db, 'jobs', 'job_2'), { status: 'ready' }));
  await assertFails(deleteDoc(doc(db, 'jobs', 'job_2')));
});

// --- Rate-limit counters: server-internal, no client access at all ---
// The Gemini usage counters are written and read only by the Admin SDK (which
// bypasses rules). A client must not be able to read them (probing remaining
// quota) or write them (resetting a bucket to bypass the guard).
test('15: rate-limit counters are fully server-internal (no client read/write)', async () => {
  await seed((db) =>
    setDoc(doc(db, 'rateLimits', 'bucket_1'), {
      count: 3,
      scope: 'global|*|rpm',
      expiresAt: serverTimestamp(),
    }),
  );
  const db = verified('creatorUid', 'creator@example.com').firestore();

  await assertFails(getDoc(doc(db, 'rateLimits', 'bucket_1')));
  await assertFails(setDoc(doc(db, 'rateLimits', 'bucket_2'), { count: 0 }));
  await assertFails(updateDoc(doc(db, 'rateLimits', 'bucket_1'), { count: 0 }));
  await assertFails(deleteDoc(doc(db, 'rateLimits', 'bucket_1')));
});
