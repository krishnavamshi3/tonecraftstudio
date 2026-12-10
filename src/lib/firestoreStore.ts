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
  EntryMethod,
  FrameStatus,
  OutputDeliverables,
  ProductionFlow,
  ProjectMemory,
  ScenePlan,
  StudioProject,
  VocalMode,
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

const docWriteLocks = new Map<string, Promise<unknown>>();

function withDocWriteLock<T>(lockKey: string, task: () => Promise<T>): Promise<T> {
  const prev = docWriteLocks.get(lockKey) || Promise.resolve();
  const next = prev.catch(() => undefined).then(task);
  const tracked = next
    .then(
      () => undefined,
      () => undefined
    )
    .finally(() => {
      if (docWriteLocks.get(lockKey) === tracked) {
        docWriteLocks.delete(lockKey);
      }
    });
  docWriteLocks.set(lockKey, tracked);
  return next;
}

function clampStr(val: unknown, maxLen: number, fallback = ''): string {
  const s = typeof val === 'string' ? val : fallback;
  return s.slice(0, maxLen);
}

function clampNonEmptyStr(val: unknown, maxLen: number, fallback: string): string {
  const s = typeof val === 'string' ? val.trim() : '';
  return (s || fallback).slice(0, maxLen);
}

function safeNumber(val: unknown, min: number, max: number, fallback: number): number {
  const n = Number(val);
  if (!Number.isFinite(n)) return fallback;
  return Math.max(min, Math.min(max, n));
}

function toIsoString(ts: unknown): string {
  if (ts instanceof Timestamp) return ts.toDate().toISOString();
  if (typeof ts === 'string' && ts) return ts;
  return new Date().toISOString();
}

function normalizeVocalMode(raw: unknown): VocalMode {
  if (raw === 'offscreen_singer' || raw === 'onscreen_characters' || raw === 'mixed') {
    return raw;
  }
  return 'mixed';
}

function normalizeProductionFlow(raw: unknown): ProductionFlow {
  return raw === 'story_voiceover' ? 'story_voiceover' : 'song_lyrics';
}

function normalizeEntryMethod(raw: unknown): EntryMethod {
  return raw === 'from_song' ? 'from_song' : 'from_script';
}

function normalizeSectionType(raw: unknown): ScenePlan['sectionType'] {
  if (
    raw === 'Opening Music' ||
    raw === 'Hook' ||
    raw === 'Intro' ||
    raw === 'Verse' ||
    raw === 'Chorus' ||
    raw === 'Bridge' ||
    raw === 'Outro'
  ) {
    return raw;
  }
  return 'Verse';
}

function normalizeClipStatus(raw: unknown): ScenePlan['status16x9'] {
  if (
    raw === 'pending' ||
    raw === 'generating' ||
    raw === 'ready' ||
    raw === 'reused' ||
    raw === 'error'
  ) {
    return raw;
  }
  return 'pending';
}

function normalizeLipSyncIntensity(raw: unknown): ScenePlan['lipSyncIntensity'] {
  if (
    raw === 'action_response' ||
    raw === 'full_singing' ||
    raw === 'gentle_hum' ||
    raw === 'reaction_only'
  ) {
    return raw;
  }
  return 'action_response';
}

function normalizeAudioForFirestore(audio: AudioAsset | null): Record<string, unknown> | null {
  if (!audio) return null;
  const cleanUrl = clampStr(audio.url, 500, '').trim();
  if (!cleanUrl) return null;
  return {
    id: clampNonEmptyStr(audio.id, 128, 'aud_1'),
    filename: clampNonEmptyStr(audio.filename, 255, 'audio.wav'),
    originalName: clampNonEmptyStr(audio.originalName, 255, 'audio.wav'),
    url: cleanUrl,
    durationSec: safeNumber(audio.durationSec, 0, 7200, 0),
    sampleRate: safeNumber(audio.sampleRate, 8000, 192000, 44100),
    channels: safeNumber(audio.channels, 1, 8, 2),
    mimeType: clampNonEmptyStr(audio.mimeType, 100, 'audio/mpeg'),
    isSample: Boolean(audio.isSample),
  };
}

function normalizeFrameStatus(raw: unknown): FrameStatus {
  if (raw === 'idle' || raw === 'generating' || raw === 'ready' || raw === 'error') {
    return raw;
  }
  return 'idle';
}

function normalizeAgentMemoryForFirestore(
  memory: ProjectMemory | null | undefined
): ProjectMemory | null {
  if (!memory) return null;
  return {
    worldBible: clampStr(memory.worldBible, 2000),
    characterContinuity: clampStr(memory.characterContinuity, 2000),
    storyArcSummary: clampStr(memory.storyArcSummary, 2000),
    userDirectives: clampStr(memory.userDirectives, 1500),
    sceneContinuityLog: clampStr(memory.sceneContinuityLog, 4000),
    updatedAt: clampStr(memory.updatedAt || new Date().toISOString(), 64),
    version: Math.max(0, Math.min(10000, Math.round(Number(memory.version) || 1))),
  };
}

function normalizeDeliverablesForFirestore(d: OutputDeliverables): OutputDeliverables {
  const validRes =
    d.resolution === '360p' ||
    d.resolution === '720p' ||
    d.resolution === '1080p' ||
    d.resolution === '4k'
      ? d.resolution
      : '720p';
  const validAgentModel =
    d.agentModel === 'gemini-3.5-flash-lite' ||
    d.agentModel === 'gemini-4-hydrogen' ||
    d.agentModel === 'gemini-4-neon'
      ? d.agentModel
      : 'gemini-3.5-flash-lite';
  const validDraftImageModel =
    d.draftImageModel === 'gemini-3.1-flash-lite-image' ||
    d.draftImageModel === 'gemini-3-pro-image' ||
    d.draftImageModel === 'gemini-nano-banana-3'
      ? d.draftImageModel
      : 'gemini-3.1-flash-lite-image';
  const validImageModel =
    d.imageModel === 'gemini-3.1-flash-lite-image' ||
    d.imageModel === 'gemini-3-pro-image' ||
    d.imageModel === 'gemini-nano-banana-3'
      ? d.imageModel
      : 'gemini-3.1-flash-lite-image';
  const validImageSize =
    d.imageSize === '1K' || d.imageSize === '2K' || d.imageSize === '4K' ? d.imageSize : '1K';
  const validVideoModel =
    d.videoModel === 'gemini-omni-1.2-flash' ? d.videoModel : 'gemini-omni-1.2-flash';

  return {
    generate16x9: Boolean(d.generate16x9),
    generate9x16: Boolean(d.generate9x16),
    shortsMode:
      d.shortsMode === 'native_highlights' || d.shortsMode === 'native_full'
        ? d.shortsMode
        : 'reframe_highlights',
    resolution: validRes,
    upscaleTo1080pWithFfmpeg: Boolean(d.upscaleTo1080pWithFfmpeg),
    burnSubtitles: Boolean(d.burnSubtitles),
    enableChorusReuse: Boolean(d.enableChorusReuse),
    agentModel: validAgentModel,
    draftImageModel: validDraftImageModel,
    imageModel: validImageModel,
    imageSize: validImageSize,
    videoModel: validVideoModel,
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
        ideationNotes: typeof data.ideationNotes === 'string' ? data.ideationNotes : '',
        sectionType: (data.sectionType || 'Verse') as ScenePlan['sectionType'],
        characterIds: Array.isArray(data.characterIds) ? (data.characterIds as string[]) : [],
        singingCharacterId: (data.singingCharacterId as string | null) ?? null,
        lipSyncIntensity: normalizeLipSyncIntensity(data.lipSyncIntensity),
        visualPrompt: String(data.visualPrompt || ''),
        cameraMotion: String(data.cameraMotion || ''),
        extendPreviousScene: Boolean(data.extendPreviousScene),
        draftFrameUrl: (data.draftFrameUrl as string | null) ?? null,
        draftFrameStatus: normalizeFrameStatus(data.draftFrameStatus),
        draftFrameModel: (data.draftFrameModel as string | null) ?? null,
        finalFrameUrl: (data.finalFrameUrl as string | null) ?? null,
        finalFrameStatus: normalizeFrameStatus(data.finalFrameStatus),
        finalFrameModel: (data.finalFrameModel as string | null) ?? null,
        finalFrameSize: (data.finalFrameSize as string | null) ?? null,
        repromptHistoryCount: Number(data.repromptHistoryCount) || 0,
        videoInteractionId16x9: (data.videoInteractionId16x9 as string | null) ?? null,
        videoInteractionId9x16: (data.videoInteractionId9x16 as string | null) ?? null,
        isRecommendedShort: Boolean(data.isRecommendedShort),
        shortReason: String(data.shortReason || ''),
        includeInShort: Boolean(data.includeInShort),
        reuseSourceSceneId: (data.reuseSourceSceneId as string | null) ?? null,
        sceneApproved: Boolean(data.sceneApproved),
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
        vocalMode: normalizeVocalMode(data.vocalMode),
        productionFlow: normalizeProductionFlow(data.productionFlow),
        entryMethod: normalizeEntryMethod(data.entryMethod),
        audio: (data.audio as AudioAsset | null) ?? null,
        castCharacterIds: Array.isArray(data.castCharacterIds)
          ? (data.castCharacterIds as string[])
          : [],
        creditBudget:
          typeof data.creditBudget === 'number' && Number.isFinite(data.creditBudget)
            ? Math.max(0, Math.round(data.creditBudget))
            : 300,
        agentMemory: data.agentMemory
          ? normalizeAgentMemoryForFirestore(data.agentMemory as ProjectMemory)
          : null,
        scriptText: typeof data.scriptText === 'string' ? data.scriptText : '',
        transcriptText: typeof data.transcriptText === 'string' ? data.transcriptText : '',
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
  return withDocWriteLock(`project:${projectId}`, async () => {
    const projectPath = `projects/${projectId}`;
    const projectRef = doc(db, 'projects', projectId);

    const normalizedBudget =
      project.creditBudget === null || project.creditBudget === undefined
        ? null
        : Math.round(safeNumber(project.creditBudget, 0, 1000000, 0));

    const boundedScenes = Array.isArray(project.scenes) ? project.scenes.slice(0, 100) : [];

    const projectMutable = {
      title: clampNonEmptyStr(project.title, 200, 'Untitled Nursery Rhyme'),
      concept: clampStr(project.concept, 4000),
      visualStyle: clampNonEmptyStr(project.visualStyle, 160, '3D Stop-Motion Felt Storybook'),
      targetAge: clampStr(project.targetAge, 80, 'Toddlers 2–5 yrs'),
      vocalMode: normalizeVocalMode(project.vocalMode),
      productionFlow: normalizeProductionFlow(project.productionFlow),
      entryMethod: normalizeEntryMethod(project.entryMethod),
      castCharacterIds: (project.castCharacterIds || [])
        .filter((id) => typeof id === 'string' && id.length <= 128)
        .slice(0, 20),
      creditBudget: normalizedBudget,
      agentMemory: normalizeAgentMemoryForFirestore(project.agentMemory),
      scriptText: clampStr(project.scriptText, 12000),
      transcriptText: clampStr(project.transcriptText, 12000),
      audio: normalizeAudioForFirestore(project.audio),
      deliverables: normalizeDeliverablesForFirestore(project.deliverables),
      approvedForGeneration: Boolean(project.approvedForGeneration),
      approvedAt: project.approvedAt ? clampStr(project.approvedAt, 64) : null,
      outputs: normalizeOutputsForFirestore(project.outputs),
      sceneCount: boundedScenes.length,
      updatedAt: serverTimestamp(),
    };

    let currentOpPath = projectPath;
    let currentOpType: OperationType = OperationType.WRITE;
    try {
      // 1. Write the parent project document first so subcollection rules always see an existing parent
      currentOpType = OperationType.GET;
      const existingProjectSnap = await getDoc(projectRef);
      let projectExisted = existingProjectSnap.exists();

      if (projectExisted) {
        currentOpType = OperationType.UPDATE;
        await updateDoc(projectRef, projectMutable);
      } else {
        try {
          currentOpType = OperationType.CREATE;
          await setDoc(projectRef, {
            id: projectId,
            ownerId: uid,
            ...projectMutable,
            createdAt: serverTimestamp(),
          });
        } catch (createErr) {
          // Recover cleanly if another tab/request created this project between getDoc and setDoc
          const retrySnap = await getDoc(projectRef);
          if (retrySnap.exists()) {
            projectExisted = true;
            currentOpType = OperationType.UPDATE;
            await updateDoc(projectRef, projectMutable);
          } else {
            throw createErr;
          }
        }
      }

      // 2. Sync only changed, new, or deleted scenes in small chunked batches (<= 3 ops per batch)
      // to stay well under Firestore Security Rules per-batch lookup limits and save write quota.
      const existingScenesById = new Map<string, Record<string, unknown>>();
      if (projectExisted) {
        currentOpPath = `${projectPath}/scenes`;
        currentOpType = OperationType.LIST;
        const scenesSnap = await getDocs(
          query(collection(db, `${projectPath}/scenes`), where('ownerId', '==', uid), limit(100))
        );
        scenesSnap.docs.forEach((d) => {
          existingScenesById.set(d.id, d.data() as Record<string, unknown>);
        });
      }

      const sceneFieldsChanged = (
        prev: Record<string, unknown>,
        next: Record<string, unknown>
      ): boolean => {
        for (const [k, nextVal] of Object.entries(next)) {
          if (k === 'updatedAt') continue;
          const prevVal = prev[k] === undefined ? null : prev[k];
          const normNext = nextVal === undefined ? null : nextVal;
          if (Array.isArray(normNext)) {
            if (!Array.isArray(prevVal) || prevVal.length !== normNext.length) return true;
            for (let j = 0; j < normNext.length; j++) {
              if (prevVal[j] !== normNext[j]) return true;
            }
          } else if (prevVal !== normNext) {
            return true;
          }
        }
        return false;
      };

      type SceneBatchOp =
        | { kind: 'set'; sceneId: string; data: Record<string, unknown> }
        | { kind: 'update'; sceneId: string; data: Record<string, unknown> }
        | { kind: 'delete'; sceneId: string };

      const ops: SceneBatchOp[] = [];
      const keptSceneIds = new Set<string>();

      for (let i = 0; i < boundedScenes.length; i++) {
        const sc = boundedScenes[i];
        const sceneId = sanitizeDocId(sc.id, `scene_${i + 1}`);
        keptSceneIds.add(sceneId);

        const sceneMutable: Record<string, unknown> = {
          index: Math.round(safeNumber(sc.index, 1, 200, i + 1)),
          title: clampStr(sc.title, 200, `Scene ${i + 1}`),
          startSec: safeNumber(sc.startSec, 0, 7200, 0),
          endSec: safeNumber(sc.endSec, 0, 7200, 8),
          durationSec: Math.round(safeNumber(sc.durationSec, 1, 600, 8)),
          lyrics: clampStr(sc.lyrics, 2000),
          ideationNotes: clampStr(sc.ideationNotes, 1500),
          sectionType: normalizeSectionType(sc.sectionType),
          characterIds: (sc.characterIds || [])
            .filter((cid) => typeof cid === 'string' && cid.length <= 128)
            .slice(0, 10),
          singingCharacterId: sc.singingCharacterId ? clampStr(sc.singingCharacterId, 128) : null,
          lipSyncIntensity: normalizeLipSyncIntensity(sc.lipSyncIntensity),
          visualPrompt: clampStr(sc.visualPrompt, 2000),
          cameraMotion: clampStr(sc.cameraMotion, 400),
          extendPreviousScene: i === 0 ? false : Boolean(sc.extendPreviousScene),
          draftFrameUrl: sc.draftFrameUrl ? clampStr(sc.draftFrameUrl, 500) : null,
          draftFrameStatus: normalizeFrameStatus(sc.draftFrameStatus),
          draftFrameModel: sc.draftFrameModel ? clampStr(sc.draftFrameModel, 120) : null,
          finalFrameUrl: sc.finalFrameUrl ? clampStr(sc.finalFrameUrl, 500) : null,
          finalFrameStatus: normalizeFrameStatus(sc.finalFrameStatus),
          finalFrameModel: sc.finalFrameModel ? clampStr(sc.finalFrameModel, 120) : null,
          finalFrameSize: sc.finalFrameSize ? clampStr(sc.finalFrameSize, 16) : null,
          repromptHistoryCount: Math.round(safeNumber(sc.repromptHistoryCount, 0, 1000, 0)),
          videoInteractionId16x9: sc.videoInteractionId16x9
            ? clampStr(sc.videoInteractionId16x9, 500)
            : null,
          videoInteractionId9x16: sc.videoInteractionId9x16
            ? clampStr(sc.videoInteractionId9x16, 500)
            : null,
          isRecommendedShort: Boolean(sc.isRecommendedShort),
          shortReason: clampStr(sc.shortReason, 400),
          includeInShort: Boolean(sc.includeInShort),
          reuseSourceSceneId: sc.reuseSourceSceneId ? clampStr(sc.reuseSourceSceneId, 128) : null,
          sceneApproved: Boolean(sc.sceneApproved),
          clip16x9Url: sc.clip16x9Url ? clampStr(sc.clip16x9Url, 500) : null,
          clip9x16Url: sc.clip9x16Url ? clampStr(sc.clip9x16Url, 500) : null,
          status16x9: normalizeClipStatus(sc.status16x9),
          status9x16: normalizeClipStatus(sc.status9x16),
          errorMessage: sc.errorMessage ? clampStr(sc.errorMessage, 500) : null,
          updatedAt: serverTimestamp(),
        };

        const existingSceneData = existingScenesById.get(sceneId);
        if (existingSceneData && existingSceneData.createdAt) {
          if (sceneFieldsChanged(existingSceneData, sceneMutable)) {
            ops.push({ kind: 'update', sceneId, data: sceneMutable });
          }
        } else {
          ops.push({
            kind: 'set',
            sceneId,
            data: {
              id: sceneId,
              projectId,
              ownerId: uid,
              ...sceneMutable,
              createdAt: serverTimestamp(),
            },
          });
        }
      }

      for (const oldId of existingScenesById.keys()) {
        if (!keptSceneIds.has(oldId)) {
          ops.push({ kind: 'delete', sceneId: oldId });
        }
      }

      const CHUNK_SIZE = 3;
      for (let start = 0; start < ops.length; start += CHUNK_SIZE) {
        const chunk = ops.slice(start, start + CHUNK_SIZE);
        currentOpPath =
          chunk.length === 1
            ? `${projectPath}/scenes/${chunk[0].sceneId}`
            : `${projectPath}/scenes/${chunk.map((c) => c.sceneId).join(',')}`;
        currentOpType =
          chunk.length === 1
            ? chunk[0].kind === 'set'
              ? OperationType.CREATE
              : chunk[0].kind === 'update'
                ? OperationType.UPDATE
                : OperationType.DELETE
            : OperationType.WRITE;

        const batch = writeBatch(db);
        for (const op of chunk) {
          const sceneRef = doc(db, 'projects', projectId, 'scenes', op.sceneId);
          if (op.kind === 'set') {
            batch.set(sceneRef, op.data);
          } else if (op.kind === 'update') {
            batch.update(sceneRef, op.data);
          } else {
            batch.delete(sceneRef);
          }
        }
        await batch.commit();
      }
    } catch (error) {
      handleFirestoreError(error, currentOpType, currentOpPath);
    }
  });
}

export async function renameProjectInFirestore(
  projectId: string,
  newTitle: string
): Promise<void> {
  const safePid = sanitizeDocId(projectId, 'proj');
  return withDocWriteLock(`project:${safePid}`, async () => {
    const projectPath = `projects/${safePid}`;
    const projectRef = doc(db, 'projects', safePid);
    const cleanTitle = clampStr(newTitle.trim(), 200);
    if (!cleanTitle) {
      throw new Error('Project name cannot be empty.');
    }
    try {
      const projectSnap = await getDoc(projectRef);
      if (!projectSnap.exists()) return;
      await updateDoc(projectRef, {
        title: cleanTitle,
        updatedAt: serverTimestamp(),
      });
    } catch (error) {
      handleFirestoreError(error, OperationType.UPDATE, projectPath);
    }
  });
}

export async function deleteProjectFromFirestore(uid: string, projectId: string): Promise<void> {
  const safePid = sanitizeDocId(projectId, 'proj');
  return withDocWriteLock(`project:${safePid}`, async () => {
    const projectPath = `projects/${safePid}`;
    const projectRef = doc(db, 'projects', safePid);
    try {
      // Check existence first so deleting a local-only draft never crashes Firestore rules
      const projectSnap = await getDoc(projectRef);
      if (!projectSnap.exists()) return;

      const scenesSnap = await getDocs(
        query(collection(db, `${projectPath}/scenes`), where('ownerId', '==', uid), limit(100))
      );
      const CHUNK_SIZE = 4;
      for (let i = 0; i < scenesSnap.docs.length; i += CHUNK_SIZE) {
        const chunk = scenesSnap.docs.slice(i, i + CHUNK_SIZE);
        const batch = writeBatch(db);
        chunk.forEach((d) => batch.delete(d.ref));
        await batch.commit();
      }
      await deleteDoc(projectRef);
    } catch (error) {
      handleFirestoreError(error, OperationType.DELETE, projectPath);
    }
  });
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
