/**
 * Adversarial storage.rules tests.
 *
 * Codifies the Storage half of the security model: default-deny, ownership
 * isolation for client audio uploads (audio/{uid}/**), and basic upload hygiene
 * (audio/* MIME type + size cap). Generated media is written by Cloud Functions
 * via the Admin SDK (bypasses rules) and served by public URL, so it is not
 * covered here. The invite-only allowlist is enforced in firestore.rules
 * (Storage rules cannot read Firestore).
 *
 * Run:  firebase emulators:exec --only storage "npm --prefix infra/firebase/test test"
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
  ref,
  uploadBytes,
  getBytes,
  deleteObject,
} from 'firebase/storage';

const here = dirname(fileURLToPath(import.meta.url));
const RULES = readFileSync(join(here, '..', 'storage.rules'), 'utf8');

const BYTES = new Uint8Array([0x49, 0x44, 0x33]); // "ID3"
const AUDIO = { contentType: 'audio/mpeg' };

let env;

const owner = (uid) => env.authenticatedContext(uid).storage();
const ownPath = (uid) => `audio/${uid}/proj_1/song.mp3`;

async function seedObject(path, metadata = AUDIO) {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await uploadBytes(ref(ctx.storage(), path), BYTES, metadata);
  });
}

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-tonecraft',
    storage: { rules: RULES },
  });
});

after(async () => {
  if (env) await env.cleanup();
});

test.beforeEach(async () => {
  await env.clearStorage();
});

// 1. Default-deny: unauthenticated upload is denied.
test('1: unauthenticated upload is denied', async () => {
  const s = env.unauthenticatedContext().storage();
  await assertFails(uploadBytes(ref(s, ownPath('creatorUid')), BYTES, AUDIO));
});

// 2. Default-deny: unauthenticated read is denied.
test('2: unauthenticated read is denied', async () => {
  await seedObject(ownPath('creatorUid'));
  const s = env.unauthenticatedContext().storage();
  await assertFails(getBytes(ref(s, ownPath('creatorUid'))));
});

// 3. Owner can upload audio into their own namespace.
test('3: owner can upload own audio', async () => {
  const s = owner('creatorUid');
  await assertSucceeds(uploadBytes(ref(s, ownPath('creatorUid')), BYTES, AUDIO));
});

// 4. Owner can read their own audio.
test('4: owner can read own audio', async () => {
  await seedObject(ownPath('creatorUid'));
  const s = owner('creatorUid');
  await assertSucceeds(getBytes(ref(s, ownPath('creatorUid'))));
});

// 5. Ownership isolation: cannot upload into another owner's namespace.
test('5: cannot upload into another owners namespace', async () => {
  const s = owner('intruderUid');
  await assertFails(uploadBytes(ref(s, ownPath('creatorUid')), BYTES, AUDIO));
});

// 6. Ownership isolation: cannot read another owner's audio.
test('6: cannot read another owners audio', async () => {
  await seedObject(ownPath('creatorUid'));
  const s = owner('intruderUid');
  await assertFails(getBytes(ref(s, ownPath('creatorUid'))));
});

// 7. Upload hygiene: a non-audio content type is rejected.
test('7: non-audio content type is rejected', async () => {
  const s = owner('creatorUid');
  await assertFails(
    uploadBytes(ref(s, ownPath('creatorUid')), BYTES, {
      contentType: 'application/x-msdownload',
    }),
  );
});

// 8. Default-deny: a path outside audio/ is denied even for the owner.
test('8: non-audio path is denied', async () => {
  const s = owner('creatorUid');
  await assertFails(
    uploadBytes(ref(s, `uploads/creatorUid/evil.sh`), BYTES, AUDIO),
  );
});

// 9. Owner can delete their own audio.
test('9: owner can delete own audio', async () => {
  await seedObject(ownPath('creatorUid'));
  const s = owner('creatorUid');
  await assertSucceeds(deleteObject(ref(s, ownPath('creatorUid'))));
});

// 10. Ownership isolation: cannot delete another owner's audio.
test('10: cannot delete another owners audio', async () => {
  await seedObject(ownPath('creatorUid'));
  const s = owner('intruderUid');
  await assertFails(deleteObject(ref(s, ownPath('creatorUid'))));
});
