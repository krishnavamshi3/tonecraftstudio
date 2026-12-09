import {
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  limit,
  query,
  serverTimestamp,
  setDoc,
  Timestamp,
  updateDoc,
  where,
  writeBatch,
} from 'firebase/firestore';
import type { User } from 'firebase/auth';
import { db, handleFirestoreError, OperationType } from './firebase';
import type {
  AllowedUserEntry,
  AudioAsset,
  CharacterProfile,
  CreditLedgerEntry,
  OutputDeliverables,
  ScenePlan,
  StudioProject,
} from '../types';

export const ADMIN_EMAIL = 'vamshidude77@gmail.com';
const ID_PATTERN = /^[a-zA-Z0-9_-]+$/;
const EMAIL_PATTERN = /^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$/;

export function normalizeEmail(raw: string | null | undefined): string {
  return String(raw || '').trim().toLowerCase();
}

export function isStudioAdmin(email: string | null | undefined): boolean {
  return normalizeEmail(email) === ADMIN_EMAIL;
}

function sanitizeDocId(raw: string, prefix: string): string {
  const cleaned = raw.replace(/[^a-zA-Z0-9_-]/g, '').slice(0, 128);
  if (cleaned && ID_PATTERN.test(cleaned)) return cleaned;
  return `${prefix}_${Date.now().toString(36)}`;
}

function clampStr(val: unknown, maxLen: number, fallback = ''): string {
  const s = typeof val === 'string' ? val : fallback;
  return s.slice(0, maxLen);
}

function toIsoString(ts: unknown): string {
  if (ts instanceof Timestamp) return ts.toDate().toISOString();
  if (typeof ts === 'string' && ts) return ts;
  return new Date().toISOString();
}

function normalizeAudioForFirestore(audio: AudioAsset | null): Record<string, unknown> | null {
  if (!audio) return null;
  return {
    id: clampStr(audio.id, 128, 'aud_1'),
    filename: clampStr(audio.filename, 255, 'audio.wav'),
    originalName: clampStr(audio.originalName, 255, 'audio.wav'),
    url: clampStr(audio.url, 500, ''),
    durationSec: Math.max(0, Math.min(7200, Number(audio.durationSec) || 0)),
    sampleRate: Number(audio.sampleRate) || 44100,
    channels: Number(audio.channels) || 2,
    mimeType: clampStr(audio.mimeType, 100, 'audio/mpeg'),
    isSample: Boolean(audio.isSample),
  };
}

function normalizeDeliverablesForFirestore(d: OutputDeliverables): OutputDeliverables {
  return {
    generate16x9: Boolean(d.generate16x9),
    generate9x16: Boolean(d.generate9x16),
    shortsMode:
      d.shortsMode === 'native_highlights' || d.shortsMode === 'native_full'
        ? d.shortsMode
        : 'reframe_highlights',
    resolution: d.resolution === '1080p' ? '1080p' : '720p',
    upscaleTo1080pWithFfmpeg: Boolean(d.upscaleTo1080pWithFfmpeg),
    burnSubtitles: Boolean(d.burnSubtitles),
    enableChorusReuse: Boolean(d.enableChorusReuse),
  };
}

function normalizeOutputsForFirestore(outputs: StudioProject['outputs']): Record<string, unknown> {
  const clean: Record<string, unknown> = {};
  if (outputs?.long16x9 !== undefined) {
    clean.long16x9 = outputs.long16x9 || null;
  }
  if (outputs?.short9x16 !== undefined) {
    clean.short9x16 = outputs.short9x16 || null;
  }
  return clean;
}

// --- Private Invite-Only Access Control & Admin Allowlist ---

export async function checkUserAccessInFirestore(
  user: User
): Promise<{ allowed: boolean; isAdmin: boolean; role: 'admin' | 'creator' | 'viewer' | null }> {
  const email = normalizeEmail(user.email);
  if (!email || !user.emailVerified) {
    return { allowed: false, isAdmin: false, role: null };
  }
  if (isStudioAdmin(email)) {
    return { allowed: true, isAdmin: true, role: 'admin' };
  }
  if (!EMAIL_PATTERN.test(email)) {
    return { allowed: false, isAdmin: false, role: null };
  }

  const path = `allowedUsers/${email}`;
  try {
    const snap = await getDoc(doc(db, 'allowedUsers', email));
    if (!snap.exists()) {
      return { allowed: false, isAdmin: false, role: null };
    }
    const data = snap.data();
    if (data.active !== true) {
      return { allowed: false, isAdmin: false, role: null };
    }
    return {
      allowed: true,
      isAdmin: false,
      role: data.role === 'viewer' ? 'viewer' : 'creator',
    };
  } catch (error) {
    // Permission denied means user is not on the allowlist
    console.warn(`Access check denied for ${path}:`, error);
    return { allowed: false, isAdmin: false, role: null };
  }
}

export async function fetchAllowedUsers(): Promise<AllowedUserEntry[]> {
  const path = 'allowedUsers';
  try {
    const snap = await getDocs(query(collection(db, path), limit(200)));
    const items = snap.docs.map((d) => {
      const data = d.data();
      return {
        email: String(data.email || d.id),
        displayName: String(data.displayName || ''),
        role: data.role === 'viewer' ? 'viewer' : 'creator',
        active: Boolean(data.active),
        addedBy: String(data.addedBy || ''),
        createdAt: toIsoString(data.createdAt),
        updatedAt: toIsoString(data.updatedAt),
      } satisfies AllowedUserEntry;
    });
    items.sort((a, b) => (a.createdAt < b.createdAt ? 1 : -1));
    return items;
  } catch (error) {
    handleFirestoreError(error, OperationType.LIST, path);
  }
}

export async function upsertAllowedUserInFirestore(
  adminUid: string,
  entry: { email: string; displayName: string; role: 'creator' | 'viewer'; active: boolean }
): Promise<void> {
  const email = normalizeEmail(entry.email);
  if (!EMAIL_PATTERN.test(email)) {
    throw new Error('Enter a valid Google email address (e.g. name@gmail.com).');
  }
  const path = `allowedUsers/${email}`;
  const ref = doc(db, 'allowedUsers', email);
  try {
    const snap = await getDoc(ref);
    if (snap.exists()) {
      await updateDoc(ref, {
        displayName: clampStr(entry.displayName, 120),
        role: entry.role === 'viewer' ? 'viewer' : 'creator',
        active: Boolean(entry.active),
        updatedAt: serverTimestamp(),
      });
    } else {
      await setDoc(ref, {
        email,
        displayName: clampStr(entry.displayName, 120),
        role: entry.role === 'viewer' ? 'viewer' : 'creator',
        active: Boolean(entry.active),
        addedBy: adminUid,
        createdAt: serverTimestamp(),
        updatedAt: serverTimestamp(),
      });
    }
  } catch (error) {
    handleFirestoreError(error, OperationType.WRITE, path);
  }
}

export async function removeAllowedUserInFirestore(rawEmail: string): Promise<void> {
  const email = normalizeEmail(rawEmail);
  if (!EMAIL_PATTERN.test(email)) return;
  const path = `allowedUsers/${email}`;
  try {
    const ref = doc(db, 'allowedUsers', email);
    const snap = await getDoc(ref);
    if (!snap.exists()) return;
    await deleteDoc(ref);
  } catch (error) {
    handleFirestoreError(error, OperationType.DELETE, path);
  }
}

// --- Characters (Global Vault & Project-Specific) ---

export async function fetchUserCharacters(uid: string): Promise<CharacterProfile[]> {
  const path = 'characters';
  try {
    const q = query(collection(db, path), where('ownerId', '==', uid), limit(150));
    const snap = await getDocs(q);
    const items = snap.docs.map((d) => {
      const data = d.data();
      return {
        id: d.id,
        projectId: typeof data.projectId === 'string' && data.projectId ? data.projectId : null,
        name: String(data.name || 'Character'),
        role: (data.role || 'Co-Star') as CharacterProfile['role'],
        source: (data.source || 'uploaded') as CharacterProfile['source'],
        styleDna: String(data.styleDna || ''),
        lipSyncStyle: String(data.lipSyncStyle || ''),
        accentColor: String(data.accentColor || '#2563EB'),
        referenceImages: Array.isArray(data.referenceImages)
          ? (data.referenceImages as string[]).slice(0, 4)
          : [],
        usedInProjects: Number(data.usedInProjects) || 0,
        createdAt: toIsoString(data.createdAt),
      } satisfies CharacterProfile;
    });
    items.sort((a, b) => (a.createdAt < b.createdAt ? 1 : -1));
    return items;
  } catch (error) {
    handleFirestoreError(error, OperationType.LIST, path);
  }
}

export async function upsertCharacterInFirestore(
  uid: string,
  character: CharacterProfile
): Promise<void> {
  const id = sanitizeDocId(character.id, 'char');
  const path = `characters/${id}`;
  const ref = doc(db, 'characters', id);

  const mutableFields = {
    projectId: character.projectId ? clampStr(character.projectId, 128) : null,
    name: clampStr(character.name, 120, 'Unnamed Character') || 'Unnamed Character',
    role: character.role,
    styleDna: clampStr(character.styleDna, 2000),
    lipSyncStyle: clampStr(character.lipSyncStyle, 600),
    accentColor: clampStr(character.accentColor, 24, '#2563EB'),
    referenceImages: (character.referenceImages || [])
      .filter((u) => typeof u === 'string' && u.length > 0 && u.length <= 500)
      .slice(0, 4),
    usedInProjects: Math.max(0, Math.min(10000, Number(character.usedInProjects) || 0)),
    updatedAt: serverTimestamp(),
  };

  try {
    const snap = await getDoc(ref);
    if (snap.exists()) {
      await updateDoc(ref, mutableFields);
    } else {
      await setDoc(ref, {
        id,
        ownerId: uid,
        source: character.source || 'uploaded',
        ...mutableFields,
        createdAt: serverTimestamp(),
      });
    }
  } catch (error) {
    handleFirestoreError(error, OperationType.WRITE, path);
  }
}

export async function deleteCharacterInFirestore(characterId: string): Promise<void> {
  const id = sanitizeDocId(characterId, 'char');
  const path = `characters/${id}`;
  try {
    const ref = doc(db, 'characters', id);
    const snap = await getDoc(ref);
    // Local-only starter characters may not exist in Firestore yet — skip delete cleanly
    if (!snap.exists()) return;
    await deleteDoc(ref);
  } catch (error) {
    handleFirestoreError(error, OperationType.DELETE, path);
  }
}

// --- Projects & Scenes Subcollection (Project-Wise Cloud Storage) ---

export async function fetchProjectScenes(uid: string, projectId: string): Promise<ScenePlan[]> {
  const safePid = sanitizeDocId(projectId, 'proj');
  const path = `projects/${safePid}/scenes`;
  try {
    const q = query(collection(db, path), where('ownerId', '==', uid), limit(100));
    const snap = await getDocs(q);
    const scenes = snap.docs.map((d) => {
      const data = d.data();
      return {
        id: d.id,
        index: Number(data.index) || 1,
        title: String(data.title || 'Scene'),
        startSec: Number(data.startSec) || 0,
        endSec: Number(data.endSec) || 8,
        durationSec: Number(data.durationSec) || 8,
        lyrics: String(data.lyrics || ''),
        sectionType: (data.sectionType || 'Verse') as ScenePlan['sectionType'],
        characterIds: Array.isArray(data.characterIds) ? (data.characterIds as string[]) : [],
        singingCharacterId: (data.singingCharacterId as string | null) ?? null,
        lipSyncIntensity: (data.lipSyncIntensity || 'full_singing') as ScenePlan['lipSyncIntensity'],
        visualPrompt: String(data.visualPrompt || ''),
        cameraMotion: String(data.cameraMotion || ''),
        isRecommendedShort: Boolean(data.isRecommendedShort),
        shortReason: String(data.shortReason || ''),
        includeInShort: Boolean(data.includeInShort),
        reuseSourceSceneId: (data.reuseSourceSceneId as string | null) ?? null,
        clip16x9Url: (data.clip16x9Url as string | null) ?? null,
        clip9x16Url: (data.clip9x16Url as string | null) ?? null,
        status16x9: (data.status16x9 || 'pending') as ScenePlan['status16x9'],
        status9x16: (data.status9x16 || 'pending') as ScenePlan['status9x16'],
        errorMessage: typeof data.errorMessage === 'string' ? data.errorMessage : undefined,
      } satisfies ScenePlan;
    });
    scenes.sort((a, b) => a.index - b.index);
    return scenes;
  } catch (error) {
    handleFirestoreError(error, OperationType.LIST, path);
  }
}

export async function fetchUserProjects(uid: string): Promise<StudioProject[]> {
  const path = 'projects';
  try {
    const q = query(collection(db, path), where('ownerId', '==', uid), limit(50));
    const snap = await getDocs(q);
    const projects = snap.docs.map((d) => {
      const data = d.data();
      return {
        id: d.id,
        title: String(data.title || 'Untitled Nursery Rhyme'),
        concept: String(data.concept || ''),
        visualStyle: String(data.visualStyle || '3D Stop-Motion Felt Storybook'),
        targetAge: String(data.targetAge || 'Toddlers 2–5 yrs'),
        audio: (data.audio as AudioAsset | null) ?? null,
        castCharacterIds: Array.isArray(data.castCharacterIds)
          ? (data.castCharacterIds as string[])
          : [],
        creditBudget:
          typeof data.creditBudget === 'number' && Number.isFinite(data.creditBudget)
            ? Math.max(0, Math.round(data.creditBudget))
            : 300,
        scenes: [],
        sceneCount: Number(data.sceneCount) || 0,
        deliverables: normalizeDeliverablesForFirestore(
          (data.deliverables || {}) as OutputDeliverables
        ),
        approvedForGeneration: Boolean(data.approvedForGeneration),
        approvedAt: (data.approvedAt as string | null) ?? null,
        outputs: (data.outputs as StudioProject['outputs']) || {},
        createdAt: toIsoString(data.createdAt),
        updatedAt: toIsoString(data.updatedAt),
      } satisfies StudioProject;
    });
    projects.sort((a, b) => (a.updatedAt < b.updatedAt ? 1 : -1));
    return projects;
  } catch (error) {
    handleFirestoreError(error, OperationType.LIST, path);
  }
}

export async function saveProjectToFirestore(
  uid: string,
  project: StudioProject
): Promise<void> {
  const projectId = sanitizeDocId(project.id, 'proj');
  const projectPath = `projects/${projectId}`;
  const projectRef = doc(db, 'projects', projectId);

  const normalizedBudget =
    project.creditBudget === null || project.creditBudget === undefined
      ? null
      : Math.max(0, Math.min(1000000, Math.round(Number(project.creditBudget) || 0)));

  const projectMutable = {
    title: clampStr(project.title, 200, 'Untitled Nursery Rhyme') || 'Untitled Nursery Rhyme',
    concept: clampStr(project.concept, 4000),
    visualStyle: clampStr(project.visualStyle, 160, '3D Stop-Motion Felt Storybook'),
    targetAge: clampStr(project.targetAge, 80, 'Toddlers 2–5 yrs'),
    castCharacterIds: (project.castCharacterIds || [])
      .filter((id) => typeof id === 'string' && id.length <= 128)
      .slice(0, 20),
    creditBudget: normalizedBudget,
    audio: normalizeAudioForFirestore(project.audio),
    deliverables: normalizeDeliverablesForFirestore(project.deliverables),
    approvedForGeneration: Boolean(project.approvedForGeneration),
    approvedAt: project.approvedAt ? clampStr(project.approvedAt, 64) : null,
    outputs: normalizeOutputsForFirestore(project.outputs),
    sceneCount: Math.max(0, Math.min(100, project.scenes.length)),
    updatedAt: serverTimestamp(),
  };

  try {
    const existingProjectSnap = await getDoc(projectRef);
    const existingSceneIds = new Set<string>();
    if (existingProjectSnap.exists()) {
      const scenesSnap = await getDocs(
        query(collection(db, `${projectPath}/scenes`), where('ownerId', '==', uid), limit(100))
      );
      scenesSnap.docs.forEach((d) => existingSceneIds.add(d.id));
    }

    const batch = writeBatch(db);

    if (existingProjectSnap.exists()) {
      batch.update(projectRef, projectMutable);
    } else {
      batch.set(projectRef, {
        id: projectId,
        ownerId: uid,
        ...projectMutable,
        createdAt: serverTimestamp(),
      });
    }

    const keptSceneIds = new Set<string>();
    for (let i = 0; i < project.scenes.length; i++) {
      const sc = project.scenes[i];
      const sceneId = sanitizeDocId(sc.id, `scene_${i + 1}`);
      keptSceneIds.add(sceneId);
      const sceneRef = doc(db, 'projects', projectId, 'scenes', sceneId);

      const sceneMutable: Record<string, unknown> = {
        index: Math.max(1, Math.min(200, Math.round(sc.index || i + 1))),
        title: clampStr(sc.title, 200, `Scene ${i + 1}`),
        startSec: Math.max(0, Math.min(7200, Number(sc.startSec) || 0)),
        endSec: Math.max(0, Math.min(7200, Number(sc.endSec) || 8)),
        durationSec: Math.max(1, Math.min(600, Math.round(sc.durationSec || 8))),
        lyrics: clampStr(sc.lyrics, 2000),
        sectionType: sc.sectionType || 'Verse',
        characterIds: (sc.characterIds || [])
          .filter((cid) => typeof cid === 'string' && cid.length <= 128)
          .slice(0, 10),
        singingCharacterId: sc.singingCharacterId ? clampStr(sc.singingCharacterId, 128) : null,
        lipSyncIntensity: sc.lipSyncIntensity || 'full_singing',
        visualPrompt: clampStr(sc.visualPrompt, 2000),
        cameraMotion: clampStr(sc.cameraMotion, 400),
        isRecommendedShort: Boolean(sc.isRecommendedShort),
        shortReason: clampStr(sc.shortReason, 400),
        includeInShort: Boolean(sc.includeInShort),
        reuseSourceSceneId: sc.reuseSourceSceneId ? clampStr(sc.reuseSourceSceneId, 128) : null,
        clip16x9Url: sc.clip16x9Url ? clampStr(sc.clip16x9Url, 500) : null,
        clip9x16Url: sc.clip9x16Url ? clampStr(sc.clip9x16Url, 500) : null,
        status16x9: sc.status16x9 || 'pending',
        status9x16: sc.status9x16 || 'pending',
        updatedAt: serverTimestamp(),
      };
      if (sc.errorMessage) {
        sceneMutable.errorMessage = clampStr(sc.errorMessage, 500);
      }

      if (existingSceneIds.has(sceneId)) {
        batch.update(sceneRef, sceneMutable);
      } else {
        batch.set(sceneRef, {
          id: sceneId,
          projectId,
          ownerId: uid,
          ...sceneMutable,
          createdAt: serverTimestamp(),
        });
      }
    }

    // Remove deleted scenes from the subcollection
    for (const oldId of existingSceneIds) {
      if (!keptSceneIds.has(oldId)) {
        batch.delete(doc(db, 'projects', projectId, 'scenes', oldId));
      }
    }

    await batch.commit();
  } catch (error) {
    handleFirestoreError(error, OperationType.WRITE, projectPath);
  }
}

export async function deleteProjectFromFirestore(uid: string, projectId: string): Promise<void> {
  const safePid = sanitizeDocId(projectId, 'proj');
  const projectPath = `projects/${safePid}`;
  const projectRef = doc(db, 'projects', safePid);
  try {
    // Check existence first so deleting a local-only draft never crashes Firestore rules
    const projectSnap = await getDoc(projectRef);
    if (!projectSnap.exists()) return;

    const scenesSnap = await getDocs(
      query(collection(db, `${projectPath}/scenes`), where('ownerId', '==', uid), limit(100))
    );
    const batch = writeBatch(db);
    scenesSnap.docs.forEach((d) => batch.delete(d.ref));
    batch.delete(projectRef);
    await batch.commit();
  } catch (error) {
    handleFirestoreError(error, OperationType.DELETE, projectPath);
  }
}

// --- Credit Ledger ---

export async function fetchUserLedger(uid: string): Promise<CreditLedgerEntry[]> {
  const path = 'creditLedger';
  try {
    const q = query(collection(db, path), where('ownerId', '==', uid), limit(100));
    const snap = await getDocs(q);
    const items = snap.docs.map((d) => {
      const data = d.data();
      return {
        id: d.id,
        projectId: String(data.projectId || ''),
        projectTitle: String(data.projectTitle || ''),
        action: String(data.action || ''),
        model: String(data.model || ''),
        credits: Number(data.credits) || 0,
        estimatedUsd: Number(data.estimatedUsd) || 0,
        createdAt: toIsoString(data.createdAt),
      } satisfies CreditLedgerEntry;
    });
    items.sort((a, b) => (a.createdAt < b.createdAt ? 1 : -1));
    return items;
  } catch (error) {
    handleFirestoreError(error, OperationType.LIST, path);
  }
}

export async function appendLedgerToFirestore(
  uid: string,
  entry: CreditLedgerEntry
): Promise<void> {
  const id = sanitizeDocId(entry.id, 'led');
  const path = `creditLedger/${id}`;
  try {
    await setDoc(doc(db, 'creditLedger', id), {
      id,
      ownerId: uid,
      projectId: clampStr(entry.projectId, 128),
      projectTitle: clampStr(entry.projectTitle, 200),
      action: clampStr(entry.action, 300),
      model: clampStr(entry.model, 160),
      credits: Math.max(0, Math.min(100000, Number(entry.credits) || 0)),
      estimatedUsd: Math.max(0, Math.min(10000, Number(entry.estimatedUsd) || 0)),
      createdAt: serverTimestamp(),
    });
  } catch (error) {
    handleFirestoreError(error, OperationType.CREATE, path);
  }
}
