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
  getDocs,
  query,
  where,
  collection,
  setDoc,
  updateDoc,
  deleteDoc,
  deleteField,
  serverTimestamp,
  writeBatch,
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
  source: 'uploaded',
  styleDna: 'teal cloak, starry owl girl',
  lipSyncStyle: 'full_singing',
  accentColor: '#14b8a6',
  referenceImages: [],
  usedInProjects: 0,
  createdAt: serverTimestamp(),
  updatedAt: serverTimestamp(),
});

const validProject = (uid, id) => ({
  id,
  ownerId: uid,
  title: 'Twinkle',
  concept: 'bedtime',
  visualStyle: 'storybook',
  targetAge: '2-5',
  castCharacterIds: [],
  audio: null,
  deliverables: {
    generate16x9: true,
    generate9x16: true,
    shortsMode: 'reframe_highlights',
    resolution: '720p',
    upscaleTo1080pWithFfmpeg: true,
    burnSubtitles: true,
    enableChorusReuse: true,
  },
  approvedForGeneration: false,
  approvedAt: null,
  outputs: {},
  sceneCount: 0,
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

// 7b. A character carries no role: a valid doc has none, and a legacy doc that
// still has one can drop it on update.
test('7b: character without role is valid; legacy role can be removed', async () => {
  const db = verified('creatorUid', 'creator@example.com').firestore();
  await assertSucceeds(setDoc(doc(db, 'characters', 'char_nr'), validCharacter('creatorUid', 'char_nr')));
  await seed((adb) =>
    setDoc(doc(adb, 'characters', 'char_legacy'), { ...validCharacter('creatorUid', 'char_legacy'), role: 'Lead Singer' }),
  );
  await assertSucceeds(
    updateDoc(doc(db, 'characters', 'char_legacy'), { role: deleteField(), updatedAt: serverTimestamp() }),
  );
});

// 7b2. A variant (e.g. Mimi in her kitchen outfit) records the character it extends.
// The link is set at creation and is immutable afterwards.
test('7b2: character variant: parentCharacterId on create, immutable on update', async () => {
  const db = verified('creatorUid', 'creator@example.com').firestore();
  const variant = { ...validCharacter('creatorUid', 'char_v1'), parentCharacterId: 'char_1' };
  await assertSucceeds(setDoc(doc(db, 'characters', 'char_v1'), variant));
  await assertFails(
    setDoc(doc(db, 'characters', 'char_v2'), {
      ...validCharacter('creatorUid', 'char_v2'),
      parentCharacterId: 42,
    }),
  );
  await assertFails(
    setDoc(doc(db, 'characters', 'char_v3'), {
      ...validCharacter('creatorUid', 'char_v3'),
      parentCharacterId: 'x'.repeat(129),
    }),
  );
  await assertFails(
    updateDoc(doc(db, 'characters', 'char_v1'), { parentCharacterId: 'char_other', updatedAt: serverTimestamp() }),
  );
});

// 7b3. A group character lists its members (<= 5) at creation; immutable after.
test('7b3: group character: memberCharacterIds on create, immutable on update', async () => {
  const db = verified('creatorUid', 'creator@example.com').firestore();
  const group = { ...validCharacter('creatorUid', 'char_g1'), memberCharacterIds: ['char_1', 'char_2'] };
  await assertSucceeds(setDoc(doc(db, 'characters', 'char_g1'), group));
  await assertFails(
    setDoc(doc(db, 'characters', 'char_g2'), {
      ...validCharacter('creatorUid', 'char_g2'),
      memberCharacterIds: ['a', 'b', 'c', 'd', 'e', 'f'],
    }),
  );
  await assertFails(
    updateDoc(doc(db, 'characters', 'char_g1'), { memberCharacterIds: [], updatedAt: serverTimestamp() }),
  );
});

// 7c. Image gallery: main + angles, views parallel to URLs, max 5.
test('7c: character image gallery (main + back) validates views', async () => {
  const db = verified('creatorUid', 'creator@example.com').firestore();
  const ok = {
    ...validCharacter('creatorUid', 'char_g1'),
    referenceImages: ['https://img/main.png', 'https://img/back.png'],
    referenceImageViews: ['main', 'back'],
  };
  await assertSucceeds(setDoc(doc(db, 'characters', 'char_g1'), ok));
  await assertFails(
    setDoc(doc(db, 'characters', 'char_g2'), { ...ok, id: 'char_g2', referenceImageViews: ['main'] }),
  );
  await assertFails(
    setDoc(doc(db, 'characters', 'char_g3'), { ...ok, id: 'char_g3', referenceImageViews: ['main', 'top'] }),
  );
  await assertFails(
    setDoc(doc(db, 'characters', 'char_g4'), {
      ...ok,
      id: 'char_g4',
      referenceImages: ['a', 'b', 'c', 'd', 'e', 'f'],
      referenceImageViews: ['main', 'back', 'left', 'right', 'front', 'front'],
    }),
  );
});

// 7d. Per-project cast roles live on the project, enum-validated.
test('7d: project castRoles accepts valid roles, rejects invalid ones', async () => {
  const db = verified('creatorUid', 'creator@example.com').firestore();
  const base = validProject('creatorUid', 'proj_r1');
  await assertSucceeds(
    setDoc(doc(db, 'projects', 'proj_r1'), { ...base, castCharacterIds: ['char_a'], castRoles: { char_a: 'Lead Singer' } }),
  );
  await assertFails(
    setDoc(doc(db, 'projects', 'proj_r2'), {
      ...validProject('creatorUid', 'proj_r2'),
      castRoles: { char_a: 'Supervillain' },
    }),
  );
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

// Story flow: scenes may use lipSyncIntensity 'speaking' (spoken dialogue);
// unknown values are still rejected.
const validScene = (uid, projectId, id, lip) => ({
  id,
  projectId,
  ownerId: uid,
  index: 1,
  title: 'Moonrise',
  startSec: 0,
  endSec: 10,
  durationSec: 10,
  lyrics: 'Luna: "Good night, moon!"',
  sectionType: 'Intro',
  characterIds: ['char_1'],
  singingCharacterId: 'char_1',
  lipSyncIntensity: lip,
  visualPrompt: 'A meadow at dusk.',
  cameraMotion: 'slow push-in',
  isRecommendedShort: false,
  shortReason: '',
  includeInShort: false,
  reuseSourceSceneId: null,
  clip16x9Url: null,
  clip9x16Url: null,
  status16x9: 'pending',
  status9x16: 'pending',
  createdAt: serverTimestamp(),
  updatedAt: serverTimestamp(),
});

test('scene with lipSyncIntensity "speaking" is accepted; unknown value is denied', async () => {
  await seed((db) =>
    setDoc(doc(db, 'projects', 'proj_story1'), {
      ...validProject('creatorUid', 'proj_story1'),
      createdAt: new Date(),
      updatedAt: new Date(),
    }),
  );
  const db = verified('creatorUid', 'creator@example.com').firestore();
  const ok = validScene('creatorUid', 'proj_story1', 'scene_1', 'speaking');
  await assertSucceeds(setDoc(doc(db, 'projects', 'proj_story1', 'scenes', 'scene_1'), ok));
  const bad = validScene('creatorUid', 'proj_story1', 'scene_2', 'shouting');
  await assertFails(setDoc(doc(db, 'projects', 'proj_story1', 'scenes', 'scene_2'), bad));
});

// Voice-over doc: the creator edits only the `script`; audio url / status /
// duration are server-written, so a client can't forge generated audio.
test('voiceover doc: owner writes the script only; cannot forge audio fields; others denied', async () => {
  await seed(async (db) => {
    await setDoc(doc(db, 'projects', 'proj_vo1'), {
      ...validProject('creatorUid', 'proj_vo1'),
      createdAt: new Date(),
      updatedAt: new Date(),
    });
    // What the server (Admin SDK) leaves after a generation.
    await setDoc(doc(db, 'projects', 'proj_vo1', 'voiceovers', 'scene_9'), {
      ownerId: 'creatorUid',
      projectId: 'proj_vo1',
      sceneId: 'scene_9',
      script: 'Narrator: Hi',
      status: 'ready',
      url: 'https://x/v.mp3',
      durationSec: 4.2,
      text: 'Narrator: Hi',
      updatedAt: new Date(),
    });
  });
  const owner = verified('creatorUid', 'creator@example.com').firestore();
  const other = verified('intruderUid', 'intruder@example.com').firestore();
  const ref = (db, id) => doc(db, 'projects', 'proj_vo1', 'voiceovers', id);
  const mine = (id, extra = {}) => ({
    ownerId: 'creatorUid',
    projectId: 'proj_vo1',
    sceneId: id,
    script: 'Narrator: Hello\nMimi: Hi!',
    updatedAt: serverTimestamp(),
    ...extra,
  });

  await assertSucceeds(setDoc(ref(owner, 'scene_1'), mine('scene_1')));
  // Forged audio on create / oversize / wrong owner / wrong scene id are denied.
  await assertFails(setDoc(ref(owner, 'scene_2'), mine('scene_2', { url: 'https://evil/x.mp3' })));
  await assertFails(setDoc(ref(owner, 'scene_3'), mine('scene_3', { status: 'ready' })));
  await assertFails(setDoc(ref(owner, 'scene_4'), mine('scene_4', { script: 'x'.repeat(2001) })));
  await assertFails(setDoc(ref(owner, 'scene_5'), mine('scene_5', { ownerId: 'someoneElse' })));
  await assertFails(setDoc(ref(owner, 'scene_6'), mine('scene_7')));

  // Editing the script on a doc the server filled in is fine; touching audio is not.
  await assertSucceeds(
    updateDoc(ref(owner, 'scene_9'), { script: 'Narrator: Edited', updatedAt: serverTimestamp() }),
  );
  await assertFails(
    updateDoc(ref(owner, 'scene_9'), { url: 'https://evil/x.mp3', updatedAt: serverTimestamp() }),
  );
  await assertFails(updateDoc(ref(owner, 'scene_9'), { status: 'idle', updatedAt: serverTimestamp() }));

  // Another account can neither read nor write it.
  await assertFails(getDoc(ref(other, 'scene_9')));
  await assertFails(updateDoc(ref(other, 'scene_9'), { script: 'x', updatedAt: serverTimestamp() }));
  await assertFails(setDoc(ref(other, 'scene_8'), mine('scene_8')));

  // Owner can delete (rebuild / delete-scene actions).
  await assertSucceeds(deleteDoc(ref(owner, 'scene_9')));
});

// Background-music doc: the creator edits only the `prompt`; the audio url /
// status / duration are server-written, so a client can't forge generated audio.
test('music doc: owner writes the prompt only; cannot forge audio; others denied', async () => {
  await seed(async (db) => {
    await setDoc(doc(db, 'projects', 'proj_mu1'), {
      ...validProject('creatorUid', 'proj_mu1'),
      createdAt: new Date(),
      updatedAt: new Date(),
    });
    await setDoc(doc(db, 'projects', 'proj_mu2'), {
      ...validProject('creatorUid', 'proj_mu2'),
      createdAt: new Date(),
      updatedAt: new Date(),
    });
    // What the server (Admin SDK) leaves after a generation.
    await setDoc(doc(db, 'projects', 'proj_mu2', 'music', 'track'), {
      ownerId: 'creatorUid',
      projectId: 'proj_mu2',
      prompt: 'Upbeat ukulele',
      status: 'ready',
      url: 'https://x/m.mp3',
      durationSec: 30,
      text: 'Upbeat ukulele',
      updatedAt: new Date(),
    });
  });
  const owner = verified('creatorUid', 'creator@example.com').firestore();
  const other = verified('intruderUid', 'intruder@example.com').firestore();
  const ref = (db, project, id = 'track') => doc(db, 'projects', project, 'music', id);
  const mine = (project, extra = {}) => ({
    ownerId: 'creatorUid',
    projectId: project,
    prompt: 'Playful ukulele and light percussion',
    updatedAt: serverTimestamp(),
    ...extra,
  });

  await assertSucceeds(setDoc(ref(owner, 'proj_mu1'), mine('proj_mu1')));
  // Forged audio / oversize / wrong owner / a second doc id are all denied.
  await assertFails(setDoc(ref(owner, 'proj_mu1', 'other'), mine('proj_mu1')));
  await assertFails(updateDoc(ref(owner, 'proj_mu1'), { url: 'https://evil/x.mp3', updatedAt: serverTimestamp() }));
  await assertFails(setDoc(ref(owner, 'proj_mu2'), mine('proj_mu2', { status: 'ready' })));
  await assertFails(setDoc(ref(owner, 'proj_mu2'), mine('proj_mu2', { prompt: 'x'.repeat(1001) })));
  await assertFails(setDoc(ref(owner, 'proj_mu2'), mine('proj_mu2', { ownerId: 'someoneElse' })));

  // Editing the prompt on a doc the server filled in is fine; touching audio is not.
  await assertSucceeds(updateDoc(ref(owner, 'proj_mu2'), { prompt: 'Edited', updatedAt: serverTimestamp() }));
  await assertFails(updateDoc(ref(owner, 'proj_mu2'), { url: 'https://evil/x.mp3', updatedAt: serverTimestamp() }));
  await assertFails(updateDoc(ref(owner, 'proj_mu2'), { status: 'idle', updatedAt: serverTimestamp() }));

  // Another account can neither read nor write it.
  await assertFails(getDoc(ref(other, 'proj_mu2')));
  await assertFails(updateDoc(ref(other, 'proj_mu2'), { prompt: 'x', updatedAt: serverTimestamp() }));
  await assertFails(setDoc(ref(other, 'proj_mu1'), mine('proj_mu1', { ownerId: 'intruderUid' })));

  // Owner can delete (rebuild / delete-all actions).
  await assertSucceeds(deleteDoc(ref(owner, 'proj_mu2')));
});

test('project accepts a voiceCast map; a non-map or oversize one is denied', async () => {
  const db = verified('creatorUid', 'creator@example.com').firestore();
  const base = validProject('creatorUid', 'proj_vc1');
  await assertSucceeds(
    setDoc(doc(db, 'projects', 'proj_vc1'), {
      ...base,
      voiceCast: { Narrator: 'Kore', Mimi: 'Puck' },
    }),
  );
  await assertFails(
    setDoc(doc(db, 'projects', 'proj_vc2'), {
      ...validProject('creatorUid', 'proj_vc2'),
      voiceCast: 'Kore',
    }),
  );
  const many = Object.fromEntries(Array.from({ length: 21 }, (_, i) => [`S${i}`, 'Kore']));
  await assertFails(
    setDoc(doc(db, 'projects', 'proj_vc3'), {
      ...validProject('creatorUid', 'proj_vc3'),
      voiceCast: many,
    }),
  );
  // An update that only changes voiceCast is allowed for the owner.
  await assertSucceeds(
    updateDoc(doc(db, 'projects', 'proj_vc1'), {
      voiceCast: { Narrator: 'Fenrir' },
      updatedAt: serverTimestamp(),
    }),
  );
});

test('project accepts a valid projectType and rejects an unknown one', async () => {
  const db = verified('creatorUid', 'creator@example.com').firestore();
  const ok = { ...validProject('creatorUid', 'proj_t1'), projectType: 'short_story' };
  await assertSucceeds(setDoc(doc(db, 'projects', 'proj_t1'), ok));
  for (const [i, t] of ['rhyme_short', 'story_short'].entries()) {
    const shorts = { ...validProject('creatorUid', `proj_ts${i}`), projectType: t };
    await assertSucceeds(setDoc(doc(db, 'projects', `proj_ts${i}`), shorts));
  }
  const bad = { ...validProject('creatorUid', 'proj_t2'), projectType: 'epic_saga' };
  await assertFails(setDoc(doc(db, 'projects', 'proj_t2'), bad));
});

test('project accepts a valid narrationMode and rejects an unknown one; owner can change it', async () => {
  const db = verified('creatorUid', 'creator@example.com').firestore();
  for (const [i, m] of ['narrator_only', 'characters_speak', 'mixed', 'music_only'].entries()) {
    const ok = { ...validProject('creatorUid', `proj_nm${i}`), projectType: 'short_story', narrationMode: m };
    await assertSucceeds(setDoc(doc(db, 'projects', `proj_nm${i}`), ok));
  }
  const bad = { ...validProject('creatorUid', 'proj_nm_bad'), narrationMode: 'shouting' };
  await assertFails(setDoc(doc(db, 'projects', 'proj_nm_bad'), bad));
  const ref = doc(db, 'projects', 'proj_nm0');
  await assertSucceeds(updateDoc(ref, { narrationMode: 'music_only', updatedAt: serverTimestamp() }));
  await assertFails(updateDoc(ref, { narrationMode: 'nope', updatedAt: serverTimestamp() }));
});

// YouTube publishing: the publish record is read-only for the creator (server-written),
// and the linked channel's refresh token (/youtubeAccounts) is unreadable from any client.
test('youtube: publish record is owner-read-only; the account token is never client-readable', async () => {
  await seed(async (db) => {
    await setDoc(doc(db, 'projects', 'proj_yt'), {
      ...validProject('creatorUid', 'proj_yt'),
      createdAt: new Date(),
      updatedAt: new Date(),
    });
    await setDoc(doc(db, 'projects', 'proj_yt', 'publishing', 'youtube'), {
      ownerId: 'creatorUid',
      videoId: 'abc',
      url: 'https://youtu.be/abc',
      privacyStatus: 'private',
    });
    await setDoc(doc(db, 'youtubeAccounts', 'creatorUid'), { refreshToken: 'secret', connectedAt: 1 });
  });
  const owner = verified('creatorUid', 'creator@example.com').firestore();
  const other = verified('intruderUid', 'intruder@example.com').firestore();
  const rec = (db) => doc(db, 'projects', 'proj_yt', 'publishing', 'youtube');

  await assertSucceeds(getDoc(rec(owner)));
  await assertFails(getDoc(rec(other)));
  // No client can forge, change or delete a publication.
  await assertFails(setDoc(rec(owner), { ownerId: 'creatorUid', videoId: 'forged' }));
  await assertFails(updateDoc(rec(owner), { videoId: 'forged' }));
  await assertFails(deleteDoc(rec(owner)));
  await assertFails(setDoc(doc(owner, 'projects', 'proj_yt', 'publishing', 'other'), { ownerId: 'creatorUid' }));
  // The refresh token: not even its owner can read or write it from a client.
  await assertFails(getDoc(doc(owner, 'youtubeAccounts', 'creatorUid')));
  await assertFails(setDoc(doc(owner, 'youtubeAccounts', 'creatorUid'), { refreshToken: 'mine' }));
  await assertFails(getDoc(doc(other, 'youtubeAccounts', 'creatorUid')));
});

// Cast: adding vault characters to a project (castCharacterIds + castRoles) is
// a normal owner update and must pass — mirrors the app's ProjectDto.toUpdateMap.
test('owner can add characters + roles to a created project (app update shape)', async () => {
  const db = verified('creatorUid', 'creator@example.com').firestore();
  const created = {
    ...validProject('creatorUid', 'proj_cast1'),
    projectType: 'short_story',
    productionFlow: 'story_voiceover',
    deliverables: {
      generate16x9: true,
      generate9x16: true,
      shortsMode: 'reframe_highlights',
      resolution: '1080p',
      upscaleTo1080pWithFfmpeg: true,
      burnSubtitles: true,
      enableChorusReuse: true,
      imageModel: 'gemini-3.1-flash-lite-image',
      imageSize: '1K',
      videoModel: 'gemini-omni-1.2-flash',
    },
  };
  await assertSucceeds(setDoc(doc(db, 'projects', 'proj_cast1'), created));
  await assertSucceeds(
    updateDoc(doc(db, 'projects', 'proj_cast1'), {
      title: created.title,
      concept: created.concept,
      visualStyle: created.visualStyle,
      targetAge: created.targetAge,
      castCharacterIds: ['char_a1', 'char_b2'],
      castRoles: { char_a1: 'Lead Character' },
      audio: null,
      deliverables: created.deliverables,
      approvedForGeneration: false,
      approvedAt: null,
      outputs: {},
      sceneCount: 0,
      projectType: 'short_story',
      productionFlow: 'story_voiceover',
      updatedAt: serverTimestamp(),
    }),
  );
});

// Project-only characters: created with a projectId, promoted to the Global
// Vault by clearing it. Both are plain owner writes and must pass.
test('owner can create a project-only character and promote it to global', async () => {
  const db = verified('creatorUid', 'creator@example.com').firestore();
  await assertSucceeds(
    setDoc(doc(db, 'characters', 'char_proj1'), {
      ...validCharacter('creatorUid', 'char_proj1'),
      projectId: 'proj_cast1',
    }),
  );
  await assertSucceeds(
    updateDoc(doc(db, 'characters', 'char_proj1'), {
      projectId: null,
      role: deleteField(),
      name: 'Luna',
      styleDna: 'teal cloak, starry owl girl',
      lipSyncStyle: 'full_singing',
      accentColor: '#14b8a6',
      referenceImages: [],
      referenceImageViews: [],
      usedInProjects: 0,
      updatedAt: serverTimestamp(),
    }),
  );
});

// Scenes timeline: the client must query `scenes` constrained to its own
// ownerId (rules check resource.data.ownerId). An unconstrained list is denied
// even for the owner — that was the "You do not have access to these scenes" bug.
test('scenes list requires an ownerId-constrained query; others are denied', async () => {
  await seed(async (db) => {
    await setDoc(doc(db, 'projects', 'proj_list1'), {
      ...validProject('creatorUid', 'proj_list1'),
      createdAt: new Date(),
      updatedAt: new Date(),
    });
    await setDoc(doc(db, 'projects', 'proj_list1', 'scenes', 'scene_1'), {
      ...validScene('creatorUid', 'proj_list1', 'scene_1', 'speaking'),
      createdAt: new Date(),
      updatedAt: new Date(),
    });
  });
  const owner = verified('creatorUid', 'creator@example.com').firestore();
  const scenes = (db) => collection(db, 'projects', 'proj_list1', 'scenes');
  await assertSucceeds(getDocs(query(scenes(owner), where('ownerId', '==', 'creatorUid'))));
  await assertFails(getDocs(scenes(owner)));
  const other = verified('intruderUid', 'intruder@example.com').firestore();
  await assertFails(getDocs(query(scenes(other), where('ownerId', '==', 'intruderUid'))));
  await assertFails(getDocs(query(scenes(other), where('ownerId', '==', 'creatorUid'))));
});

// --- Tags + locations -------------------------------------------------------
const validLocation = (uid, id) => ({
  id,
  ownerId: uid,
  name: 'Living Room',
  tag: '@LivingRoom',
  description: 'cozy, sunlit',
  referenceImages: [],
  createdAt: serverTimestamp(),
  updatedAt: serverTimestamp(),
});

test('character tag must look like @Name; legacy docs without a tag still work', async () => {
  const db = verified('creatorUid', 'creator@example.com').firestore();
  await assertSucceeds(setDoc(doc(db, 'characters', 'char_t1'), { ...validCharacter('creatorUid', 'char_t1'), tag: '@Mimi' }));
  await assertFails(setDoc(doc(db, 'characters', 'char_t2'), { ...validCharacter('creatorUid', 'char_t2'), tag: 'Mimi' }));
  await assertFails(setDoc(doc(db, 'characters', 'char_t3'), { ...validCharacter('creatorUid', 'char_t3'), tag: '@bad tag' }));
  await assertSucceeds(setDoc(doc(db, 'characters', 'char_t4'), validCharacter('creatorUid', 'char_t4')));
});

test('owner can create a global + project location; others cannot read or write it', async () => {
  const db = verified('creatorUid', 'creator@example.com').firestore();
  await assertSucceeds(setDoc(doc(db, 'locations', 'loc_1'), validLocation('creatorUid', 'loc_1')));
  await assertSucceeds(setDoc(doc(db, 'locations', 'loc_2'), { ...validLocation('creatorUid', 'loc_2'), projectId: 'proj_1', tag: '@Lawn' }));
  await assertFails(setDoc(doc(db, 'locations', 'loc_3'), { ...validLocation('creatorUid', 'loc_3'), tag: 'Lawn' }));
  await assertFails(setDoc(doc(db, 'locations', 'loc_4'), validLocation('someoneElse', 'loc_4')));
  await seed((sdb) => setDoc(doc(sdb, 'locations', 'loc_seed'), validLocation('someoneElse', 'loc_seed')));
  await assertFails(getDoc(doc(db, 'locations', 'loc_seed')));
});

test('location can be promoted to global but ownerId is immutable', async () => {
  const db = verified('creatorUid', 'creator@example.com').firestore();
  await assertSucceeds(setDoc(doc(db, 'locations', 'loc_p'), { ...validLocation('creatorUid', 'loc_p'), projectId: 'proj_1' }));
  await assertSucceeds(updateDoc(doc(db, 'locations', 'loc_p'), { projectId: null, updatedAt: serverTimestamp() }));
  await assertFails(updateDoc(doc(db, 'locations', 'loc_p'), { ownerId: 'other', updatedAt: serverTimestamp() }));
});

test('scene locationTag: valid @tag and null accepted; malformed denied; settable on update', async () => {
  await seed((db) =>
    setDoc(doc(db, 'projects', 'proj_loc1'), {
      ...validProject('creatorUid', 'proj_loc1'),
      createdAt: new Date(),
      updatedAt: new Date(),
    }),
  );
  const db = verified('creatorUid', 'creator@example.com').firestore();
  const scene = (id, extra) => ({ ...validScene('creatorUid', 'proj_loc1', id, 'speaking'), ...extra });
  const ref = (id) => doc(db, 'projects', 'proj_loc1', 'scenes', id);
  await assertSucceeds(setDoc(ref('s_ok'), scene('s_ok', { locationTag: '@LivingRoom' })));
  await assertSucceeds(setDoc(ref('s_null'), scene('s_null', { locationTag: null })));
  await assertSucceeds(setDoc(ref('s_none'), scene('s_none', {})));
  await assertFails(setDoc(ref('s_bad'), scene('s_bad', { locationTag: 'LivingRoom' })));
  await assertFails(setDoc(ref('s_bad2'), scene('s_bad2', { locationTag: 42 })));
  await assertSucceeds(updateDoc(ref('s_none'), { locationTag: '@Lawn', updatedAt: serverTimestamp() }));
});

test('scene update persisting a generated draft frame is allowed', async () => {
  await seed((db) =>
    setDoc(doc(db, 'projects', 'proj_df'), {
      ...validProject('creatorUid', 'proj_df'),
      createdAt: new Date(),
      updatedAt: new Date(),
    }),
  );
  const db = verified('creatorUid', 'creator@example.com').firestore();
  const ref = doc(db, 'projects', 'proj_df', 'scenes', 'scene_1');
  await assertSucceeds(
    setDoc(ref, {
      ...validScene('creatorUid', 'proj_df', 'scene_1', 'action_response'),
      ideationNotes: '',
      locationTag: '@LivingRoom',
      extendPreviousScene: false,
      draftFrameUrl: null,
      draftFrameStatus: 'idle',
      finalFrameUrl: null,
      finalFrameStatus: 'idle',
      finalFrameSize: null,
      repromptHistoryCount: 0,
      sceneApproved: false,
      videoInteractionId16x9: null,
      videoInteractionId9x16: null,
    }),
  );
  await assertSucceeds(
    updateDoc(ref, {
      draftFrameUrl: 'https://storage.googleapis.com/b/characters/draft_frame_1_abc.png',
      draftFrameStatus: 'ready',
      updatedAt: serverTimestamp(),
    }),
  );
});

test('scene update with every optional field present stays within the rules budget', async () => {
  await seed((db) =>
    setDoc(doc(db, 'projects', 'proj_max'), {
      ...validProject('creatorUid', 'proj_max'),
      createdAt: new Date(),
      updatedAt: new Date(),
    }),
  );
  const db = verified('creatorUid', 'creator@example.com').firestore();
  const ref = doc(db, 'projects', 'proj_max', 'scenes', 'scene_1');
  const full = {
    ...validScene('creatorUid', 'proj_max', 'scene_1', 'action_response'),
    ideationNotes: 'n',
    animationPrompt: '0–8s: Mimi waves.',
    locationTag: '@LivingRoom',
    extendPreviousScene: false,
    draftFrameUrl: 'https://x/y.png',
    draftFrameStatus: 'ready',
    draftFrameModel: 'm',
    finalFrameUrl: 'https://x/z.png',
    finalFrameStatus: 'ready',
    finalFrameModel: 'm',
    finalFrameSize: '1K',
    repromptHistoryCount: 2,
    videoInteractionId16x9: 'v1',
    videoInteractionId9x16: 'v2',
    sceneApproved: true,
    clip16x9Url: 'https://x/c.mp4',
    clip9x16Url: 'https://x/d.mp4',
    status16x9: 'ready',
    status9x16: 'ready',
    errorMessage: 'e',
  };
  await assertSucceeds(setDoc(ref, full));
  const { createdAt, ...rest } = full;
  await assertSucceeds(updateDoc(ref, { ...rest, title: 'Renamed', updatedAt: serverTimestamp() }));
  // immutable fields stay immutable
  await assertFails(updateDoc(ref, { ownerId: 'someoneElse', updatedAt: serverTimestamp() }));
  await assertFails(updateDoc(ref, { projectId: 'other', updatedAt: serverTimestamp() }));
  await assertFails(updateDoc(ref, { bogusField: 1, updatedAt: serverTimestamp() }));
});

// Direct / Rebuild replace the WHOLE timeline in one atomic batch. A write over an
// existing scene id is judged as an UPDATE (even after a delete in the same
// batch) and may not change `createdAt`, so the client updates scenes that
// exist, creates new ones and deletes leftovers — this must stay allowed.
test('replacing a full scene timeline in one batch: update in place + create + delete', async () => {
  const N = 8;
  const full = (id, i) => ({
    ...validScene('creatorUid', 'proj_rep', id, 'speaking'),
    index: i + 1,
    ideationNotes: 'Audio: soft. Mood: playful',
    locationTag: '@LivingRoom',
    characterIds: ['c1', 'c2', 'c3', 'c4', 'c5', 'c6'],
    draftFrameUrl: 'https://x/y.png',
    draftFrameStatus: 'ready',
    finalFrameUrl: 'https://x/z.png',
    finalFrameStatus: 'ready',
    clip16x9Url: 'https://x/c.mp4',
    status16x9: 'ready',
    sceneApproved: true,
  });
  await seed(async (db) => {
    await setDoc(doc(db, 'projects', 'proj_rep'), {
      ...validProject('creatorUid', 'proj_rep'),
      createdAt: new Date(),
      updatedAt: new Date(),
    });
    for (let i = 0; i < N; i++) {
      await setDoc(doc(db, 'projects', 'proj_rep', 'scenes', `scene_${i + 1}`), {
        ...full(`scene_${i + 1}`, i),
        createdAt: new Date(),
        updatedAt: new Date(),
      });
    }
  });
  const db = verified('creatorUid', 'creator@example.com').firestore();
  const col = collection(db, 'projects', 'proj_rep', 'scenes');

  // Same ids, delete + re-create: denied (this is the bug the client avoids).
  const bad = writeBatch(db);
  bad.delete(doc(col, 'scene_1'));
  bad.set(doc(col, 'scene_1'), full('scene_1', 0));
  await assertFails(bad.commit());

  // Update existing in place, create a new one, delete the one that is gone.
  const batch = writeBatch(db);
  for (let i = 0; i < N - 1; i++) {
    const { createdAt, id, ownerId, projectId, ...rest } = full(`scene_${i + 1}`, i);
    batch.update(doc(col, `scene_${i + 1}`), { ...rest, title: 'Directed', updatedAt: serverTimestamp() });
  }
  batch.set(doc(col, 'scene_new'), full('scene_new', N));
  batch.delete(doc(col, `scene_${N}`));
  await assertSucceeds(batch.commit());
});

// Required scene keys stay required (enforced by direct field access + hasAll).
test('a scene missing any required field is denied', async () => {
  await seed((db) =>
    setDoc(doc(db, 'projects', 'proj_req'), {
      ...validProject('creatorUid', 'proj_req'),
      createdAt: new Date(),
      updatedAt: new Date(),
    }),
  );
  const db = verified('creatorUid', 'creator@example.com').firestore();
  const base = validScene('creatorUid', 'proj_req', 'scene_1', 'speaking');
  await assertSucceeds(setDoc(doc(db, 'projects', 'proj_req', 'scenes', 'scene_1'), base));
  const required = [
    'id', 'projectId', 'ownerId', 'index', 'title', 'startSec', 'endSec', 'durationSec',
    'lyrics', 'sectionType', 'characterIds', 'singingCharacterId', 'lipSyncIntensity',
    'visualPrompt', 'cameraMotion', 'isRecommendedShort', 'shortReason', 'includeInShort',
    'reuseSourceSceneId', 'clip16x9Url', 'clip9x16Url', 'status16x9', 'status9x16',
    'createdAt', 'updatedAt',
  ];
  for (const key of required) {
    const { [key]: _omitted, ...rest } = { ...base, id: `scene_no_${key}` };
    const data = key === 'id' ? rest : { ...rest, id: `scene_no_${key}` };
    await assertFails(setDoc(doc(db, 'projects', 'proj_req', 'scenes', `scene_no_${key}`), data));
  }
});
