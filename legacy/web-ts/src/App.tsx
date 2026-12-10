import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { onAuthStateChanged, type User } from 'firebase/auth';
import {
  AlertCircle,
  ArrowLeft,
  Check,
  Clapperboard,
  Cloud,
  Coins,
  Cpu,
  Download,
  Folder,
  Globe,
  LayoutGrid,
  Loader2,
  LogOut,
  Menu,
  PanelLeftClose,
  PanelLeftOpen,
  Pencil,
  Save,
  ShieldCheck,
  Sparkles,
  Users,
  X,
} from 'lucide-react';
import type {
  AgentModelId,
  AspectRatioTarget,
  AudioAsset,
  CharacterProfile,
  CreditLedgerEntry,
  EntryMethod,
  ImageModelId,
  ImageResolution,
  OutputDeliverables,
  ProductionFlow,
  ProjectMemory,
  ScenePlan,
  ScriptDocType,
  ShortsMode,
  StudioProject,
  StudioStatus,
  VideoModelId,
  VideoResolution,
  VocalMode,
} from './types';
import { calculateProjectEstimate, formatTimecode } from './lib/credits';
import {
  DEFAULT_AGENT_MODEL,
  DEFAULT_DRAFT_IMAGE_MODEL,
  DEFAULT_IMAGE_MODEL,
  DEFAULT_IMAGE_SIZE,
  DEFAULT_VIDEO_MODEL,
  DEFAULT_VIDEO_RESOLUTION,
  getAgentModelCredits,
  getDraftFrameCredits,
  getImageModelCredits,
  getImageModelOption,
  getVideoCreditsPerSec,
  isValidAgentModel,
  isValidImageModel,
  isValidImageResolution,
  isValidVideoModel,
  isValidVideoResolution,
} from './lib/models';
import { normalizeFollowingScenes, readjustPromptsForTimelineChange } from './lib/timelineSync';
import { parseAndApplyScriptToScenes } from './lib/scriptParser';
import { parseJsonResponse } from './lib/api';
import { auth, signInWithGoogle, signOutUser } from './lib/firebase';
import {
  appendLedgerToFirestore,
  checkUserAccessInFirestore,
  deleteCharacterInFirestore,
  deleteProjectFromFirestore,
  fetchProjectScenes,
  fetchUserCharacters,
  fetchUserLedger,
  fetchUserProjects,
  renameProjectInFirestore,
  saveProjectToFirestore,
  upsertCharacterInFirestore,
} from './lib/firestoreStore';
import { AuthGateView } from './components/AuthGateView';
import { ProjectsDashboardView } from './components/ProjectsDashboardView';
import { CharacterVaultView } from './components/CharacterVaultView';
import { ModelSelectionView } from './components/ModelSelectionView';
import { TimelineReviewGate } from './components/TimelineReviewGate';
import { StudioFlowWorkbench } from './components/StudioFlowWorkbench';
import { ExportsShortsView } from './components/ExportsShortsView';
import { CreditsEconomicsView } from './components/CreditsEconomicsView';
import { AdminAccessView } from './components/AdminAccessView';
import { ConfirmDialog } from './components/ConfirmDialog';

type StudioView = 'dashboard' | 'global_characters' | 'models' | 'admin' | 'project';
type ProjectTab = 'pipeline' | 'characters' | 'exports' | 'credits';
type PipelineStage = 'setup' | 'review';

const MODEL_PREFS_STORAGE_KEY = 'tonecraft_model_prefs_v1';

interface ModelPrefs {
  agentModel: AgentModelId;
  draftImageModel: ImageModelId;
  imageModel: ImageModelId;
  imageSize: ImageResolution;
  videoModel: VideoModelId;
  videoResolution: VideoResolution;
}

function loadSavedModelPrefs(): ModelPrefs {
  try {
    if (typeof window !== 'undefined') {
      const raw = window.localStorage.getItem(MODEL_PREFS_STORAGE_KEY);
      if (raw) {
        const parsed = JSON.parse(raw) as Partial<ModelPrefs>;
        const agentModel = isValidAgentModel(parsed.agentModel)
          ? parsed.agentModel
          : DEFAULT_AGENT_MODEL;
        const draftImageModel = isValidImageModel(parsed.draftImageModel)
          ? parsed.draftImageModel
          : DEFAULT_DRAFT_IMAGE_MODEL;
        const imageModel = isValidImageModel(parsed.imageModel)
          ? parsed.imageModel
          : DEFAULT_IMAGE_MODEL;
        const imgOption = getImageModelOption(imageModel);
        const imageSize =
          isValidImageResolution(parsed.imageSize) &&
          imgOption.resolutions.includes(parsed.imageSize)
            ? parsed.imageSize
            : imgOption.defaultResolution;
        const videoModel = isValidVideoModel(parsed.videoModel)
          ? parsed.videoModel
          : DEFAULT_VIDEO_MODEL;
        const videoResolution = isValidVideoResolution(parsed.videoResolution)
          ? parsed.videoResolution
          : DEFAULT_VIDEO_RESOLUTION;
        return {
          agentModel,
          draftImageModel,
          imageModel,
          imageSize,
          videoModel,
          videoResolution,
        };
      }
    }
  } catch {
    // Ignore storage errors
  }
  return {
    agentModel: DEFAULT_AGENT_MODEL,
    draftImageModel: DEFAULT_DRAFT_IMAGE_MODEL,
    imageModel: DEFAULT_IMAGE_MODEL,
    imageSize: DEFAULT_IMAGE_SIZE,
    videoModel: DEFAULT_VIDEO_MODEL,
    videoResolution: DEFAULT_VIDEO_RESOLUTION,
  };
}

const VISUAL_STYLES = [
  '3D Stop-Motion Felt Storybook',
  'Soft Pixar-Inspired 3D Animation',
  'Warm Hand-Painted Picture Book 2D',
  'Cozy Claymation Miniature World',
  'Pastel Watercolor Lullaby',
];

function createBlankProject(
  defaultCastIds: string[],
  modelPrefs?: Partial<ModelPrefs>
): StudioProject {
  const now = new Date().toISOString();
  const agentModel = modelPrefs?.agentModel || DEFAULT_AGENT_MODEL;
  const draftImageModel = modelPrefs?.draftImageModel || DEFAULT_DRAFT_IMAGE_MODEL;
  const imageModel = modelPrefs?.imageModel || DEFAULT_IMAGE_MODEL;
  const imageSize = modelPrefs?.imageSize || DEFAULT_IMAGE_SIZE;
  const videoModel = modelPrefs?.videoModel || DEFAULT_VIDEO_MODEL;
  const videoResolution = modelPrefs?.videoResolution || DEFAULT_VIDEO_RESOLUTION;
  return {
    id: `proj_${Date.now().toString(36)}`,
    title: 'Twinkle Twinkle Starry Meadow',
    concept:
      'Cozy storybook characters gather on a lantern-lit twilight hilltop meadow, playing and reacting under a glowing crescent moon and twinkling stars.',
    visualStyle: VISUAL_STYLES[0],
    targetAge: 'Toddlers 2–5 yrs',
    vocalMode: 'mixed',
    productionFlow: 'song_lyrics',
    entryMethod: 'from_script',
    scriptText: '',
    transcriptText: '',
    audio: null,
    castCharacterIds: defaultCastIds,
    agentMemory: null,
    scenes: [],
    deliverables: {
      generate16x9: true,
      generate9x16: true,
      shortsMode: 'reframe_highlights',
      resolution: videoResolution,
      upscaleTo1080pWithFfmpeg: true,
      burnSubtitles: true,
      enableChorusReuse: true,
      agentModel,
      draftImageModel,
      imageModel,
      imageSize,
      videoModel,
    },
    approvedForGeneration: false,
    approvedAt: null,
    creditBudget: 300,
    outputs: {},
    createdAt: now,
    updatedAt: now,
  };
}

export default function App() {
  const [studioView, setStudioView] = useState<StudioView>('dashboard');
  const [projectTab, setProjectTab] = useState<ProjectTab>('pipeline');
  const [pipelineStage, setPipelineStage] = useState<PipelineStage>('setup');

  const [modelPrefs, setModelPrefs] = useState<ModelPrefs>(() => loadSavedModelPrefs());

  const [studioStatus, setStudioStatus] = useState<StudioStatus | null>(null);
  const [characters, setCharacters] = useState<CharacterProfile[]>([]);
  const [projects, setProjects] = useState<StudioProject[]>([]);
  const [cloudProjectIds, setCloudProjectIds] = useState<Set<string>>(() => new Set());
  const [project, setProject] = useState<StudioProject>(() =>
    createBlankProject([], loadSavedModelPrefs())
  );
  const [ledger, setLedger] = useState<CreditLedgerEntry[]>([]);

  const [authUser, setAuthUser] = useState<User | null>(null);
  const [authReady, setAuthReady] = useState(false);
  const [authBusy, setAuthBusy] = useState(false);
  const [authError, setAuthError] = useState<string | null>(null);
  const [checkingAccess, setCheckingAccess] = useState(false);
  const [accessAllowed, setAccessAllowed] = useState(false);
  const [isAdmin, setIsAdmin] = useState(false);
  const [unauthorizedUser, setUnauthorizedUser] = useState<User | null>(null);
  const [cloudLoading, setCloudLoading] = useState(false);
  const [saveState, setSaveState] = useState<'idle' | 'dirty' | 'saving' | 'saved' | 'error'>('idle');
  const [lastSavedLabel, setLastSavedLabel] = useState<string | null>(null);
  const [loadingProjectId, setLoadingProjectId] = useState<string | null>(null);
  const [pendingDeleteProject, setPendingDeleteProject] = useState<StudioProject | null>(null);
  const [deletingProject, setDeletingProject] = useState(false);
  const [pendingDeleteScene, setPendingDeleteScene] = useState<ScenePlan | null>(null);
  const [editingHeaderTitle, setEditingHeaderTitle] = useState(false);
  const [headerTitleDraft, setHeaderTitleDraft] = useState('');
  const [savingHeaderTitle, setSavingHeaderTitle] = useState(false);

  const [uploadingAudio, setUploadingAudio] = useState(false);
  const [analyzing, setAnalyzing] = useState(false);
  const [isAgentDirecting, setIsAgentDirecting] = useState(false);
  const [agentDirectingSceneId, setAgentDirectingSceneId] = useState<string | null>(null);
  const [isGeneratingScript, setIsGeneratingScript] = useState(false);
  const [isGeneratingAudio, setIsGeneratingAudio] = useState(false);
  const [isTranscribingSong, setIsTranscribingSong] = useState(false);
  const [isRecommendingScenes, setIsRecommendingScenes] = useState(false);
  const [generatingFrameSceneId, setGeneratingFrameSceneId] = useState<string | null>(null);
  const [generatingFrameTier, setGeneratingFrameTier] = useState<'draft' | 'final' | null>(null);
  const [batchFramesBusy, setBatchFramesBusy] = useState<'draft' | 'final' | null>(null);
  const [isGenerating, setIsGenerating] = useState(false);
  const [generatingSceneId, setGeneratingSceneId] = useState<string | null>(null);
  const [generationStatusMsg, setGenerationStatusMsg] = useState<string | null>(null);
  const [isAssembling, setIsAssembling] = useState(false);
  const [banner, setBanner] = useState<{ type: 'error' | 'info' | 'success'; message: string } | null>(
    null
  );

  // Adaptive Tablet Shell State:
  // - < 1024px (11" portrait & phones): slide-over touch drawer
  // - 1024px–1279px (11" landscape & 13" portrait): defaults to sleek 72px icon rail (expandable)
  // - >= 1280px (13" landscape & desktop): defaults to full 256px sidebar (collapsible)
  const [drawerOpen, setDrawerOpen] = useState(false);
  const [sidebarCollapsed, setSidebarCollapsed] = useState<boolean>(() =>
    typeof window !== 'undefined' ? window.innerWidth >= 1024 && window.innerWidth < 1280 : false
  );

  useEffect(() => {
    const onResize = () => {
      if (window.innerWidth >= 1024) {
        setDrawerOpen(false);
      }
    };
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') setDrawerOpen(false);
    };
    window.addEventListener('resize', onResize);
    window.addEventListener('keydown', onKeyDown);
    return () => {
      window.removeEventListener('resize', onResize);
      window.removeEventListener('keydown', onKeyDown);
    };
  }, []);

  const authUserRef = useRef<User | null>(null);
  const saveTimerRef = useRef<number | null>(null);
  const lastSavedDigestRef = useRef<string>('');
  const syncedLedgerIdsRef = useRef<Set<string>>(new Set());
  const deletedProjectIdsRef = useRef<Set<string>>(new Set());

  useEffect(() => {
    authUserRef.current = authUser;
  }, [authUser]);

  const loadBootstrap = useCallback(async () => {
    try {
      // Only fetch server capabilities/status at startup.
      // Characters, projects, and ledger are loaded authoritatively from Firebase Firestore
      // after authentication so deleted records never reappear from local server files.
      const statusRes = await fetch('/api/status');
      if (statusRes.ok) {
        setStudioStatus(await statusRes.json());
      }
    } catch {
      setBanner({
        type: 'error',
        message: 'Could not reach the studio server. Reload the page to retry.',
      });
    }
  }, []);

  useEffect(() => {
    loadBootstrap();
  }, [loadBootstrap]);

  const recoverLocalMediaForProject = useCallback(
    async (
      proj: StudioProject,
      user: User | null
    ): Promise<{
      project: StudioProject;
      recoveredScenes: number;
      recoveredClips: number;
      recoveredFrames: number;
      syncError: string | null;
    }> => {
      if (!proj.id) {
        return { project: proj, recoveredScenes: 0, recoveredClips: 0, recoveredFrames: 0, syncError: null };
      }
      try {
        const res = await fetch(`/api/projects/${encodeURIComponent(proj.id)}/local-media`, {
          headers: { Accept: 'application/json' },
        });
        if (!res.ok) {
          return { project: proj, recoveredScenes: 0, recoveredClips: 0, recoveredFrames: 0, syncError: null };
        }
        const data = (await res.json()) as {
          scenesById?: Record<
            string,
            {
              clip16x9Url?: string;
              clip9x16Url?: string;
              finalFrameUrl?: string;
              draftFrameUrl?: string;
              videoInteractionId16x9?: string;
              videoInteractionId9x16?: string;
            }
          >;
          fullScenes?: ScenePlan[];
          agentMemory?: ProjectMemory | null;
          outputs?: StudioProject['outputs'];
          approvedForGeneration?: boolean;
        };
        const map = data.scenesById || {};
        let recoveredScenes = 0;
        let recoveredClips = 0;
        let recoveredFrames = 0;
        let changed = false;

        let baseScenes = proj.scenes;
        if (baseScenes.length === 0 && Array.isArray(data.fullScenes) && data.fullScenes.length > 0) {
          baseScenes = data.fullScenes;
          recoveredScenes = data.fullScenes.length;
          recoveredClips = data.fullScenes.filter((s) => Boolean(s.clip16x9Url || s.clip9x16Url)).length;
          recoveredFrames = data.fullScenes.filter((s) => Boolean(s.finalFrameUrl || s.draftFrameUrl)).length;
          changed = true;
        }

        const mergedScenes = baseScenes.map((sc) => {
          const rec = map[sc.id];
          if (!rec) return sc;
          const next = { ...sc };
          if (!next.clip16x9Url && rec.clip16x9Url) {
            next.clip16x9Url = rec.clip16x9Url;
            if (next.status16x9 !== 'reused') next.status16x9 = 'ready';
            if (recoveredScenes === 0) recoveredClips += 1;
            changed = true;
          }
          if (!next.clip9x16Url && rec.clip9x16Url) {
            next.clip9x16Url = rec.clip9x16Url;
            if (next.status9x16 !== 'reused') next.status9x16 = 'ready';
            if (recoveredScenes === 0) recoveredClips += 1;
            changed = true;
          }
          if (!next.videoInteractionId16x9 && rec.videoInteractionId16x9) {
            next.videoInteractionId16x9 = rec.videoInteractionId16x9;
            changed = true;
          }
          if (!next.videoInteractionId9x16 && rec.videoInteractionId9x16) {
            next.videoInteractionId9x16 = rec.videoInteractionId9x16;
            changed = true;
          }
          if (!next.finalFrameUrl && rec.finalFrameUrl) {
            next.finalFrameUrl = rec.finalFrameUrl;
            next.finalFrameStatus = 'ready';
            if (recoveredScenes === 0) recoveredFrames += 1;
            changed = true;
          }
          if (!next.draftFrameUrl && rec.draftFrameUrl) {
            next.draftFrameUrl = rec.draftFrameUrl;
            next.draftFrameStatus = 'ready';
            if (recoveredScenes === 0) recoveredFrames += 1;
            changed = true;
          }
          return next;
        });

        const nextOutputs = { ...(proj.outputs || {}) };
        if (!nextOutputs.long16x9 && data.outputs?.long16x9) {
          nextOutputs.long16x9 = data.outputs.long16x9;
          changed = true;
        }
        if (!nextOutputs.short9x16 && data.outputs?.short9x16) {
          nextOutputs.short9x16 = data.outputs.short9x16;
          changed = true;
        }

        const nextAgentMemory = proj.agentMemory || data.agentMemory || null;
        if (nextAgentMemory && !proj.agentMemory) {
          changed = true;
        }

        const nextApproved = proj.approvedForGeneration || Boolean(data.approvedForGeneration) || recoveredClips > 0;
        if (nextApproved !== proj.approvedForGeneration) {
          changed = true;
        }

        if (!changed) {
          return { project: proj, recoveredScenes: 0, recoveredClips: 0, recoveredFrames: 0, syncError: null };
        }

        const mergedProj: StudioProject = {
          ...proj,
          scenes: mergedScenes,
          sceneCount: mergedScenes.length,
          agentMemory: nextAgentMemory,
          outputs: nextOutputs,
          approvedForGeneration: nextApproved,
        };
        // Keep recovered local clips/outputs synced locally without forcing a Firestore write
        return { project: mergedProj, recoveredScenes, recoveredClips, recoveredFrames, syncError: null };
      } catch {
        return { project: proj, recoveredScenes: 0, recoveredClips: 0, recoveredFrames: 0, syncError: null };
      }
    },
    []
  );

  const syncFromCloud = useCallback(async (user: User, selectFirstProject = false) => {
    setCloudLoading(true);
    try {
      const [cloudChars, cloudProjects, cloudLedger] = await Promise.all([
        fetchUserCharacters(user.uid),
        fetchUserProjects(user.uid),
        fetchUserLedger(user.uid),
      ]);

      // Firestore is the single source of truth for signed-in users.
      // Never merge stale local server characters/projects back in after deletion.
      setCloudProjectIds(new Set(cloudProjects.map((p) => p.id)));
      setCharacters(cloudChars);

      if (cloudProjects.length > 0) {
        const firstScenes = await fetchProjectScenes(user.uid, cloudProjects[0].id);
        const firstBase: StudioProject = {
          ...cloudProjects[0],
          scenes: firstScenes,
          sceneCount: firstScenes.length,
        };
        const recovered = await recoverLocalMediaForProject(firstBase, user);
        const firstFull = recovered.project;
        const hydratedProjects = [firstFull, ...cloudProjects.slice(1)].sort((a, b) =>
          a.updatedAt < b.updatedAt ? 1 : -1
        );

        setProjects(hydratedProjects);

        if (selectFirstProject) {
          setProject(firstFull);
          lastSavedDigestRef.current = JSON.stringify(firstFull);
          setSaveState(recovered.syncError ? 'error' : 'saved');
          setPipelineStage(firstFull.scenes.length > 0 ? 'review' : 'setup');
          if (recovered.syncError) {
            setBanner({
              type: 'error',
              message: `Restored ${firstFull.scenes.length} scenes and ${recovered.recoveredClips} clips locally, but Firestore sync failed: ${recovered.syncError}`,
            });
          } else if (
            recovered.recoveredScenes > 0 ||
            recovered.recoveredClips > 0 ||
            recovered.recoveredFrames > 0
          ) {
            setBanner({
              type: 'success',
              message: `Restored ${firstFull.scenes.length} scenes, ${recovered.recoveredClips} video clip(s), and ${recovered.recoveredFrames} starting frame(s) and synced them to Firestore.`,
            });
          }
        }
      } else {
        setProjects([]);
        if (selectFirstProject) {
          const globalIds = cloudChars
            .filter((c) => !c.projectId)
            .slice(0, 3)
            .map((c) => c.id);
          const fresh = createBlankProject(globalIds, loadSavedModelPrefs());
          setProject(fresh);
          lastSavedDigestRef.current = '';
          setSaveState('idle');
          setPipelineStage('setup');
        }
      }

      syncedLedgerIdsRef.current.clear();
      cloudLedger.forEach((e) => syncedLedgerIdsRef.current.add(e.id));
      setLedger([...cloudLedger].sort((a, b) => (a.createdAt < b.createdAt ? 1 : -1)));
    } catch (err) {
      setBanner({
        type: 'error',
        message:
          err instanceof Error
            ? `Cloud sync warning: ${err.message}`
            : 'Could not load cloud projects from Firestore.',
      });
    } finally {
      setCloudLoading(false);
    }
  }, []);

  // Subscribe to Firebase Authentication state, enforce Admin/Allowlist access, and sync Firestore
  useEffect(() => {
    const unsubscribe = onAuthStateChanged(auth, async (user) => {
      setAuthUser(user);
      if (!user) {
        setCheckingAccess(false);
        setAccessAllowed(false);
        setIsAdmin(false);
        setUnauthorizedUser(null);
        setCloudProjectIds(new Set());
        setAuthReady(true);
        return;
      }

      setAuthReady(true);
      setCheckingAccess(true);
      try {
        const access = await checkUserAccessInFirestore(user);
        if (!access.allowed) {
          setUnauthorizedUser(user);
          setAccessAllowed(false);
          setIsAdmin(false);
          setCloudProjectIds(new Set());
          return;
        }
        setUnauthorizedUser(null);
        setAccessAllowed(true);
        setIsAdmin(access.isAdmin);
        await syncFromCloud(user, true);
      } catch (err) {
        setUnauthorizedUser(user);
        setAccessAllowed(false);
        setIsAdmin(false);
        setAuthError(err instanceof Error ? err.message : 'Could not verify studio permissions.');
      } finally {
        setCheckingAccess(false);
      }
    });

    return () => {
      unsubscribe();
      if (saveTimerRef.current) {
        window.clearTimeout(saveTimerRef.current);
      }
    };
  }, [syncFromCloud]);

  const refreshCharacters = useCallback(async () => {
    const user = authUserRef.current;
    if (user) {
      const cloudChars = await fetchUserCharacters(user.uid);
      setCharacters(cloudChars);
      return;
    }
    const res = await fetch('/api/characters', { headers: { Accept: 'application/json' } });
    const data = await parseJsonResponse<{ characters?: CharacterProfile[] }>(res);
    setCharacters(data.characters || []);
  }, []);

  const refreshLedger = useCallback(async (skipFirestore = false) => {
    const res = await fetch('/api/ledger', { headers: { Accept: 'application/json' } });
    const data = await parseJsonResponse<{ ledger?: CreditLedgerEntry[] }>(res);
    const localEntries = data.ledger || [];

    const user = authUserRef.current;
    if (user && !skipFirestore) {
      for (const entry of localEntries.slice(0, 5)) {
        if (!syncedLedgerIdsRef.current.has(entry.id)) {
          syncedLedgerIdsRef.current.add(entry.id);
          await appendLedgerToFirestore(user.uid, entry).catch(() => {
            syncedLedgerIdsRef.current.delete(entry.id);
          });
        }
      }
      try {
        const cloudLedger = await fetchUserLedger(user.uid);
        cloudLedger.forEach((e) => syncedLedgerIdsRef.current.add(e.id));
        setLedger([...cloudLedger].sort((a, b) => (a.createdAt < b.createdAt ? 1 : -1)));
        return;
      } catch {
        // Fallback to local entries if cloud read fails
      }
    }
    setLedger(localEntries);
  }, []);

  const flushProjectSave = useCallback(
    async (target: StudioProject, showFeedback = false, skipFirestore = false) => {
      if (deletedProjectIdsRef.current.has(target.id)) {
        return;
      }
      const digest = JSON.stringify(target);
      if (!showFeedback && digest === lastSavedDigestRef.current) {
        return;
      }

    setSaveState('saving');
    try {
      // 1. Save to local studio server (keeps FFmpeg / local workspace synced)
      const res = await fetch(`/api/projects/${encodeURIComponent(target.id)}`, {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(target),
      });
      if (deletedProjectIdsRef.current.has(target.id)) {
        // Project was deleted while PUT was in flight — immediately purge local copy
        await fetch(`/api/projects/${encodeURIComponent(target.id)}`, { method: 'DELETE' }).catch(
          () => undefined
        );
        return;
      }

      let savedProj = target;
      if (res.ok) {
        const parsed = await res.json();
        if (parsed.project) savedProj = parsed.project;
      }

      // 2. Save full project + scenes subcollection to Firebase Firestore when signed in (unless local-only export/clip flow)
      const user = authUserRef.current;
      if (user && !skipFirestore) {
        if (deletedProjectIdsRef.current.has(savedProj.id)) return;
        await saveProjectToFirestore(user.uid, savedProj);
        if (deletedProjectIdsRef.current.has(savedProj.id)) {
          await deleteProjectFromFirestore(user.uid, savedProj.id).catch(() => undefined);
          return;
        }
        setCloudProjectIds((prev) => {
          const next = new Set(prev);
          next.add(savedProj.id);
          return next;
        });
      }

      if (deletedProjectIdsRef.current.has(savedProj.id)) {
        return;
      }

      const withCount: StudioProject = {
        ...savedProj,
        sceneCount: savedProj.scenes.length,
      };
      setProjects((prev) => {
        if (deletedProjectIdsRef.current.has(withCount.id)) return prev;
        const exists = prev.some((p) => p.id === withCount.id);
        return exists
          ? prev.map((p) => (p.id === withCount.id ? withCount : p))
          : [withCount, ...prev];
      });

      lastSavedDigestRef.current = JSON.stringify(target);
      setSaveState('saved');
      setLastSavedLabel(
        new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' })
      );

      if (showFeedback) {
        setBanner({
          type: 'success',
          message: user
            ? `Saved "${target.title}" (audio, concept, cast & ${target.scenes.length} scenes) to Firebase Firestore.`
            : `Saved "${target.title}" locally. Sign in with Google in the sidebar to sync projects permanently to Firestore.`,
        });
      }
    } catch (err) {
      setSaveState('error');
      if (showFeedback) {
        setBanner({
          type: 'error',
          message: err instanceof Error ? err.message : 'Could not save project.',
        });
      }
    }
  }, []);

  const persistProject = useCallback(
    async (next: StudioProject, immediate = false, skipFirestore = false) => {
      if (deletedProjectIdsRef.current.has(next.id)) {
        return;
      }
      const normalized: StudioProject = {
        ...next,
        sceneCount: next.scenes.length,
        updatedAt: new Date().toISOString(),
      };
      setProject(normalized);
      setProjects((prev) => {
        if (deletedProjectIdsRef.current.has(normalized.id)) return prev;
        const exists = prev.some((p) => p.id === normalized.id);
        return exists
          ? prev.map((p) => (p.id === normalized.id ? normalized : p))
          : [normalized, ...prev];
      });

      if (saveTimerRef.current) {
        window.clearTimeout(saveTimerRef.current);
        saveTimerRef.current = null;
      }

      if (immediate) {
        await flushProjectSave(normalized, false, skipFirestore);
        return;
      }

      setSaveState('dirty');
      saveTimerRef.current = window.setTimeout(() => {
        saveTimerRef.current = null;
        void flushProjectSave(normalized, false, skipFirestore);
      }, 1500);
    },
    [flushProjectSave]
  );

  const handleManualSaveProject = async () => {
    if (saveTimerRef.current) {
      window.clearTimeout(saveTimerRef.current);
      saveTimerRef.current = null;
    }
    await flushProjectSave(project, true);
  };

  const handleGoogleSignIn = async () => {
    setAuthBusy(true);
    setAuthError(null);
    setBanner(null);
    try {
      await signInWithGoogle();
      setStudioView('dashboard');
    } catch (err) {
      const msg =
        err instanceof Error ? err.message : 'Google sign-in was cancelled or failed.';
      setAuthError(msg);
      setBanner({ type: 'error', message: msg });
    } finally {
      setAuthBusy(false);
    }
  };

  const handleSignOut = async () => {
    setAuthBusy(true);
    try {
      if (saveTimerRef.current) {
        window.clearTimeout(saveTimerRef.current);
        saveTimerRef.current = null;
      }
      await signOutUser();
      setAccessAllowed(false);
      setIsAdmin(false);
      setUnauthorizedUser(null);
      setCloudProjectIds(new Set());
      setSaveState('idle');
      setLastSavedLabel(null);
      setStudioView('dashboard');
      setBanner(null);
    } catch (err) {
      setBanner({
        type: 'error',
        message: err instanceof Error ? err.message : 'Could not sign out.',
      });
    } finally {
      setAuthBusy(false);
    }
  };

  const handleSyncSingleProjectToCloud = async (target: StudioProject) => {
    const user = authUserRef.current;
    if (!user) return;
    setCloudLoading(true);
    setBanner(null);
    try {
      await saveProjectToFirestore(user.uid, target);
      setCloudProjectIds((prev) => {
        const next = new Set(prev);
        next.add(target.id);
        return next;
      });
      setBanner({
        type: 'success',
        message: `Saved "${target.title}" to Firebase Firestore.`,
      });
    } catch (err) {
      setBanner({
        type: 'error',
        message: err instanceof Error ? err.message : 'Could not sync project to Firestore.',
      });
    } finally {
      setCloudLoading(false);
    }
  };

  const handleSyncAllLocalToCloud = async () => {
    const user = authUserRef.current;
    if (!user) return;
    setCloudLoading(true);
    setBanner(null);
    try {
      for (const ch of characters) {
        await upsertCharacterInFirestore(user.uid, ch);
      }
      await saveProjectToFirestore(user.uid, project);
      setCloudProjectIds((prev) => {
        const next = new Set(prev);
        next.add(project.id);
        return next;
      });
      lastSavedDigestRef.current = JSON.stringify(project);
      setSaveState('saved');
      setLastSavedLabel(
        new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' })
      );
      setBanner({
        type: 'success',
        message: `Synced ${characters.length} characters and "${project.title}" to Firebase Firestore.`,
      });
    } catch (err) {
      setBanner({
        type: 'error',
        message: err instanceof Error ? err.message : 'Cloud backup sync failed.',
      });
    } finally {
      setCloudLoading(false);
    }
  };

  const handleSelectProject = async (selected: StudioProject, skipFlushCurrent = false) => {
    if (saveTimerRef.current) {
      window.clearTimeout(saveTimerRef.current);
      saveTimerRef.current = null;
      if (!skipFlushCurrent && !deletedProjectIdsRef.current.has(project.id)) {
        await flushProjectSave(project, false);
      }
    }

    let nextProj = selected;
    const user = authUserRef.current;
    if (user && selected.scenes.length === 0) {
      setLoadingProjectId(selected.id);
      try {
        const scenes = await fetchProjectScenes(user.uid, selected.id);
        nextProj = { ...selected, scenes, sceneCount: scenes.length };
      } catch (err) {
        setBanner({
          type: 'error',
          message: err instanceof Error ? err.message : 'Could not load project scenes from cloud.',
        });
      } finally {
        setLoadingProjectId(null);
      }
    }

    const recovered = await recoverLocalMediaForProject(nextProj, user);
    nextProj = recovered.project;
    setProjects((prev) => prev.map((p) => (p.id === nextProj.id ? nextProj : p)));
    if (recovered.syncError) {
      setBanner({
        type: 'error',
        message: `Restored ${nextProj.scenes.length} scenes and ${recovered.recoveredClips} clips locally, but Firestore sync failed: ${recovered.syncError}`,
      });
    } else if (
      recovered.recoveredScenes > 0 ||
      recovered.recoveredClips > 0 ||
      recovered.recoveredFrames > 0
    ) {
      setBanner({
        type: 'success',
        message: `Restored ${nextProj.scenes.length} scenes, ${recovered.recoveredClips} video clip(s), and ${recovered.recoveredFrames} starting frame(s) and synced them to Firestore.`,
      });
    }

    setProject(nextProj);
    setEditingHeaderTitle(false);
    setHeaderTitleDraft('');
    lastSavedDigestRef.current = JSON.stringify(nextProj);
    setSaveState(recovered.syncError ? 'error' : user ? 'saved' : 'idle');
    setStudioView('project');
    setProjectTab('pipeline');
    setPipelineStage(nextProj.scenes.length > 0 ? 'review' : 'setup');
  };

  const handleRenameProject = async (targetProject: StudioProject, rawTitle: string) => {
    const cleanTitle = rawTitle.trim().slice(0, 200);
    if (!cleanTitle) {
      setBanner({ type: 'error', message: 'Project name cannot be empty.' });
      return;
    }
    if (cleanTitle === targetProject.title) return;

    const now = new Date().toISOString();
    try {
      const user = authUserRef.current;
      if (user) {
        if (cloudProjectIds.has(targetProject.id)) {
          await renameProjectInFirestore(targetProject.id, cleanTitle);
        } else {
          // Local draft not yet in Firestore — save full project with updated title
          await saveProjectToFirestore(user.uid, { ...targetProject, title: cleanTitle });
          setCloudProjectIds((prev) => {
            const next = new Set(prev);
            next.add(targetProject.id);
            return next;
          });
        }
      }

      // Sync local studio server store (non-blocking)
      await fetch(`/api/projects/${encodeURIComponent(targetProject.id)}`, {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ title: cleanTitle }),
      }).catch(() => undefined);

      setProjects((prev) =>
        prev.map((p) =>
          p.id === targetProject.id ? { ...p, title: cleanTitle, updatedAt: now } : p
        )
      );
      if (project.id === targetProject.id) {
        const updatedActive: StudioProject = { ...project, title: cleanTitle, updatedAt: now };
        setProject(updatedActive);
        lastSavedDigestRef.current = JSON.stringify(updatedActive);
        setSaveState('saved');
      }
      setBanner({
        type: 'success',
        message: `Renamed project to "${cleanTitle}".`,
      });
    } catch (err) {
      setBanner({
        type: 'error',
        message: err instanceof Error ? err.message : 'Could not rename project.',
      });
      throw err;
    }
  };

  const handleRequestDeleteProject = (e: React.MouseEvent, targetProject: StudioProject) => {
    e.stopPropagation();
    setPendingDeleteProject(targetProject);
  };

  const confirmDeleteProject = async () => {
    if (!pendingDeleteProject) return;
    const targetProject = pendingDeleteProject;
    setDeletingProject(true);

    // Immediately cancel any pending auto-save and mark project as deleted
    // so no in-flight or debounced save can ever recreate this local draft or cloud project.
    if (saveTimerRef.current) {
      window.clearTimeout(saveTimerRef.current);
      saveTimerRef.current = null;
    }
    deletedProjectIdsRef.current.add(targetProject.id);

    try {
      const serverDeleteRes = await fetch(
        `/api/projects/${encodeURIComponent(targetProject.id)}`,
        { method: 'DELETE' }
      );
      if (!serverDeleteRes.ok) {
        throw new Error('Could not delete project from local studio store.');
      }

      const user = authUserRef.current;
      if (user) {
        await deleteProjectFromFirestore(user.uid, targetProject.id);
      }

      setCloudProjectIds((prev) => {
        const next = new Set(prev);
        next.delete(targetProject.id);
        return next;
      });
      const remaining = projects.filter((p) => p.id !== targetProject.id);
      setProjects((prev) => prev.filter((p) => p.id !== targetProject.id));
      setPendingDeleteProject(null);

      if (project.id === targetProject.id) {
        lastSavedDigestRef.current = '';
        setSaveState('idle');
        if (remaining.length > 0) {
          setProject(remaining[0]);
          if (studioView === 'project') {
            await handleSelectProject(remaining[0], true);
          }
        } else {
          const globalChars = characters.filter((c) => !c.projectId);
          const castIds = globalChars.slice(0, 3).map((c) => c.id);
          setProject(createBlankProject(castIds, modelPrefs));
          setPipelineStage('setup');
          if (studioView === 'project') {
            setStudioView('dashboard');
          }
        }
      }
      setBanner({
        type: 'info',
        message: `Permanently deleted project "${targetProject.title}".`,
      });
    } catch (err) {
      deletedProjectIdsRef.current.delete(targetProject.id);
      setBanner({
        type: 'error',
        message: err instanceof Error ? err.message : 'Could not delete project.',
      });
    } finally {
      setDeletingProject(false);
    }
  };

  const handleCharacterSavedCloud = async (char: CharacterProfile) => {
    const user = authUserRef.current;
    if (user) {
      await upsertCharacterInFirestore(user.uid, char);
    }
    setCharacters((prev) => {
      const exists = prev.some((c) => c.id === char.id);
      return exists ? prev.map((c) => (c.id === char.id ? char : c)) : [char, ...prev];
    });
  };

  const handleCharacterDeletedCloud = async (charId: string) => {
    const user = authUserRef.current;
    if (user) {
      await deleteCharacterInFirestore(charId);
    }
    setCharacters((prev) => prev.filter((c) => c.id !== charId));
    if (
      projects.some((p) => p.id === project.id) &&
      project.castCharacterIds.includes(charId)
    ) {
      void persistProject({
        ...project,
        castCharacterIds: project.castCharacterIds.filter((id) => id !== charId),
      });
    }
  };

  const handleCharactersImportedCloud = async (imported: CharacterProfile[]) => {
    const user = authUserRef.current;
    if (!user) return;
    for (const char of imported) {
      await upsertCharacterInFirestore(user.uid, char);
    }
  };

  const updateModelPrefs = useCallback((patch: Partial<ModelPrefs>) => {
    setModelPrefs((prev) => {
      const next: ModelPrefs = { ...prev, ...patch };
      const imgOpt = getImageModelOption(next.imageModel);
      if (!imgOpt.resolutions.includes(next.imageSize)) {
        next.imageSize = imgOpt.defaultResolution;
      }
      try {
        if (typeof window !== 'undefined') {
          window.localStorage.setItem(MODEL_PREFS_STORAGE_KEY, JSON.stringify(next));
        }
      } catch {
        // Ignore storage errors
      }
      return next;
    });
  }, []);

  const activeAgentModel: AgentModelId =
    studioView === 'project' && isValidAgentModel(project.deliverables.agentModel)
      ? project.deliverables.agentModel
      : modelPrefs.agentModel;

  const activeDraftImageModel: ImageModelId =
    studioView === 'project' && isValidImageModel(project.deliverables.draftImageModel)
      ? project.deliverables.draftImageModel
      : modelPrefs.draftImageModel;

  const activeImageModel: ImageModelId =
    studioView === 'project' && isValidImageModel(project.deliverables.imageModel)
      ? project.deliverables.imageModel
      : modelPrefs.imageModel;

  const activeImageSize: ImageResolution = (() => {
    const opt = getImageModelOption(activeImageModel);
    const candidate =
      studioView === 'project' && isValidImageResolution(project.deliverables.imageSize)
        ? project.deliverables.imageSize
        : modelPrefs.imageSize;
    return opt.resolutions.includes(candidate) ? candidate : opt.defaultResolution;
  })();

  const activeVideoModel: VideoModelId =
    studioView === 'project' && isValidVideoModel(project.deliverables.videoModel)
      ? project.deliverables.videoModel
      : modelPrefs.videoModel;

  const activeVideoResolution: VideoResolution =
    studioView === 'project' && isValidVideoResolution(project.deliverables.resolution)
      ? project.deliverables.resolution
      : modelPrefs.videoResolution;

  const handleSelectAgentModel = (model: AgentModelId) => {
    updateModelPrefs({ agentModel: model });
    if (projects.some((p) => p.id === project.id) || studioView === 'project') {
      void persistProject({
        ...project,
        deliverables: {
          ...project.deliverables,
          agentModel: model,
        },
      });
    }
  };

  const handleSelectDraftImageModel = (model: ImageModelId) => {
    updateModelPrefs({ draftImageModel: model });
    if (projects.some((p) => p.id === project.id) || studioView === 'project') {
      void persistProject({
        ...project,
        deliverables: {
          ...project.deliverables,
          draftImageModel: model,
        },
      });
    }
  };

  const handleSelectImageModel = (model: ImageModelId, size?: ImageResolution) => {
    const opt = getImageModelOption(model);
    const resolvedSize: ImageResolution =
      size && opt.resolutions.includes(size)
        ? size
        : opt.resolutions.includes(activeImageSize)
          ? activeImageSize
          : opt.defaultResolution;
    updateModelPrefs({ imageModel: model, imageSize: resolvedSize });
    if (projects.some((p) => p.id === project.id) || studioView === 'project') {
      void persistProject({
        ...project,
        deliverables: {
          ...project.deliverables,
          imageModel: model,
          imageSize: resolvedSize,
        },
      });
    }
  };

  const handleSelectImageSize = (size: ImageResolution) => {
    const opt = getImageModelOption(activeImageModel);
    const resolvedSize = opt.resolutions.includes(size) ? size : opt.defaultResolution;
    updateModelPrefs({ imageSize: resolvedSize });
    if (projects.some((p) => p.id === project.id) || studioView === 'project') {
      void persistProject({
        ...project,
        deliverables: {
          ...project.deliverables,
          imageSize: resolvedSize,
        },
      });
    }
  };

  const handleSelectVideoProfile = (model: VideoModelId, resolution: VideoResolution) => {
    updateModelPrefs({ videoModel: model, videoResolution: resolution });
    if (projects.some((p) => p.id === project.id) || studioView === 'project') {
      void persistProject({
        ...project,
        deliverables: {
          ...project.deliverables,
          videoModel: model,
          resolution,
        },
      });
    }
  };

  const estimate = useMemo(
    () => calculateProjectEstimate(project.scenes, project.deliverables, 0),
    [project.scenes, project.deliverables]
  );

  // Per-project credit budget cap (null = unlimited / no cap)
  const projectCreditBudget =
    typeof project.creditBudget === 'number' && project.creditBudget > 0
      ? Math.round(project.creditBudget)
      : null;

  const projectSpentCredits = useMemo(
    () =>
      ledger
        .filter((item) => item.projectId === project.id)
        .reduce((sum, item) => sum + (Number(item.credits) || 0), 0),
    [ledger, project.id]
  );

  const projectBudgetRemaining =
    projectCreditBudget !== null
      ? Math.max(0, projectCreditBudget - projectSpentCredits)
      : null;

  const handleUpdateProjectCreditBudget = (nextBudget: number | null) => {
    const clean =
      typeof nextBudget === 'number' && Number.isFinite(nextBudget) && nextBudget > 0
        ? Math.round(nextBudget)
        : null;
    void persistProject({ ...project, creditBudget: clean });
  };

  // Global Vault characters (reusable across all projects, zero project affiliation)
  const globalCharacters = useMemo(
    () => characters.filter((c) => !c.projectId),
    [characters]
  );

  // Characters eligible for the currently opened project: Global Vault + project-specific characters
  const projectAvailableCharacters = useMemo(
    () => characters.filter((c) => !c.projectId || c.projectId === project.id),
    [characters, project.id]
  );

  const projectLedger = useMemo(
    () => ledger.filter((item) => item.projectId === project.id),
    [ledger, project.id]
  );

  // Audio upload handler
  const handleAudioUpload = async (file: File | null) => {
    if (!file) return;
    setUploadingAudio(true);
    setBanner(null);
    try {
      const formData = new FormData();
      formData.append('audio', file);
      const res = await fetch('/api/audio/upload', {
        method: 'POST',
        headers: { Accept: 'application/json' },
        body: formData,
      });
      const data = await parseJsonResponse<{ audio: AudioAsset }>(res);

      const audioAsset: AudioAsset = data.audio;
      const baseTitle = file.name.replace(/\.[^.]+$/, '').replace(/[_-]+/g, ' ');
      const updated: StudioProject = {
        ...project,
        title: project.audio ? project.title : baseTitle || project.title,
        entryMethod: 'from_song',
        productionFlow: 'song_lyrics',
        audio: audioAsset,
        scenes: [],
        approvedForGeneration: false,
      };
      await persistProject(updated, true);
      setBanner({
        type: 'success',
        message: `Loaded "${audioAsset.originalName}" (${formatTimecode(audioAsset.durationSec)}). Click "Transcribe Song with Durations" to extract timed lyrics, then recommend scenes.`,
      });
    } catch (err) {
      setBanner({
        type: 'error',
        message: err instanceof Error ? err.message : 'Audio upload failed.',
      });
    } finally {
      setUploadingAudio(false);
    }
  };

  // Build Local Beat-Grid Timeline (0 credits, instant)
  const handleBuildLocalBeatGrid = async () => {
    if (!project.audio) {
      setBanner({
        type: 'error',
        message: 'Upload a nursery rhyme audio file first.',
      });
      return;
    }
    setAnalyzing(true);
    setBanner(null);
    try {
      const res = await fetch(`/api/projects/${project.id}/analyze`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          mode: 'local_grid',
          audio: project.audio,
          concept: project.concept,
          visualStyle: project.visualStyle,
          vocalMode: project.vocalMode || 'mixed',
          castCharacterIds: project.castCharacterIds,
          characters: projectAvailableCharacters,
          title: project.title,
        }),
      });
      const data = await res.json();
      if (!res.ok) throw new Error(data.error || 'Beat-grid timeline builder failed.');

      let builtScenes: ScenePlan[] = data.scenes || [];
      let appliedScriptCount = 0;

      if (project.scriptText && project.scriptText.trim().length > 0 && builtScenes.length > 0) {
        const castChars = projectAvailableCharacters.filter((c) =>
          project.castCharacterIds.includes(c.id)
        );
        const parsed = parseAndApplyScriptToScenes(
          project.scriptText,
          builtScenes,
          project.audio.durationSec || 32,
          castChars.length > 0 ? castChars : projectAvailableCharacters,
          project.vocalMode || 'mixed'
        );
        if (parsed.appliedCount > 0) {
          builtScenes = parsed.scenes;
          appliedScriptCount = parsed.appliedCount;
        }
      }

      const updated: StudioProject = {
        ...project,
        scenes: builtScenes,
        approvedForGeneration: false,
      };
      await persistProject(updated, true);
      setPipelineStage('review');
      setBanner({
        type: 'success',
        message:
          appliedScriptCount > 0
            ? `Built ${builtScenes.length}-scene local beat-grid timeline (0 credits) and applied your Lyrics & Script to ${appliedScriptCount} scenes. Review and confirm each scene below.`
            : `Built ${builtScenes.length}-scene local beat-grid timeline (0 credits). Review and confirm each scene, then generate starting frames.`,
      });
    } catch (err) {
      setBanner({
        type: 'error',
        message: err instanceof Error ? err.message : 'Beat-grid timeline builder failed.',
      });
    } finally {
      setAnalyzing(false);
    }
  };

  // Project-Wise Low-Cost Director Agent (All Scenes or Single Scene + Persistent Project Memory)
  const handleAgentDirect = async (
    scope: 'all' | 'single',
    targetSceneId?: string,
    customInstruction?: string
  ) => {
    if (project.scenes.length === 0) return;
    const selectedAgent = project.deliverables.agentModel || modelPrefs.agentModel;
    const needed = getAgentModelCredits(selectedAgent, scope);
    if (projectBudgetRemaining !== null && projectBudgetRemaining < needed) {
      setBanner({
        type: 'error',
        message: `Project Director Agent requires ${needed} credits, but only ${projectBudgetRemaining} credits remain in "${project.title}"'s budget.`,
      });
      return;
    }

    setIsAgentDirecting(true);
    setAgentDirectingSceneId(scope === 'single' ? targetSceneId || null : null);
    setGenerationStatusMsg(
      scope === 'single'
        ? `Project Director Agent (${selectedAgent}) refining scene using Project Memory File...`
        : `Project Director Agent (${selectedAgent}) directing all ${project.scenes.length} scenes & updating Project Memory File...`
    );
    setBanner(null);

    try {
      const res = await fetch(`/api/projects/${encodeURIComponent(project.id)}/agent-direct`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          scope,
          targetSceneId,
          customInstruction,
          agentModel: selectedAgent,
          project: {
            id: project.id,
            title: project.title,
            concept: project.concept,
            visualStyle: project.visualStyle,
            targetAge: project.targetAge,
            vocalMode: project.vocalMode || 'mixed',
            castCharacterIds: project.castCharacterIds,
            agentMemory: project.agentMemory || null,
          },
          scenes: project.scenes,
          characters: projectAvailableCharacters,
        }),
      });
      const data = await parseJsonResponse<{
        scenes: ScenePlan[];
        agentMemory: ProjectMemory;
        agentNotes?: string;
        modelUsed?: string;
        creditsUsed?: number;
      }>(res);

      const updated: StudioProject = {
        ...project,
        scenes: data.scenes || project.scenes,
        agentMemory: data.agentMemory || project.agentMemory,
        approvedForGeneration: false,
      };
      await persistProject(updated, true);
      await refreshLedger();
      setBanner({
        type: 'success',
        message:
          data.agentNotes ||
          `Project Director Agent (${data.modelUsed || selectedAgent}) updated ${
            scope === 'single' ? 'scene' : 'all scenes'
          } & Project Memory.`,
      });
    } catch (err) {
      setBanner({
        type: 'error',
        message: err instanceof Error ? err.message : 'Project Director Agent failed.',
      });
    } finally {
      setIsAgentDirecting(false);
      setAgentDirectingSceneId(null);
      setGenerationStatusMsg(null);
    }
  };

  const handleUpdateAgentMemory = (nextMemory: ProjectMemory) => {
    void persistProject({ ...project, agentMemory: nextMemory });
  };

  const handleChangeEntryMethod = (method: EntryMethod) => {
    const nextFlow: ProductionFlow =
      method === 'from_song' ? 'song_lyrics' : project.productionFlow || 'song_lyrics';
    void persistProject({
      ...project,
      entryMethod: method,
      productionFlow: nextFlow,
    });
  };

  const handleChangeProductionFlow = (flow: ProductionFlow) => {
    void persistProject({
      ...project,
      productionFlow: flow,
      deliverables:
        flow === 'story_voiceover'
          ? { ...project.deliverables, enableChorusReuse: false }
          : project.deliverables,
    });
  };

  const handleUpdateScriptText = (text: string, detectedFlow?: ProductionFlow) => {
    const nextFlow = detectedFlow || project.productionFlow || 'song_lyrics';
    void persistProject({
      ...project,
      scriptText: text,
      productionFlow: nextFlow,
      deliverables:
        nextFlow === 'story_voiceover'
          ? { ...project.deliverables, enableChorusReuse: false }
          : project.deliverables,
    });
  };

  const handleUpdateTranscriptText = (text: string) => {
    void persistProject({ ...project, transcriptText: text });
  };

  const handleGenerateScriptWithAI = async (docType: ScriptDocType, userNotes?: string) => {
    const selectedAgent = project.deliverables.agentModel || modelPrefs.agentModel;
    const needed = getAgentModelCredits(selectedAgent, 'all');
    if (projectBudgetRemaining !== null && projectBudgetRemaining < needed) {
      setBanner({
        type: 'error',
        message: `AI Script Writer requires ${needed} credits, exceeding remaining budget (${projectBudgetRemaining} credits).`,
      });
      return;
    }

    setIsGeneratingScript(true);
    setBanner(null);
    setGenerationStatusMsg(
      `Drafting ${docType === 'storyscript' ? 'Story Script' : 'Song Lyrics'} with ${selectedAgent}...`
    );
    try {
      const res = await fetch(`/api/projects/${encodeURIComponent(project.id)}/generate-script`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          agentModel: selectedAgent,
          docType,
          userNotes: userNotes || '',
          project: {
            title: project.title,
            concept: project.concept,
            visualStyle: project.visualStyle,
            targetAge: project.targetAge,
            vocalMode: project.vocalMode || 'mixed',
            castCharacterIds: project.castCharacterIds,
          },
          characters: projectAvailableCharacters,
        }),
      });
      const data = await parseJsonResponse<{
        scriptText: string;
        docType: ScriptDocType;
        modelUsed: string;
        creditsUsed: number;
      }>(res);

      const nextFlow: ProductionFlow =
        docType === 'storyscript' ? 'story_voiceover' : 'song_lyrics';
      await persistProject(
        {
          ...project,
          scriptText: data.scriptText,
          productionFlow: nextFlow,
          deliverables:
            nextFlow === 'story_voiceover'
              ? { ...project.deliverables, enableChorusReuse: false }
              : project.deliverables,
        },
        true
      );
      await refreshLedger();
      setBanner({
        type: 'success',
        message:
          docType === 'storyscript'
            ? `Drafted duration-free Story Script (${data.modelUsed}). Review or edit it, then click "Generate Voice-Over from Story Script".`
            : `Drafted duration-free Song Lyrics (${data.modelUsed}). Review or edit them, then click "Generate Song from Lyrics".`,
      });
    } catch (err) {
      setBanner({
        type: 'error',
        message: err instanceof Error ? err.message : 'AI script generation failed.',
      });
    } finally {
      setIsGeneratingScript(false);
      setGenerationStatusMsg(null);
    }
  };

  // Flow 1: Generate Song from Song Lyrics via Lyria
  const handleGenerateSongFromLyrics = async (options: {
    songLength: 'clip_30s' | 'full_track';
    musicStyle?: string;
  }) => {
    const needed = options.songLength === 'full_track' ? 12 : 6;
    if (projectBudgetRemaining !== null && projectBudgetRemaining < needed) {
      setBanner({
        type: 'error',
        message: `Song generation requires ${needed} credits, exceeding remaining budget (${projectBudgetRemaining} credits).`,
      });
      return;
    }

    setIsGeneratingAudio(true);
    setBanner(null);
    setGenerationStatusMsg(
      options.songLength === 'full_track'
        ? 'Composing full-length song from lyrics with Lyria Pro...'
        : 'Composing 30s song from lyrics with Lyria Clip...'
    );
    try {
      const res = await fetch(`/api/projects/${encodeURIComponent(project.id)}/generate-song`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          scriptText: project.scriptText || '',
          songLength: options.songLength,
          musicStyle: options.musicStyle,
          title: project.title,
          targetAge: project.targetAge,
        }),
      });
      const data = await parseJsonResponse<{
        audio: AudioAsset;
        modelUsed: string;
        creditsUsed: number;
      }>(res);

      await persistProject(
        {
          ...project,
          productionFlow: 'song_lyrics',
          entryMethod: 'from_script',
          audio: data.audio,
          approvedForGeneration: false,
        },
        true
      );
      await refreshLedger();
      setBanner({
        type: 'success',
        message: `Generated song (${formatTimecode(data.audio.durationSec)}, ${data.modelUsed}). Preview it below, then click "Recommend Scenes with Timelines & Prompts".`,
      });
    } catch (err) {
      setBanner({
        type: 'error',
        message: err instanceof Error ? err.message : 'Song generation failed.',
      });
    } finally {
      setIsGeneratingAudio(false);
      setGenerationStatusMsg(null);
    }
  };

  // Flow 2: Generate Voice-Over from Story Script via Gemini 3.8 TTS
  const handleGenerateVoiceOverFromScript = async (options: {
    voiceName: string;
    secondaryVoiceName: string;
    narrationStyle?: string;
    multiSpeaker: boolean;
  }) => {
    const needed = options.multiSpeaker ? 4 : 2;
    if (projectBudgetRemaining !== null && projectBudgetRemaining < needed) {
      setBanner({
        type: 'error',
        message: `Voice-over generation requires ${needed} credits, exceeding remaining budget (${projectBudgetRemaining} credits).`,
      });
      return;
    }

    setIsGeneratingAudio(true);
    setBanner(null);
    setGenerationStatusMsg('Generating story voice-over with Gemini 3.8 TTS...');
    try {
      const res = await fetch(
        `/api/projects/${encodeURIComponent(project.id)}/generate-voiceover`,
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            scriptText: project.scriptText || '',
            voiceName: options.voiceName,
            secondaryVoiceName: options.secondaryVoiceName,
            narrationStyle: options.narrationStyle,
            multiSpeaker: options.multiSpeaker,
            title: project.title,
          }),
        }
      );
      const data = await parseJsonResponse<{
        audio: AudioAsset;
        speakersUsed: string[];
        modelUsed: string;
        creditsUsed: number;
      }>(res);

      await persistProject(
        {
          ...project,
          productionFlow: 'story_voiceover',
          entryMethod: 'from_script',
          audio: data.audio,
          deliverables: { ...project.deliverables, enableChorusReuse: false },
          approvedForGeneration: false,
        },
        true
      );
      await refreshLedger();
      setBanner({
        type: 'success',
        message: `Generated story voice-over (${formatTimecode(data.audio.durationSec)}, ${data.modelUsed}). Listen below, then click "Recommend Scenes with Timelines & Prompts".`,
      });
    } catch (err) {
      setBanner({
        type: 'error',
        message: err instanceof Error ? err.message : 'Voice-over generation failed.',
      });
    } finally {
      setIsGeneratingAudio(false);
      setGenerationStatusMsg(null);
    }
  };

  // Entry 2: Transcribe Uploaded Song with Exact Durations (Song & Lyrics Flow Only)
  const handleTranscribeUploadedSong = async () => {
    if (!project.audio) {
      setBanner({ type: 'error', message: 'Upload a song audio file first.' });
      return;
    }
    if (projectBudgetRemaining !== null && projectBudgetRemaining < 2) {
      setBanner({
        type: 'error',
        message: `Song transcription requires 2 credits, exceeding remaining budget (${projectBudgetRemaining} credits).`,
      });
      return;
    }

    setIsTranscribingSong(true);
    setBanner(null);
    setGenerationStatusMsg('Transcribing song lyrics & aligning timestamps with gemini-3.5-transcribe...');
    try {
      const res = await fetch(
        `/api/projects/${encodeURIComponent(project.id)}/transcribe-song`,
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            audio: project.audio,
            title: project.title,
          }),
        }
      );
      const data = await parseJsonResponse<{
        transcriptText: string;
        segments: Array<{ startSec: number; endSec: number; text: string }>;
        modelUsed: string;
        creditsUsed: number;
      }>(res);

      await persistProject(
        {
          ...project,
          productionFlow: 'song_lyrics',
          entryMethod: 'from_song',
          transcriptText: data.transcriptText,
        },
        true
      );
      await refreshLedger();
      setBanner({
        type: 'success',
        message: `Transcribed ${data.segments.length} timed song sections (${data.modelUsed}). Review the timestamps, then click "Recommend Scenes with Timelines & Prompts".`,
      });
    } catch (err) {
      setBanner({
        type: 'error',
        message: err instanceof Error ? err.message : 'Song transcription failed.',
      });
    } finally {
      setIsTranscribingSong(false);
      setGenerationStatusMsg(null);
    }
  };

  // Dual-Flow AI Scene Recommender -> Handover to Timeline Review & Approval
  const handleRecommendScenesWithAI = async () => {
    const activeFlow: ProductionFlow = project.productionFlow || 'song_lyrics';
    if (!project.audio) {
      setBanner({
        type: 'error',
        message:
          activeFlow === 'story_voiceover'
            ? 'Generate your story voice-over audio first before recommending scenes.'
            : 'Upload or generate your song audio first before recommending scenes.',
      });
      return;
    }
    const selectedAgent = project.deliverables.agentModel || modelPrefs.agentModel;
    const needed = getAgentModelCredits(selectedAgent, 'all');
    if (projectBudgetRemaining !== null && projectBudgetRemaining < needed) {
      setBanner({
        type: 'error',
        message: `Scene recommendation requires ${needed} credits, exceeding remaining budget (${projectBudgetRemaining} credits).`,
      });
      return;
    }

    setIsRecommendingScenes(true);
    setBanner(null);
    setGenerationStatusMsg(
      activeFlow === 'story_voiceover'
        ? 'Recommending Story Script & Voice-Over scenes with timelines, visual prompts & animations...'
        : 'Recommending Song & Lyrics scenes with timelines, visual prompts & animations...'
    );
    try {
      const res = await fetch(
        `/api/projects/${encodeURIComponent(project.id)}/recommend-scenes`,
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            productionFlow: activeFlow,
            audio: project.audio,
            scriptText: project.scriptText || '',
            transcriptText: project.transcriptText || '',
            concept: project.concept,
            visualStyle: project.visualStyle,
            targetAge: project.targetAge,
            vocalMode: project.vocalMode || 'mixed',
            castCharacterIds: project.castCharacterIds,
            characters: projectAvailableCharacters,
            title: project.title,
            agentModel: selectedAgent,
          }),
        }
      );
      const data = await parseJsonResponse<{
        scenes: ScenePlan[];
        agentMemory: ProjectMemory;
        modelUsed: string;
        creditsUsed: number;
      }>(res);

      await persistProject(
        {
          ...project,
          scenes: data.scenes,
          agentMemory: data.agentMemory,
          approvedForGeneration: false,
        },
        true
      );
      await refreshLedger();
      setPipelineStage('review');
      setBanner({
        type: 'success',
        message: `Recommended ${data.scenes.length} timed scenes with visual & animation prompts (${data.modelUsed}). Validate each scene, generate low-res draft frames, and checkout when ready.`,
      });
    } catch (err) {
      setBanner({
        type: 'error',
        message: err instanceof Error ? err.message : 'AI scene recommendation failed.',
      });
    } finally {
      setIsRecommendingScenes(false);
      setGenerationStatusMsg(null);
    }
  };

  // Starting Frame Generator (Low-Res Draft for Cheap Reprompting OR Final High-Res Frame)
  const generateSingleFrameInternal = async (
    workingProject: StudioProject,
    scene: ScenePlan,
    tier: 'draft' | 'final',
    options?: { repromptInstruction?: string; useCurrentFrameAsBase?: boolean }
  ): Promise<StudioProject> => {
    const idx = workingProject.scenes.findIndex((s) => s.id === scene.id);
    const previousScene = idx > 0 ? workingProject.scenes[idx - 1] : null;
    const modelId =
      tier === 'draft'
        ? workingProject.deliverables.draftImageModel || modelPrefs.draftImageModel
        : workingProject.deliverables.imageModel || modelPrefs.imageModel;
    const opt = getImageModelOption(modelId);
    const imageSize: ImageResolution =
      tier === 'final' &&
      workingProject.deliverables.imageSize &&
      opt.resolutions.includes(workingProject.deliverables.imageSize)
        ? workingProject.deliverables.imageSize
        : opt.defaultResolution;

    setGeneratingFrameSceneId(scene.id);
    setGeneratingFrameTier(tier);
    setGenerationStatusMsg(
      tier === 'draft'
        ? `Generating low-res draft starting frame for Scene ${scene.index} (${modelId})...`
        : `Rendering final ${imageSize} starting frame for Scene ${scene.index} (${modelId})...`
    );

    const res = await fetch(`/api/projects/${encodeURIComponent(workingProject.id)}/generate-frame`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        tier,
        scene,
        previousScene,
        aspectRatio: '16:9',
        imageModel: modelId,
        imageSize,
        repromptInstruction: options?.repromptInstruction,
        useCurrentFrameAsBase: options?.useCurrentFrameAsBase,
        visualStyle: workingProject.visualStyle,
        projectTitle: workingProject.title,
        agentMemory: workingProject.agentMemory || null,
        characters: projectAvailableCharacters,
      }),
    });
    const data = await parseJsonResponse<{
      frameUrl: string;
      tier: 'draft' | 'final';
      modelUsed: string;
      imageSize: string;
      creditsUsed: number;
    }>(res);

    const updatedScenes = workingProject.scenes.map((sc) => {
      if (sc.id !== scene.id) return sc;
      if (tier === 'draft') {
        return {
          ...sc,
          draftFrameUrl: data.frameUrl,
          draftFrameStatus: 'ready' as const,
          draftFrameModel: data.modelUsed,
          repromptHistoryCount: options?.repromptInstruction
            ? (sc.repromptHistoryCount || 0) + 1
            : sc.repromptHistoryCount || 0,
        };
      }
      return {
        ...sc,
        finalFrameUrl: data.frameUrl,
        finalFrameStatus: 'ready' as const,
        finalFrameModel: data.modelUsed,
        finalFrameSize: data.imageSize,
      };
    });

    const nextProj: StudioProject = { ...workingProject, scenes: updatedScenes };
    await persistProject(nextProj, true);
    await refreshLedger();
    return nextProj;
  };

  const handleGenerateFrame = async (
    scene: ScenePlan,
    tier: 'draft' | 'final',
    options?: { repromptInstruction?: string; useCurrentFrameAsBase?: boolean }
  ) => {
    const modelId =
      tier === 'draft'
        ? project.deliverables.draftImageModel || modelPrefs.draftImageModel
        : project.deliverables.imageModel || modelPrefs.imageModel;
    const opt = getImageModelOption(modelId);
    const size =
      project.deliverables.imageSize && opt.resolutions.includes(project.deliverables.imageSize)
        ? project.deliverables.imageSize
        : opt.defaultResolution;
    const needed =
      tier === 'draft' ? getDraftFrameCredits(modelId) : getImageModelCredits(modelId, size);

    if (projectBudgetRemaining !== null && projectBudgetRemaining < needed) {
      setBanner({
        type: 'error',
        message: `Starting frame requires ${needed} credits, exceeding remaining budget (${projectBudgetRemaining} credits).`,
      });
      return;
    }

    setBanner(null);
    try {
      await generateSingleFrameInternal(project, scene, tier, options);
      setBanner({
        type: 'success',
        message:
          tier === 'draft'
            ? `Scene ${scene.index} low-res draft starting frame ready. Reprompt to adjust or upgrade to Final Frame when confident.`
            : `Scene ${scene.index} final high-res starting frame (${size}) locked and ready for video clip generation.`,
      });
    } catch (err) {
      setBanner({
        type: 'error',
        message: err instanceof Error ? err.message : 'Starting frame generation failed.',
      });
    } finally {
      setGeneratingFrameSceneId(null);
      setGeneratingFrameTier(null);
      setGenerationStatusMsg(null);
    }
  };

  const handleGenerateAllFrames = async (tier: 'draft' | 'final') => {
    const unconfirmedCount = project.scenes.filter((s) => !s.sceneApproved).length;
    if (unconfirmedCount > 0) {
      setBanner({
        type: 'info',
        message: `Confirm all scenes first (${unconfirmedCount} remaining) before generating all starting frames.`,
      });
      return;
    }

    const eligible = project.scenes.filter(
      (s) =>
        !(project.deliverables.enableChorusReuse && s.reuseSourceSceneId) &&
        !s.extendPreviousScene
    );
    if (eligible.length === 0) return;

    const modelId =
      tier === 'draft'
        ? project.deliverables.draftImageModel || modelPrefs.draftImageModel
        : project.deliverables.imageModel || modelPrefs.imageModel;
    const opt = getImageModelOption(modelId);
    const size =
      project.deliverables.imageSize && opt.resolutions.includes(project.deliverables.imageSize)
        ? project.deliverables.imageSize
        : opt.defaultResolution;
    const perFrame =
      tier === 'draft' ? getDraftFrameCredits(modelId) : getImageModelCredits(modelId, size);
    const totalNeeded = eligible.length * perFrame;

    if (projectBudgetRemaining !== null && projectBudgetRemaining < totalNeeded) {
      setBanner({
        type: 'error',
        message: `Generating ${eligible.length} ${tier} starting frames requires ${totalNeeded} credits, exceeding remaining budget (${projectBudgetRemaining} credits).`,
      });
      return;
    }

    setBatchFramesBusy(tier);
    setBanner(null);
    let working = project;
    try {
      for (const sc of eligible) {
        const latestScene = working.scenes.find((item) => item.id === sc.id) || sc;
        working = await generateSingleFrameInternal(working, latestScene, tier);
      }
      setBanner({
        type: 'success',
        message:
          tier === 'draft'
            ? `Generated ${eligible.length} low-res draft starting frames. Inspect and reprompt any scene before upgrading to final frames.`
            : `Generated ${eligible.length} final high-res starting frames (${size}). You are ready to generate video clips scene-by-scene or all at once.`,
      });
    } catch (err) {
      setBanner({
        type: 'error',
        message: err instanceof Error ? err.message : 'Batch starting frame generation halted.',
      });
    } finally {
      setBatchFramesBusy(null);
      setGeneratingFrameSceneId(null);
      setGeneratingFrameTier(null);
      setGenerationStatusMsg(null);
    }
  };

  const handleUpdateVocalMode = (nextMode: VocalMode, applyToExistingScenes = false) => {
    const castChars = characters.filter((c) => project.castCharacterIds.includes(c.id));
    const leadSinger =
      castChars.find((c) => c.role === 'Lead Singer') ||
      castChars.find((c) => c.role === 'Lead Character') ||
      castChars[0] ||
      null;

    if (!applyToExistingScenes || project.scenes.length === 0) {
      persistProject({ ...project, vocalMode: nextMode });
      return;
    }

    const updatedScenes = project.scenes.map((sc) => {
      if (sc.sectionType === 'Opening Music' || sc.lipSyncIntensity === 'reaction_only') {
        return sc;
      }
      if (nextMode === 'offscreen_singer') {
        return {
          ...sc,
          lipSyncIntensity: 'action_response' as const,
          singingCharacterId: null,
        };
      }
      if (nextMode === 'onscreen_characters') {
        const singerId =
          sc.singingCharacterId && sc.characterIds.includes(sc.singingCharacterId)
            ? sc.singingCharacterId
            : leadSinger && sc.characterIds.includes(leadSinger.id)
              ? leadSinger.id
              : sc.characterIds[0] || leadSinger?.id || null;
        return {
          ...sc,
          lipSyncIntensity: 'full_singing' as const,
          singingCharacterId: singerId,
        };
      }
      return sc;
    });

    persistProject({
      ...project,
      vocalMode: nextMode,
      scenes: updatedScenes,
      approvedForGeneration: false,
    });
  };

  // Scene mutations inside review gate
  const handleUpdateScene = (sceneId: string, patch: Partial<ScenePlan>) => {
    const nextScenes = project.scenes.map((sc) =>
      sc.id === sceneId ? { ...sc, ...patch } : sc
    );
    persistProject({ ...project, scenes: nextScenes, approvedForGeneration: false });
  };

  const handleReplaceScenes = (nextScenes: ScenePlan[]) => {
    persistProject({ ...project, scenes: nextScenes, approvedForGeneration: false });
  };

  const handleAddScene = () => {
    const audioDur = Math.max(6, Math.round(project.audio?.durationSec || 32));
    const castChars = characters.filter((c) => project.castCharacterIds.includes(c.id));
    const vocalMode = project.vocalMode || 'mixed';
    const lead = project.castCharacterIds[0] || projectAvailableCharacters[0]?.id || '';
    const hasLeadSinger = castChars.some((c) => c.role === 'Lead Singer');
    const useOffscreenAction =
      vocalMode === 'offscreen_singer' || (vocalMode === 'mixed' && !hasLeadSinger);
    const last = project.scenes[project.scenes.length - 1];

    // If existing scenes already reach the end of audio, split the longest scene in half so total duration stays synced
    if (last && last.endSec >= audioDur - 1) {
      let splitIdx = project.scenes.length - 1;
      for (let i = 0; i < project.scenes.length; i++) {
        if (project.scenes[i].durationSec > project.scenes[splitIdx].durationSec) {
          splitIdx = i;
        }
      }
      const target = project.scenes[splitIdx];
      if (target && target.durationSec >= 4) {
        const mid = target.startSec + Math.floor(target.durationSec / 2);
        const firstHalf: ScenePlan = {
          ...target,
          endSec: mid,
          durationSec: mid - target.startSec,
        };
        const secondHalf: ScenePlan = {
          ...target,
          id: `scene_${Date.now().toString(36)}`,
          title: `Scene ${project.scenes.length + 1}`,
          startSec: mid,
          endSec: target.endSec,
          durationSec: target.endSec - mid,
          clip16x9Url: null,
          clip9x16Url: null,
          status16x9: 'pending',
          status9x16: 'pending',
          reuseSourceSceneId: null,
        };
        const nextNormalized = normalizeFollowingScenes(
          [
            ...project.scenes.slice(0, splitIdx),
            firstHalf,
            secondHalf,
            ...project.scenes.slice(splitIdx + 1),
          ],
          splitIdx,
          castChars,
          vocalMode
        );
        const next = readjustPromptsForTimelineChange(project.scenes, nextNormalized);
        persistProject({ ...project, scenes: next, approvedForGeneration: false });
        return;
      }
    }

    const startSec = last ? last.endSec : 0;
    const dur = Math.max(3, Math.min(8, audioDur - startSec || 8));
    const idx = project.scenes.length + 1;
    const created: ScenePlan = {
      id: `scene_${Date.now().toString(36)}`,
      index: idx,
      title: `Scene ${idx}`,
      startSec,
      endSec: startSec + dur,
      durationSec: dur,
      lyrics: '',
      sectionType: 'Verse',
      characterIds: lead ? [lead] : [],
      singingCharacterId: useOffscreenAction ? null : lead || null,
      lipSyncIntensity: useOffscreenAction ? 'action_response' : 'full_singing',
      visualPrompt: project.concept || 'Cozy nursery rhyme storybook scene',
      cameraMotion: 'Smooth medium shot',
      isRecommendedShort: false,
      shortReason: 'Added manually',
      includeInShort: false,
      reuseSourceSceneId: null,
      clip16x9Url: null,
      clip9x16Url: null,
      status16x9: 'pending',
      status9x16: 'pending',
    };
    const nextWithCreated = normalizeFollowingScenes(
      [...project.scenes, created],
      Math.max(0, project.scenes.length - 1),
      castChars,
      vocalMode
    );
    persistProject({
      ...project,
      scenes: nextWithCreated,
      approvedForGeneration: false,
    });
  };

  const handleRequestDeleteScene = (sceneId: string) => {
    if (project.scenes.length <= 1) return;
    const target = project.scenes.find((s) => s.id === sceneId) || null;
    if (target) setPendingDeleteScene(target);
  };

  const confirmDeleteScene = () => {
    if (!pendingDeleteScene) return;
    const sceneId = pendingDeleteScene.id;
    const idx = project.scenes.findIndex((s) => s.id === sceneId);
    setPendingDeleteScene(null);
    if (idx === -1 || project.scenes.length <= 1) return;
    const removed = project.scenes[idx];
    const remaining = project.scenes.filter((s) => s.id !== sceneId).map((s) => ({ ...s }));

    // Heal timeline gap so audio stays 100% covered without empty holes
    if (idx > 0) {
      const prev = remaining[idx - 1];
      prev.endSec = removed.endSec;
      prev.durationSec = prev.endSec - prev.startSec;
    } else if (remaining.length > 0) {
      remaining[0].startSec = 0;
      remaining[0].durationSec = remaining[0].endSec - remaining[0].startSec;
    }

    const normalized = normalizeFollowingScenes(
      remaining,
      Math.max(0, idx - 1),
      characters.filter((c) => project.castCharacterIds.includes(c.id)),
      project.vocalMode || 'mixed'
    );
    const readjusted = readjustPromptsForTimelineChange(project.scenes, normalized);
    persistProject({ ...project, scenes: readjusted, approvedForGeneration: false });
  };

  const handleUpdateDeliverables = (patch: Partial<OutputDeliverables>) => {
    if (
      patch.agentModel ||
      patch.draftImageModel ||
      patch.resolution ||
      patch.videoModel ||
      patch.imageModel ||
      patch.imageSize
    ) {
      updateModelPrefs({
        ...(patch.agentModel ? { agentModel: patch.agentModel } : {}),
        ...(patch.draftImageModel ? { draftImageModel: patch.draftImageModel } : {}),
        ...(patch.resolution ? { videoResolution: patch.resolution } : {}),
        ...(patch.videoModel ? { videoModel: patch.videoModel } : {}),
        ...(patch.imageModel ? { imageModel: patch.imageModel } : {}),
        ...(patch.imageSize ? { imageSize: patch.imageSize } : {}),
      });
    }
    persistProject({
      ...project,
      deliverables: { ...project.deliverables, ...patch },
    });
  };

  const handleToggleCast = (charId: string) => {
    const exists = project.castCharacterIds.includes(charId);
    const nextCast = exists
      ? project.castCharacterIds.filter((id) => id !== charId)
      : [...project.castCharacterIds, charId];
    persistProject({ ...project, castCharacterIds: nextCast });
  };

  // Assemble master MP4 via real server-side FFmpeg
  const handleAssemble = async (
    format: AspectRatioTarget,
    options?: { allowAnimaticFallback?: boolean; shortsModeOverride?: ShortsMode },
    projectOverride?: StudioProject
  ) => {
    const targetProject = projectOverride || project;
    if (!targetProject.audio) {
      setBanner({ type: 'error', message: 'Upload or load audio before rendering.' });
      return;
    }

    setIsAssembling(true);
    setBanner(null);
    try {
      const res = await fetch(`/api/projects/${targetProject.id}/assemble`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          format,
          audio: targetProject.audio,
          scenes: targetProject.scenes,
          characters: projectAvailableCharacters,
          burnSubtitles: targetProject.deliverables.burnSubtitles,
          upscale1080p: targetProject.deliverables.upscaleTo1080pWithFfmpeg,
          allowAnimaticFallback: Boolean(options?.allowAnimaticFallback),
          shortsMode: options?.shortsModeOverride || targetProject.deliverables.shortsMode,
        }),
      });
      const data = await res.json();
      if (!res.ok) throw new Error(data.error || 'FFmpeg assembly failed.');

      const updated: StudioProject = {
        ...targetProject,
        outputs: {
          ...targetProject.outputs,
          ...(format === '16:9' ? { long16x9: data.output } : { short9x16: data.output }),
        },
      };
      await persistProject(updated, true, true);
      setStudioView('project');
      setProjectTab('exports');
      setBanner({
        type: 'success',
        message: `${format} MP4 rendered and synced to your exact audio track. Ready to play or download.`,
      });
    } catch (err) {
      setBanner({
        type: 'error',
        message: err instanceof Error ? err.message : 'Video assembly failed.',
      });
    } finally {
      setIsAssembling(false);
    }
  };

  // Generate single scene clip via Gemini Omni Flash (Starting Frame Lock + Continuous Previous-Scene Extension)
  const generateSingleSceneClip = async (
    workingProject: StudioProject,
    scene: ScenePlan,
    ratio: AspectRatioTarget
  ): Promise<StudioProject> => {
    const idx = workingProject.scenes.findIndex((s) => s.id === scene.id);
    const rawPrevScene = idx > 0 ? workingProject.scenes[idx - 1] : null;
    const previousSourceScene = rawPrevScene?.reuseSourceSceneId
      ? workingProject.scenes.find((s) => s.id === rawPrevScene.reuseSourceSceneId) || null
      : null;
    const previousScene =
      rawPrevScene && previousSourceScene
        ? {
            ...rawPrevScene,
            clip16x9Url: rawPrevScene.clip16x9Url || previousSourceScene.clip16x9Url || null,
            clip9x16Url: rawPrevScene.clip9x16Url || previousSourceScene.clip9x16Url || null,
            videoInteractionId16x9:
              rawPrevScene.videoInteractionId16x9 || previousSourceScene.videoInteractionId16x9 || null,
            videoInteractionId9x16:
              rawPrevScene.videoInteractionId9x16 || previousSourceScene.videoInteractionId9x16 || null,
          }
        : rawPrevScene;

    const isExt = Boolean(scene.extendPreviousScene && scene.index > 1);
    setGeneratingSceneId(scene.id);
    setGenerationStatusMsg(
      isExt
        ? `Extending Scene ${scene.index} continuously from Scene ${scene.index - 1}${previousSourceScene ? ` (via Scene ${previousSourceScene.index})` : ''} (${ratio} · ${Math.min(10, Math.max(3, scene.durationSec))}s · ${workingProject.deliverables.resolution.toUpperCase()})...`
        : `Generating Scene ${scene.index} (${ratio} · ${scene.durationSec}s · ${workingProject.deliverables.resolution.toUpperCase()}) from ${
            scene.finalFrameUrl ? 'final starting frame' : scene.draftFrameUrl ? 'draft starting frame' : 'locked character references'
          }...`
    );

    try {
      const res = await fetch(`/api/projects/${workingProject.id}/generate-scene`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          scene,
          previousScene,
          previousSourceScene,
          aspectRatio: ratio,
          resolution: workingProject.deliverables.resolution,
          videoModel: workingProject.deliverables.videoModel || modelPrefs.videoModel,
          visualStyle: workingProject.visualStyle,
          projectTitle: workingProject.title,
          agentMemory: workingProject.agentMemory || null,
          characters: projectAvailableCharacters,
        }),
      });
      const rawText = await res.text();
      let data: {
        error?: string;
        clipUrl?: string;
        interactionId?: string | null;
      } = {};
      try {
        data = rawText ? (JSON.parse(rawText) as typeof data) : {};
      } catch {
        data = {
          error:
            res.status === 504 || res.status === 502
              ? `Scene ${scene.index} request timed out on the server gateway (${res.status}). Please retry.`
              : `Scene ${scene.index} server returned an unexpected response (HTTP ${res.status}).`,
        };
      }
      if (!res.ok || !data.clipUrl) {
        throw new Error(data.error || `Scene ${scene.index} generation failed (HTTP ${res.status}).`);
      }

      const updatedScenes = workingProject.scenes.map((sc) => {
        if (sc.id === scene.id) {
          if (ratio === '16:9') {
            return {
              ...sc,
              clip16x9Url: data.clipUrl || sc.clip16x9Url,
              videoInteractionId16x9: data.interactionId || sc.videoInteractionId16x9 || null,
              status16x9: 'ready' as const,
              errorMessage: undefined,
            };
          }
          return {
            ...sc,
            clip9x16Url: data.clipUrl || sc.clip9x16Url,
            videoInteractionId9x16: data.interactionId || sc.videoInteractionId9x16 || null,
            status9x16: 'ready' as const,
            errorMessage: undefined,
          };
        }
        // Keep reused chorus scenes synced with their source clip & interactionId for downstream extensions
        if (sc.reuseSourceSceneId === scene.id) {
          if (ratio === '16:9') {
            return {
              ...sc,
              clip16x9Url: data.clipUrl || sc.clip16x9Url,
              videoInteractionId16x9: data.interactionId || sc.videoInteractionId16x9 || null,
              status16x9: 'reused' as const,
            };
          }
          return {
            ...sc,
            clip9x16Url: data.clipUrl || sc.clip9x16Url,
            videoInteractionId9x16: data.interactionId || sc.videoInteractionId9x16 || null,
            status9x16: 'reused' as const,
          };
        }
        return sc;
      });

      const nextProj = { ...workingProject, scenes: updatedScenes };
      await persistProject(nextProj, true, true);
      await refreshLedger(true);
      return nextProj;
    } catch (err) {
      const msg = err instanceof Error ? err.message : `Scene ${scene.index} generation failed.`;
      const erroredScenes = workingProject.scenes.map((sc) => {
        if (sc.id !== scene.id) return sc;
        return ratio === '16:9'
          ? { ...sc, status16x9: 'error' as const, errorMessage: msg }
          : { ...sc, status9x16: 'error' as const, errorMessage: msg };
      });
      const failedProj = { ...workingProject, scenes: erroredScenes };
      await persistProject(failedProj, true, true);
      throw err instanceof Error ? err : new Error(msg);
    }
  };

  // Full automated approved pipeline runner (automatically skips any already-generated clips)
  const runClipGenerationPipeline = async (forceApprove = false) => {
    if (!forceApprove && !project.approvedForGeneration) return;

    const perSecRate = getVideoCreditsPerSec(project.deliverables.resolution);
    const needs16x9 =
      project.deliverables.generate16x9 ||
      (project.deliverables.generate9x16 &&
        project.deliverables.shortsMode === 'reframe_highlights');
    const needsNative9x16 =
      project.deliverables.generate9x16 &&
      project.deliverables.shortsMode !== 'reframe_highlights';

    let remainingNeededCredits = 0;
    if (needs16x9) {
      for (const sc of project.scenes) {
        if (project.deliverables.enableChorusReuse && sc.reuseSourceSceneId) continue;
        if (
          !project.deliverables.generate16x9 &&
          project.deliverables.shortsMode === 'reframe_highlights' &&
          !sc.includeInShort
        ) {
          continue;
        }
        if (sc.status16x9 === 'ready' && sc.clip16x9Url) continue;
        remainingNeededCredits += Math.max(3, Math.round(sc.durationSec || 8)) * perSecRate;
      }
    }
    if (needsNative9x16) {
      for (const sc of project.scenes) {
        if (project.deliverables.shortsMode === 'native_highlights' && !sc.includeInShort) continue;
        if (project.deliverables.enableChorusReuse && sc.reuseSourceSceneId) continue;
        if (sc.status9x16 === 'ready' && sc.clip9x16Url) continue;
        remainingNeededCredits += Math.max(3, Math.round(sc.durationSec || 8)) * perSecRate;
      }
    }

    if (projectBudgetRemaining !== null && projectBudgetRemaining < remainingNeededCredits) {
      setBanner({
        type: 'error',
        message: `Generation stopped: Remaining pending clips require ${remainingNeededCredits} credits, exceeding "${project.title}"'s remaining credit budget (${projectBudgetRemaining} credits left of ${projectCreditBudget} credits). Raise this project's credit budget or generate individual scenes.`,
      });
      return;
    }

    if (saveTimerRef.current) {
      window.clearTimeout(saveTimerRef.current);
      saveTimerRef.current = null;
    }

    setIsGenerating(true);
    setBanner(null);

    let working: StudioProject = {
      ...project,
      approvedForGeneration: true,
      approvedAt: project.approvedAt || new Date().toISOString(),
    };

    try {
      setStudioView('project');
      setProjectTab('exports');

      // 1. Generate remaining unique 16:9 scenes (skipping already-generated clips!)
      if (needs16x9) {
        for (let i = 0; i < working.scenes.length; i++) {
          const sc = working.scenes[i];
          if (working.deliverables.enableChorusReuse && sc.reuseSourceSceneId) {
            continue;
          }
          if (
            !working.deliverables.generate16x9 &&
            working.deliverables.shortsMode === 'reframe_highlights' &&
            !sc.includeInShort
          ) {
            continue;
          }
          if (sc.status16x9 === 'ready' && sc.clip16x9Url) {
            continue;
          }
          working = await generateSingleSceneClip(working, sc, '16:9');
        }
      }

      // 2. Generate remaining native 9:16 clips (skipping already-generated clips!)
      if (needsNative9x16) {
        const targetIds = new Set(
          (working.deliverables.shortsMode === 'native_highlights'
            ? working.scenes.filter((s) => s.includeInShort)
            : working.scenes
          ).map((s) => s.id)
        );

        for (let i = 0; i < working.scenes.length; i++) {
          const sc = working.scenes[i];
          if (!targetIds.has(sc.id)) continue;
          if (working.deliverables.enableChorusReuse && sc.reuseSourceSceneId) {
            continue;
          }
          if (sc.status9x16 === 'ready' && sc.clip9x16Url) {
            continue;
          }
          working = await generateSingleSceneClip(working, sc, '9:16');
        }
      }

      // 3. Auto-assemble final audio-synced YouTube MP4s via FFmpeg
      setGeneratingSceneId(null);
      if (working.deliverables.generate16x9) {
        setGenerationStatusMsg('Stitching 16:9 YouTube Long Master & locking audio sync via FFmpeg...');
        await handleAssemble('16:9', { allowAnimaticFallback: false }, working);
      }
      if (working.deliverables.generate9x16) {
        setGenerationStatusMsg('Stitching 9:16 YouTube Shorts Highlight Reel via FFmpeg...');
        await handleAssemble('9:16', { allowAnimaticFallback: false }, working);
      }
    } catch (err) {
      setBanner({
        type: 'error',
        message: err instanceof Error ? err.message : 'Automated generation halted.',
      });
    } finally {
      setIsGenerating(false);
      setGeneratingSceneId(null);
      setGenerationStatusMsg(null);
    }
  };

  const handleApproveAndGenerate = async () => {
    await runClipGenerationPipeline(false);
  };

  const handleResumeRemainingClips = async () => {
    await runClipGenerationPipeline(true);
  };

  // Re-roll a single scene clip
  const handleRegenerateSingleScene = async (scene: ScenePlan, ratio: AspectRatioTarget) => {
    const perSec = getVideoCreditsPerSec(project.deliverables.resolution);
    const needed = Math.max(3, Math.round(scene.durationSec || 8)) * perSec;
    if (projectBudgetRemaining !== null && projectBudgetRemaining < needed) {
      setBanner({
        type: 'error',
        message: `Generation stopped: Scene ${scene.index} requires ${needed} credits, which exceeds this project's remaining budget (${projectBudgetRemaining} credits).`,
      });
      return;
    }
    setIsGenerating(true);
    setBanner(null);
    try {
      await generateSingleSceneClip(project, scene, ratio);
      setBanner({
        type: 'success',
        message: `Scene ${scene.index} (${ratio}) regenerated. Click "Re-Stitch Master" to update the downloadable MP4.`,
      });
    } catch (err) {
      setBanner({
        type: 'error',
        message: err instanceof Error ? err.message : 'Scene regeneration failed.',
      });
    } finally {
      setIsGenerating(false);
      setGeneratingSceneId(null);
      setGenerationStatusMsg(null);
    }
  };

  // Post-generation Native 9:16 Highlight generator
  const handleGenerateNativeShortsHighlights = async () => {
    const highlightScenes = project.scenes.filter((s) => s.includeInShort);
    if (highlightScenes.length === 0) return;

    const perSec = getVideoCreditsPerSec(project.deliverables.resolution);
    const needed = highlightScenes
      .filter((s) => !(project.deliverables.enableChorusReuse && s.reuseSourceSceneId))
      .reduce((sum, s) => sum + Math.max(3, Math.round(s.durationSec || 8)) * perSec, 0);
    if (projectBudgetRemaining !== null && projectBudgetRemaining < needed) {
      setBanner({
        type: 'error',
        message: `Generation stopped: Native 9:16 Highlights require ${needed} credits, which exceeds this project's remaining budget (${projectBudgetRemaining} credits).`,
      });
      return;
    }

    setIsGenerating(true);
    setBanner(null);
    let working = project;
    try {
      for (const sc of highlightScenes) {
        if (working.deliverables.enableChorusReuse && sc.reuseSourceSceneId) continue;
        working = await generateSingleSceneClip(working, sc, '9:16');
      }
      setGeneratingSceneId(null);
      setGenerationStatusMsg('Assembling Native 9:16 Shorts Highlight MP4...');
      await handleAssemble(
        '9:16',
        { allowAnimaticFallback: false, shortsModeOverride: 'native_highlights' },
        working
      );
    } catch (err) {
      setBanner({
        type: 'error',
        message: err instanceof Error ? err.message : 'Native 9:16 Shorts generation failed.',
      });
    } finally {
      setIsGenerating(false);
      setGeneratingSceneId(null);
      setGenerationStatusMsg(null);
    }
  };

  const handleNewProject = () => {
    const castIds = globalCharacters.slice(0, 3).map((c) => c.id);
    const fresh = createBlankProject(castIds, modelPrefs);
    fresh.title = `Nursery Rhyme #${projects.length + 1}`;
    fresh.concept = '';
    setStudioView('project');
    setProjectTab('pipeline');
    setPipelineStage('setup');
    setBanner(null);
    void persistProject(fresh, true);
  };

  const handleApplyLowCostPreset = () => {
    handleUpdateDeliverables({
      resolution: '720p',
      upscaleTo1080pWithFfmpeg: true,
      enableChorusReuse: true,
      shortsMode: 'reframe_highlights',
    });
    setBanner({
      type: 'success',
      message:
        'Lowest-cost preset applied: 720p AI + FFmpeg 1080p HD upscale, Smart 9:16 Highlight Reframe (0 extra credits), and Chorus Clip Reuse.',
    });
  };

  const projectTabTitles: Record<ProjectTab, string> = {
    pipeline: pipelineStage === 'review' ? 'Timeline Review & Approval' : 'Production Pipeline',
    characters: 'Project Character Vault',
    exports: 'Exports & 9:16 Shorts',
    credits: 'Credits & Project Budget',
  };

  const studioSectionTitle =
    studioView === 'dashboard'
      ? 'Projects Dashboard'
      : studioView === 'global_characters'
        ? 'Global Character Vault'
        : studioView === 'models'
          ? 'AI Generation Models'
          : studioView === 'admin'
            ? 'Admin Access Control'
            : projectTabTitles[projectTab];

  // Mandatory Private Auth Gate — user must sign in AND be approved by Admin
  if (!authReady || !authUser || checkingAccess || !accessAllowed) {
    return (
      <AuthGateView
        authReady={authReady}
        authBusy={authBusy}
        checkingAccess={checkingAccess}
        unauthorizedUser={unauthorizedUser}
        errorMessage={authError}
        onSignIn={handleGoogleSignIn}
        onSignOut={handleSignOut}
      />
    );
  }

  const userInitials = (authUser.displayName || authUser.email || 'TC')
    .trim()
    .split(/\s+/)
    .slice(0, 2)
    .map((p) => p[0])
    .join('')
    .toUpperCase();

  const globalNavItems: Array<{
    id: StudioView;
    label: string;
    icon: React.ComponentType<{ className?: string }>;
    meta?: string;
  }> = [
    {
      id: 'dashboard',
      label: 'Projects Dashboard',
      icon: LayoutGrid,
      meta: `${projects.length}`,
    },
    {
      id: 'global_characters',
      label: 'Global Character Vault',
      icon: Globe,
      meta: `${globalCharacters.length}`,
    },
    {
      id: 'models',
      label: 'AI Models',
      icon: Cpu,
      meta: activeVideoResolution.toUpperCase(),
    },
    ...(isAdmin
      ? [
          {
            id: 'admin' as StudioView,
            label: 'Admin Access',
            icon: ShieldCheck,
          },
        ]
      : []),
  ];

  const projectNavItems: Array<{
    id: ProjectTab;
    label: string;
    shortLabel: string;
    icon: React.ComponentType<{ className?: string }>;
    meta?: string;
  }> = [
    { id: 'pipeline', label: 'Production Pipeline', shortLabel: 'Pipeline', icon: Clapperboard },
    {
      id: 'characters',
      label: 'Character Vault',
      shortLabel: 'Characters',
      icon: Users,
      meta: `${projectAvailableCharacters.length}`,
    },
    { id: 'exports', label: 'Exports & Shorts', shortLabel: 'Exports', icon: Download },
    {
      id: 'credits',
      label: 'Credits & Budget',
      shortLabel: 'Credits',
      icon: Coins,
      meta: projectCreditBudget ? `${projectCreditBudget} cap` : undefined,
    },
  ];

  const navigateGlobal = (view: StudioView) => {
    setStudioView(view);
    setDrawerOpen(false);
  };

  const renderExpandedSidebarContent = (isDrawer: boolean) => (
    <>
      <div>
        {/* Brand Header + Collapse/Close Control */}
        <div className="h-16 px-4 border-b border-slate-200 flex items-center justify-between gap-2">
          <button
            type="button"
            onClick={() => navigateGlobal('dashboard')}
            className="min-h-[44px] px-1 flex items-center text-left hover:opacity-80 transition-opacity"
          >
            <span className="font-display text-lg font-bold tracking-tight text-slate-900 whitespace-nowrap">
              ToneCraft
            </span>
          </button>
          {isDrawer ? (
            <button
              type="button"
              onClick={() => setDrawerOpen(false)}
              className="min-h-[44px] min-w-[44px] flex items-center justify-center text-slate-500 hover:text-slate-900 hover:bg-slate-100 rounded-xl transition-colors"
              aria-label="Close navigation menu"
            >
              <X className="w-5 h-5" />
            </button>
          ) : (
            <button
              type="button"
              onClick={() => setSidebarCollapsed(true)}
              className="min-h-[40px] min-w-[40px] flex items-center justify-center text-slate-400 hover:text-slate-800 hover:bg-slate-100 rounded-lg transition-colors"
              title="Collapse sidebar for wider canvas"
              aria-label="Collapse sidebar"
            >
              <PanelLeftClose className="w-4 h-4" />
            </button>
          )}
        </div>

        {/* Top-Level Studio Navigation (Strictly Global — Zero Project-Specific Items) */}
        <nav className="p-3 space-y-1">
          {globalNavItems.map((item) => {
            const Icon = item.icon;
            const active = studioView === item.id;
            return (
              <button
                key={item.id}
                type="button"
                onClick={() => navigateGlobal(item.id)}
                className={`w-full min-h-[44px] px-3 py-2.5 rounded-xl text-sm font-medium flex items-center justify-between gap-2 transition-colors whitespace-nowrap ${
                  active
                    ? 'bg-slate-900 text-white'
                    : 'text-slate-600 hover:bg-slate-100 hover:text-slate-900'
                }`}
              >
                <span className="flex items-center gap-2.5 min-w-0">
                  <Icon className="w-4 h-4 shrink-0" />
                  <span className="truncate">{item.label}</span>
                </span>
                {item.meta && (
                  <span
                    className={`text-xs font-mono tabular-nums ${
                      active ? 'text-slate-300' : 'text-slate-400'
                    }`}
                  >
                    {item.meta}
                  </span>
                )}
              </button>
            );
          })}
        </nav>
      </div>

      {/* Cloud Sync & Studio Status Footer */}
      <div className="border-t border-slate-200 divide-y divide-slate-100 pb-safe">
        <div className="p-4 space-y-2.5">
          <div className="flex items-center gap-1.5 text-[11px] text-slate-500 font-mono tabular-nums">
            <Cloud className="w-3.5 h-3.5 text-emerald-600 shrink-0" />
            <span className="truncate">
              {cloudLoading
                ? 'Syncing Firestore...'
                : saveState === 'saving'
                  ? 'Saving to cloud...'
                  : lastSavedLabel
                    ? `Firestore · Saved ${lastSavedLabel}`
                    : 'Firestore Cloud Connected'}
            </span>
          </div>

          <button
            type="button"
            disabled={cloudLoading}
            onClick={handleSyncAllLocalToCloud}
            className="w-full min-h-[40px] px-3 py-2 text-xs font-medium text-slate-700 bg-slate-100 hover:bg-slate-200 disabled:opacity-50 rounded-lg transition-colors"
          >
            {cloudLoading ? 'Syncing Vault & Project...' : 'Backup Cast & Project to Cloud'}
          </button>
        </div>

        <div className="p-4 text-xs text-slate-500 space-y-1">
          <div className="font-medium text-slate-700">
            {studioStatus?.geminiConfigured
              ? 'Gemini AI Key Connected'
              : 'Setup Mode (Key Added Later)'}
          </div>
          <div className="text-[11px] leading-relaxed">
            {studioStatus?.geminiConfigured
              ? 'Live audio sync, character design, and video generation ready.'
              : 'Character Vault, waveform timeline, budget planner & FFmpeg sync active. Add GEMINI_API_KEY in .env or App Hosting secrets when ready.'}
          </div>
        </div>
      </div>
    </>
  );

  return (
    <div className="min-h-screen flex bg-[#F8FAFC] text-[#0F172A]">
      {/* Slide-Over Tablet Portrait & Mobile Navigation Drawer (< 1024px) */}
      {drawerOpen && (
        <div
          className="fixed inset-0 z-40 bg-slate-900/40 backdrop-blur-[2px] lg:hidden"
          onClick={() => setDrawerOpen(false)}
          aria-hidden="true"
        />
      )}
      <aside
        aria-label="Studio navigation drawer"
        className={`fixed inset-y-0 left-0 z-50 w-[300px] max-w-[85vw] bg-white border-r border-slate-200 shadow-2xl flex flex-col justify-between overflow-y-auto transition-transform duration-200 ease-out lg:hidden ${
          drawerOpen ? 'translate-x-0' : '-translate-x-full pointer-events-none'
        }`}
      >
        {renderExpandedSidebarContent(true)}
      </aside>

      {/* Persistent Collapsible Sidebar Rail (11" Landscape, 13" Portrait/Landscape & Desktop: >= 1024px) */}
      <aside
        aria-label="Studio sidebar"
        className={`hidden lg:flex shrink-0 sticky top-0 h-screen bg-white border-r border-slate-200 flex-col justify-between overflow-y-auto transition-[width] duration-200 ${
          sidebarCollapsed ? 'w-[74px]' : 'w-[256px]'
        }`}
      >
        {sidebarCollapsed ? (
          <>
            <div className="flex flex-col items-center">
              {/* Compact Brand + Expand Button */}
              <div className="w-full h-16 border-b border-slate-200 flex items-center justify-center">
                <button
                  type="button"
                  onClick={() => setSidebarCollapsed(false)}
                  className="min-h-[44px] min-w-[44px] flex items-center justify-center rounded-xl text-slate-700 hover:bg-slate-100 transition-colors"
                  title="Expand ToneCraft sidebar"
                  aria-label="Expand sidebar"
                >
                  <PanelLeftOpen className="w-5 h-5" />
                </button>
              </div>

              {/* Compact Global Icons (Strictly Global Navigation) */}
              <nav className="p-2.5 space-y-1.5 w-full flex flex-col items-center">
                {globalNavItems.map((item) => {
                  const Icon = item.icon;
                  const active = studioView === item.id;
                  return (
                    <button
                      key={item.id}
                      type="button"
                      onClick={() => navigateGlobal(item.id)}
                      title={item.label}
                      aria-label={item.label}
                      className={`min-h-[44px] min-w-[44px] rounded-xl flex items-center justify-center transition-colors ${
                        active
                          ? 'bg-slate-900 text-white'
                          : 'text-slate-600 hover:bg-slate-100 hover:text-slate-900'
                      }`}
                    >
                      <Icon className="w-5 h-5" />
                    </button>
                  );
                })}
              </nav>
            </div>

            {/* Compact Cloud Sync Icon Footer */}
            <div className="p-2.5 border-t border-slate-200 flex flex-col items-center gap-2 pb-safe">
              <button
                type="button"
                disabled={cloudLoading}
                onClick={handleSyncAllLocalToCloud}
                title={
                  cloudLoading
                    ? 'Syncing Firestore...'
                    : lastSavedLabel
                      ? `Firestore Saved ${lastSavedLabel} — Tap to backup`
                      : 'Backup Cast & Project to Cloud'
                }
                aria-label="Backup Cast and Project to Cloud"
                className="min-h-[44px] min-w-[44px] rounded-xl text-emerald-700 bg-emerald-50 hover:bg-emerald-100 disabled:opacity-50 flex items-center justify-center transition-colors"
              >
                <Cloud className="w-5 h-5" />
              </button>
            </div>
          </>
        ) : (
          renderExpandedSidebarContent(false)
        )}
      </aside>

      {/* Right Main Viewport */}
      <div className="flex-1 flex flex-col min-w-0">
        {/* Sticky Top Bar: Menu (tablet portrait) + Breadcrumb on left, Save Project + User Profile on right */}
        <header className="sticky top-0 z-30 h-16 bg-white/95 backdrop-blur-md border-b border-slate-200 px-4 sm:px-6 flex items-center justify-between gap-3 sm:gap-4 shrink-0">
          <div className="flex items-center gap-2 text-sm min-w-0">
            <button
              type="button"
              onClick={() => setDrawerOpen(true)}
              className="lg:hidden min-h-[44px] min-w-[44px] -ml-1.5 flex items-center justify-center text-slate-700 hover:bg-slate-100 rounded-xl transition-colors shrink-0"
              aria-label="Open studio navigation"
            >
              <Menu className="w-5 h-5" />
            </button>
            <button
              type="button"
              onClick={() => setStudioView('dashboard')}
              className="font-display font-bold text-slate-900 lg:font-sans lg:font-medium lg:text-slate-500 hover:text-slate-900 whitespace-nowrap transition-colors shrink-0"
            >
              ToneCraft
            </button>
            {studioView === 'project' ? (
              <>
                <span className="text-slate-300 shrink-0">/</span>
                <span className="font-semibold text-slate-900 truncate max-w-[160px] sm:max-w-[280px] lg:max-w-[360px]">
                  {project.title}
                </span>
                <span className="text-slate-300 hidden md:inline shrink-0">/</span>
                <span className="text-slate-600 hidden md:inline whitespace-nowrap shrink-0">
                  {projectTabTitles[projectTab]}
                </span>
              </>
            ) : (
              <>
                <span className="text-slate-300 hidden sm:inline shrink-0">/</span>
                <span className="font-semibold text-slate-900 hidden sm:inline whitespace-nowrap truncate">
                  {studioSectionTitle}
                </span>
              </>
            )}
          </div>

          <div className="flex items-center gap-2.5 sm:gap-3 shrink-0">
            {studioView === 'project' && (
              <button
                type="button"
                disabled={saveState === 'saving'}
                onClick={handleManualSaveProject}
                className="min-h-[42px] px-3.5 py-2 text-xs font-medium text-slate-700 bg-white border border-slate-300 hover:bg-slate-50 disabled:opacity-50 rounded-xl transition-colors flex items-center gap-1.5 whitespace-nowrap shrink-0"
              >
                {saveState === 'saved' ? (
                  <Check className="w-4 h-4 text-emerald-600" />
                ) : (
                  <Save className="w-4 h-4" />
                )}
                <span className="hidden sm:inline">
                  {saveState === 'saving'
                    ? 'Saving...'
                    : saveState === 'dirty'
                      ? 'Save Changes'
                      : saveState === 'saved'
                        ? 'Saved to Cloud'
                        : 'Save Project'}
                </span>
                <span className="sm:hidden">
                  {saveState === 'saving' ? '...' : saveState === 'saved' ? 'Saved' : 'Save'}
                </span>
              </button>
            )}

            {/* Signed-in User Profile (Top Right) */}
            <div className="flex items-center gap-2.5 pl-2.5 sm:pl-3 border-l border-slate-200 shrink-0">
              {authUser.photoURL ? (
                <img
                  src={authUser.photoURL}
                  alt={authUser.displayName || authUser.email || 'User'}
                  referrerPolicy="no-referrer"
                  className="w-9 h-9 rounded-full object-cover border border-slate-200 shrink-0"
                />
              ) : (
                <div className="w-9 h-9 rounded-full bg-slate-900 text-white text-xs font-bold flex items-center justify-center shrink-0">
                  {userInitials}
                </div>
              )}
              <div className="hidden md:block text-left leading-tight max-w-[180px]">
                <div className="flex items-center gap-1.5">
                  <span className="text-xs font-semibold text-slate-900 truncate">
                    {authUser.displayName || 'ToneCraft Creator'}
                  </span>
                  {isAdmin && (
                    <span className="text-[11px] font-semibold text-[#2563EB] shrink-0">
                      · Admin
                    </span>
                  )}
                </div>
                <div className="text-[11px] text-slate-500 truncate">{authUser.email}</div>
              </div>
              <button
                type="button"
                disabled={authBusy}
                onClick={handleSignOut}
                className="min-h-[44px] min-w-[44px] flex items-center justify-center text-slate-400 hover:text-red-600 hover:bg-red-50 rounded-xl transition-colors shrink-0"
                title="Sign out"
                aria-label="Sign out"
              >
                <LogOut className="w-4 h-4" />
              </button>
            </div>
          </div>
        </header>

        {/* Main Scrollable Content Canvas */}
        <main className="flex-1 px-4 sm:px-6 lg:px-8 py-6 sm:py-7 pb-safe max-w-[1400px] w-full mx-auto space-y-6">
          {/* Active Generation Progress Banner */}
          {generationStatusMsg && (
            <div className="p-4 rounded-xl bg-blue-50 border border-blue-200 text-xs text-blue-900 flex items-center justify-between gap-3">
              <div className="flex items-center gap-2.5 font-medium">
                <Sparkles className="w-4 h-4 text-[#2563EB] shrink-0" />
                <span>{generationStatusMsg}</span>
              </div>
              <span className="font-mono text-[11px] text-blue-700 whitespace-nowrap">
                Running on server
              </span>
            </div>
          )}

          {/* Contextual Error / Success / Info Banner */}
          {banner && (
            <div
              className={`p-3.5 rounded-xl border text-xs flex items-start justify-between gap-3 ${
                banner.type === 'error'
                  ? 'bg-red-50 border-red-200 text-red-900'
                  : banner.type === 'success'
                    ? 'bg-emerald-50 border-emerald-200 text-emerald-900'
                    : 'bg-blue-50 border-blue-200 text-blue-900'
              }`}
            >
              <div className="flex items-start gap-2.5">
                {banner.type === 'error' ? (
                  <AlertCircle className="w-4 h-4 text-red-600 shrink-0 mt-0.5" />
                ) : (
                  <Check className="w-4 h-4 text-emerald-600 shrink-0 mt-0.5" />
                )}
                <span className="leading-relaxed">{banner.message}</span>
              </div>
              <button
                type="button"
                onClick={() => setBanner(null)}
                className="p-0.5 opacity-60 hover:opacity-100 shrink-0"
                aria-label="Dismiss message"
              >
                <X className="w-4 h-4" />
              </button>
            </div>
          )}

          {/* STUDIO VIEW 1: FIREBASE PROJECTS DASHBOARD */}
          {studioView === 'dashboard' && (
            <ProjectsDashboardView
              user={authUser}
              isAdmin={isAdmin}
              projects={projects}
              cloudProjectIds={cloudProjectIds}
              activeProjectId={null}
              characters={characters}
              ledger={ledger}
              cloudLoading={cloudLoading}
              loadingProjectId={loadingProjectId}
              onOpenProject={handleSelectProject}
              onCreateProject={handleNewProject}
              onRenameProject={handleRenameProject}
              onDeleteProject={handleRequestDeleteProject}
              onRefreshCloud={() => syncFromCloud(authUser, false)}
              onSyncProjectToCloud={handleSyncSingleProjectToCloud}
              onOpenGlobalCharacters={() => setStudioView('global_characters')}
              onOpenAdmin={isAdmin ? () => setStudioView('admin') : undefined}
            />
          )}

          {/* STUDIO VIEW 2: GLOBAL CHARACTER VAULT (STRICTLY GLOBAL, ZERO PROJECT CONTEXT) */}
          {studioView === 'global_characters' && (
            <CharacterVaultView
              key="global-vault"
              vaultMode="global"
              characters={characters}
              studioStatus={studioStatus}
              isCloudSignedIn={Boolean(authUser)}
              selectedImageModel={activeImageModel}
              selectedImageSize={activeImageSize}
              onSelectImageModel={handleSelectImageModel}
              onSelectImageSize={handleSelectImageSize}
              onOpenModelsView={() => setStudioView('models')}
              onCharactersChanged={refreshCharacters}
              onCharacterSaved={handleCharacterSavedCloud}
              onCharacterDeleted={handleCharacterDeletedCloud}
              onCharactersImported={handleCharactersImportedCloud}
              onInfo={(msg) => setBanner({ type: 'success', message: msg })}
              onError={(msg) => setBanner({ type: 'error', message: msg })}
            />
          )}

          {/* STUDIO VIEW 3: AI GENERATION MODELS & CAPABILITIES */}
          {studioView === 'models' && (
            <ModelSelectionView
              selectedAgentModel={activeAgentModel}
              selectedDraftImageModel={activeDraftImageModel}
              selectedImageModel={activeImageModel}
              selectedImageSize={activeImageSize}
              selectedVideoModel={activeVideoModel}
              selectedVideoResolution={activeVideoResolution}
              scopeLabel={
                projects.some((p) => p.id === project.id)
                  ? `all new generations & "${project.title}"`
                  : 'all ToneCraft agent, frame & video generations'
              }
              onSelectAgentModel={handleSelectAgentModel}
              onSelectDraftImageModel={handleSelectDraftImageModel}
              onSelectImageModel={handleSelectImageModel}
              onSelectImageSize={handleSelectImageSize}
              onSelectVideoProfile={handleSelectVideoProfile}
            />
          )}

          {/* STUDIO VIEW 4: ADMIN ACCESS CONTROL (ADMIN ONLY) */}
          {studioView === 'admin' && isAdmin && (
            <AdminAccessView
              adminUid={authUser.uid}
              adminEmail={authUser.email || ''}
              onInfo={(msg) => setBanner({ type: 'success', message: msg })}
              onError={(msg) => setBanner({ type: 'error', message: msg })}
            />
          )}

          {/* STUDIO VIEW 4: INSIDE SPECIFIC PROJECT WORKSPACE */}
          {studioView === 'project' && (
            <div className="space-y-6">
              {/* Project Workspace Header (Projects back button + Project Title) */}
              <div className="space-y-3">
                <div className="bg-white border border-slate-200 rounded-xl px-4 py-3 flex items-center gap-3">
                  <button
                    type="button"
                    onClick={() => setStudioView('dashboard')}
                    className="min-h-[42px] px-3 py-2 text-xs font-medium text-slate-600 hover:text-slate-900 bg-slate-100 hover:bg-slate-200 rounded-xl transition-colors flex items-center gap-1.5 whitespace-nowrap shrink-0"
                  >
                    <ArrowLeft className="w-4 h-4" />
                    Projects
                  </button>
                  <div className="min-w-0 flex-1">
                    {editingHeaderTitle ? (
                      <form
                        onSubmit={async (e) => {
                          e.preventDefault();
                          const clean = headerTitleDraft.trim();
                          if (!clean || clean === project.title) {
                            setEditingHeaderTitle(false);
                            return;
                          }
                          setSavingHeaderTitle(true);
                          try {
                            await handleRenameProject(project, clean);
                            setEditingHeaderTitle(false);
                          } finally {
                            setSavingHeaderTitle(false);
                          }
                        }}
                        className="flex items-center gap-1.5"
                      >
                        <input
                          type="text"
                          autoFocus
                          maxLength={200}
                          value={headerTitleDraft}
                          disabled={savingHeaderTitle}
                          onChange={(e) => setHeaderTitleDraft(e.target.value)}
                          onKeyDown={(e) => {
                            if (e.key === 'Escape') setEditingHeaderTitle(false);
                          }}
                          className="w-full max-w-[360px] min-h-[38px] px-2.5 py-1 text-sm font-semibold text-slate-900 bg-white border border-[#2563EB] rounded-lg focus:outline-none focus:ring-2 focus:ring-[#2563EB]/20"
                          aria-label="Edit project name"
                        />
                        <button
                          type="submit"
                          disabled={savingHeaderTitle || !headerTitleDraft.trim()}
                          className="h-9 w-9 flex items-center justify-center bg-[#2563EB] hover:bg-blue-700 disabled:opacity-40 text-white rounded-lg transition-colors shrink-0"
                          title="Save project name"
                          aria-label="Save project name"
                        >
                          <Check className="w-4 h-4" />
                        </button>
                        <button
                          type="button"
                          disabled={savingHeaderTitle}
                          onClick={() => setEditingHeaderTitle(false)}
                          className="h-9 w-9 flex items-center justify-center bg-slate-100 hover:bg-slate-200 text-slate-600 rounded-lg transition-colors shrink-0"
                          title="Cancel"
                          aria-label="Cancel rename"
                        >
                          <X className="w-4 h-4" />
                        </button>
                      </form>
                    ) : (
                      <div className="flex items-center gap-1 min-w-0">
                        <div className="text-sm sm:text-base font-semibold text-slate-900 truncate">
                          {project.title}
                        </div>
                        <button
                          type="button"
                          onClick={() => {
                            setHeaderTitleDraft(project.title);
                            setEditingHeaderTitle(true);
                          }}
                          className="h-8 w-8 flex items-center justify-center text-slate-400 hover:text-[#2563EB] hover:bg-blue-50 rounded-lg transition-colors shrink-0"
                          title="Rename project"
                          aria-label="Rename project"
                        >
                          <Pencil className="w-3.5 h-3.5" />
                        </button>
                      </div>
                    )}
                    <div className="text-xs text-slate-500 font-mono tabular-nums">
                      {project.scenes.length} scenes ·{' '}
                      {projectCreditBudget ? `Budget ${projectCreditBudget} credits` : 'No budget cap'}
                    </div>
                  </div>
                </div>

                {/* Project Workspace Sub-Navigation (Below Projects & Project Title) */}
                <div className="bg-white border border-slate-200 rounded-xl p-1.5">
                  <div className="grid grid-cols-2 sm:flex sm:items-center gap-1.5 overflow-x-auto no-scrollbar">
                    {projectNavItems.map((tab) => {
                      const Icon = tab.icon;
                      const active = projectTab === tab.id;
                      return (
                        <button
                          key={tab.id}
                          type="button"
                          onClick={() => setProjectTab(tab.id)}
                          className={`min-h-[42px] px-4 py-2 text-xs font-medium rounded-lg transition-colors flex items-center justify-center sm:justify-start gap-2 whitespace-nowrap shrink-0 ${
                            active
                              ? 'bg-[#0F172A] text-white shadow-xs'
                              : 'text-slate-600 hover:bg-slate-100 hover:text-slate-900'
                          }`}
                        >
                          <Icon className="w-4 h-4 shrink-0" />
                          <span>{tab.label}</span>
                        </button>
                      );
                    })}
                  </div>
                </div>
              </div>

              {/* PROJECT TAB 1: PRODUCTION PIPELINE */}
              {projectTab === 'pipeline' && (
                <div className="space-y-6">
                  {/* Stage Navigation Bar */}
                  <div className="flex flex-wrap items-center justify-between gap-3 border-b border-slate-200 pb-4">
                    <div className="flex items-center gap-2 overflow-x-auto no-scrollbar max-w-full py-0.5">
                      <button
                        type="button"
                        onClick={() => setPipelineStage('setup')}
                        className={`min-h-[42px] px-4 py-2 text-xs font-semibold rounded-xl transition-colors whitespace-nowrap shrink-0 ${
                          pipelineStage === 'setup'
                            ? 'bg-[#0F172A] text-white'
                            : 'bg-white border border-slate-200 text-slate-600 hover:text-slate-900'
                        }`}
                      >
                        01. Concept, Audio &amp; Cast
                      </button>
                      <span className="text-slate-300 shrink-0">/</span>
                      <button
                        type="button"
                        disabled={project.scenes.length === 0}
                        onClick={() => setPipelineStage('review')}
                        className={`min-h-[42px] px-4 py-2 text-xs font-semibold rounded-xl transition-colors whitespace-nowrap shrink-0 disabled:opacity-40 ${
                          pipelineStage === 'review'
                            ? 'bg-[#0F172A] text-white'
                            : 'bg-white border border-slate-200 text-slate-600 hover:text-slate-900'
                        }`}
                      >
                        02. Timeline Review &amp; Approval ({project.scenes.length})
                      </button>
                      <span className="text-slate-300 shrink-0">/</span>
                      <button
                        type="button"
                        onClick={() => setProjectTab('exports')}
                        className="min-h-[42px] px-4 py-2 text-xs font-semibold rounded-xl bg-white border border-slate-200 text-slate-600 hover:text-slate-900 transition-colors whitespace-nowrap shrink-0"
                      >
                        03. Exports &amp; Shorts
                      </button>
                    </div>
                  </div>

              {/* STAGE 1: DUAL-FLOW STUDIO SETUP (SONG & LYRICS OR STORY SCRIPT & VOICE-OVER) */}
              {pipelineStage === 'setup' && (
                <div className="space-y-5">
                  {/* 1-3. Dual-Flow Entry: Lyrics/StoryScript -> Song/Voice-Over OR Uploaded Song -> Timed Transcript */}
                  <StudioFlowWorkbench
                    productionFlow={project.productionFlow || 'song_lyrics'}
                    entryMethod={project.entryMethod || 'from_script'}
                    scriptText={project.scriptText || ''}
                    transcriptText={project.transcriptText || ''}
                    audio={project.audio}
                    castCharacters={
                      projectAvailableCharacters.filter((c) =>
                        project.castCharacterIds.includes(c.id)
                      ).length > 0
                        ? projectAvailableCharacters.filter((c) =>
                            project.castCharacterIds.includes(c.id)
                          )
                        : projectAvailableCharacters
                    }
                    agentModel={project.deliverables.agentModel || modelPrefs.agentModel}
                    uploadingAudio={uploadingAudio}
                    isGeneratingScript={isGeneratingScript}
                    isGeneratingAudio={isGeneratingAudio}
                    isTranscribingSong={isTranscribingSong}
                    onChangeEntryMethod={handleChangeEntryMethod}
                    onChangeProductionFlow={handleChangeProductionFlow}
                    onChangeScriptText={handleUpdateScriptText}
                    onChangeTranscriptText={handleUpdateTranscriptText}
                    onUploadSongFile={handleAudioUpload}
                    onGenerateScriptWithAI={handleGenerateScriptWithAI}
                    onGenerateSongFromLyrics={handleGenerateSongFromLyrics}
                    onGenerateVoiceOverFromScript={handleGenerateVoiceOverFromScript}
                    onTranscribeUploadedSong={handleTranscribeUploadedSong}
                    inlineNotice={banner}
                  />

                  {/* 4. Concept & Visual Direction */}
                  <div className="bg-white border border-slate-200 rounded-xl p-5 sm:p-6 space-y-4">
                    <h2 className="text-base font-semibold text-slate-900">
                      Concept &amp; Visual Direction
                    </h2>

                    <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
                      <div>
                        <label className="block text-xs font-medium text-slate-700 mb-1.5">
                          YouTube Video Title
                        </label>
                        <input
                          type="text"
                          value={project.title}
                          onChange={(e) => persistProject({ ...project, title: e.target.value })}
                          placeholder={
                            (project.productionFlow || 'song_lyrics') === 'story_voiceover'
                              ? 'e.g., Luna and the Lost Firefly — Bedtime Story'
                              : 'e.g., Sunny Meadow Dance — Kids Nursery Rhyme'
                          }
                          className="w-full min-h-[44px] px-3.5 py-2.5 text-base lg:text-sm bg-white border border-slate-300 rounded-xl focus:outline-none focus:ring-2 focus:ring-[#2563EB]/20 focus:border-[#2563EB]"
                        />
                      </div>
                      <div>
                        <label className="block text-xs font-medium text-slate-700 mb-1.5">
                          Consistent Visual Art Style
                        </label>
                        <select
                          value={project.visualStyle}
                          onChange={(e) =>
                            persistProject({ ...project, visualStyle: e.target.value })
                          }
                          className="w-full min-h-[44px] px-3.5 py-2.5 text-base lg:text-sm bg-white border border-slate-300 rounded-xl focus:outline-none focus:ring-2 focus:ring-[#2563EB]/20 focus:border-[#2563EB]"
                        >
                          {VISUAL_STYLES.map((style) => (
                            <option key={style} value={style}>
                              {style}
                            </option>
                          ))}
                        </select>
                      </div>
                    </div>

                    <div>
                      <label className="block text-xs font-medium text-slate-700 mb-1.5">
                        {(project.productionFlow || 'song_lyrics') === 'story_voiceover'
                          ? 'Story Premise & Visual World'
                          : 'Song Concept & Visual World'}
                      </label>
                      <textarea
                        rows={2}
                        value={project.concept}
                        onChange={(e) => persistProject({ ...project, concept: e.target.value })}
                        placeholder={
                          (project.productionFlow || 'song_lyrics') === 'story_voiceover'
                            ? 'Describe the storybook world, lighting, props, and mood for your narrated story...'
                            : 'Describe the world, props, lighting, and how your characters respond to the song...'
                        }
                        className="w-full px-3.5 py-2.5 text-base lg:text-sm bg-white border border-slate-300 rounded-xl focus:outline-none focus:ring-2 focus:ring-[#2563EB]/20 focus:border-[#2563EB]"
                      />
                    </div>

                    <div>
                      <label className="block text-xs font-medium text-slate-700 mb-1.5">
                        {(project.productionFlow || 'song_lyrics') === 'story_voiceover'
                          ? 'Voice & Character Speaking Style'
                          : 'Vocal & Character Performance Style'}
                      </label>
                      <div className="grid grid-cols-1 sm:grid-cols-3 gap-2.5">
                        {(
                          (project.productionFlow || 'song_lyrics') === 'story_voiceover'
                            ? [
                                {
                                  id: 'offscreen_singer',
                                  title: 'Off-Screen Narrator',
                                  desc: 'Narrator tells the story off-screen while characters act out each scene.',
                                },
                                {
                                  id: 'mixed',
                                  title: 'Mixed (Narrator + Dialogue)',
                                  desc: 'Narrator guides the story while characters speak their own dialogue lines.',
                                },
                                {
                                  id: 'onscreen_characters',
                                  title: 'Characters Speak On-Screen',
                                  desc: 'Characters speak and lip-sync directly to the voice-over on camera.',
                                },
                              ]
                            : [
                                {
                                  id: 'offscreen_singer',
                                  title: 'Off-Screen Singer',
                                  desc: 'Singer is off-screen; characters act out and respond to the rhyme without lip-syncing.',
                                },
                                {
                                  id: 'mixed',
                                  title: 'Mixed (Per Scene)',
                                  desc: 'Some scenes use an off-screen singer while characters act; others have on-screen singing.',
                                },
                                {
                                  id: 'onscreen_characters',
                                  title: 'On-Screen Singing',
                                  desc: 'Characters sing and lip-sync directly to the lyrics on camera.',
                                },
                              ]
                        ).map((opt) => {
                          const selected = (project.vocalMode || 'mixed') === opt.id;
                          return (
                            <button
                              key={opt.id}
                              type="button"
                              onClick={() => handleUpdateVocalMode(opt.id as VocalMode, false)}
                              className={`p-3 rounded-xl border text-left transition-colors ${
                                selected
                                  ? 'border-[#2563EB] bg-blue-50/70 text-slate-900'
                                  : 'border-slate-200 bg-white hover:bg-slate-50 text-slate-700'
                              }`}
                            >
                              <div className="text-xs font-semibold">{opt.title}</div>
                              <div className="text-[11px] text-slate-500 mt-1 leading-snug">
                                {opt.desc}
                              </div>
                            </button>
                          );
                        })}
                      </div>
                    </div>
                  </div>

                  {/* 5. Reusable Character Cast */}
                  <div className="bg-white border border-slate-200 rounded-xl p-5 sm:p-6 space-y-4">
                    <div className="flex items-center justify-between gap-2">
                      <div>
                        <h2 className="text-base font-semibold text-slate-900">
                          Reusable Character Cast
                        </h2>
                        <p className="text-xs text-slate-500 mt-0.5">
                          Selected characters are matched automatically to the character names in your{' '}
                          {(project.productionFlow || 'song_lyrics') === 'story_voiceover'
                            ? 'story script'
                            : 'lyrics'}.
                        </p>
                      </div>
                      <button
                        type="button"
                        onClick={() => setProjectTab('characters')}
                        className="min-h-[40px] px-2.5 text-xs font-medium text-[#2563EB] hover:text-blue-700 hover:bg-blue-50 rounded-lg whitespace-nowrap transition-colors"
                      >
                        + Add Character
                      </button>
                    </div>

                    {projectAvailableCharacters.length === 0 ? (
                      <div className="p-5 rounded-xl border border-dashed border-slate-200 bg-slate-50/70 text-center">
                        <p className="text-xs text-slate-600">
                          No characters added yet. Open Character Vault to upload or generate characters.
                        </p>
                      </div>
                    ) : (
                      <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-2.5">
                        {projectAvailableCharacters.map((ch) => {
                          const selected = project.castCharacterIds.includes(ch.id);
                          const isProjectOnly = ch.projectId === project.id;
                          return (
                            <button
                              key={ch.id}
                              type="button"
                              onClick={() => handleToggleCast(ch.id)}
                              className={`w-full min-h-[64px] flex items-center gap-3 p-3 rounded-xl border text-left transition-colors ${
                                selected
                                  ? 'border-[#2563EB] bg-blue-50/60'
                                  : 'border-slate-200 bg-white hover:bg-slate-50'
                              }`}
                            >
                              {ch.referenceImages[0] ? (
                                <img
                                  src={ch.referenceImages[0]}
                                  alt={ch.name}
                                  referrerPolicy="no-referrer"
                                  className="w-12 h-12 rounded-lg object-cover border border-slate-200 shrink-0"
                                />
                              ) : (
                                <div className="w-12 h-12 rounded-lg bg-slate-100 border border-slate-200 flex items-center justify-center text-xs font-semibold text-slate-600 shrink-0">
                                  {ch.name.slice(0, 2).toUpperCase()}
                                </div>
                              )}
                              <div className="min-w-0 flex-1">
                                <div className="flex items-center gap-1.5">
                                  <span className="text-sm font-semibold text-slate-900 truncate">
                                    {ch.name}
                                  </span>
                                  <span
                                    className={`inline-flex items-center gap-0.5 text-[11px] font-medium shrink-0 ${
                                      isProjectOnly ? 'text-indigo-700' : 'text-slate-500'
                                    }`}
                                  >
                                    {isProjectOnly ? (
                                      <>
                                        · <Folder className="w-3 h-3" /> Project
                                      </>
                                    ) : (
                                      <>
                                        · <Globe className="w-3 h-3" /> Global
                                      </>
                                    )}
                                  </span>
                                </div>
                                <div className="text-xs text-slate-500">
                                  {ch.role} ·{' '}
                                  {ch.referenceImages.length > 0
                                    ? `${ch.referenceImages.length} ref image${ch.referenceImages.length === 1 ? '' : 's'}`
                                    : 'Written description'}
                                </div>
                              </div>
                              <div
                                className={`w-6 h-6 rounded-lg border flex items-center justify-center shrink-0 ${
                                  selected
                                    ? 'bg-[#2563EB] border-[#2563EB] text-white'
                                    : 'border-slate-300 bg-white'
                                }`}
                              >
                                {selected && <Check className="w-4 h-4" />}
                              </div>
                            </button>
                          );
                        })}
                      </div>
                    )}
                  </div>

                  {/* 6. Handover: Recommend Scenes with Timelines, Visual & Animation Prompts */}
                  <div className="bg-white border border-slate-200 rounded-xl p-5 sm:p-6 space-y-4">
                    <div className="flex flex-wrap items-start justify-between gap-2">
                      <div>
                        <h3 className="text-base font-semibold text-slate-900">
                          Next: Recommend Scenes &amp; Hand Over to Timeline Review
                        </h3>
                        <p className="text-xs text-slate-500 mt-1 leading-relaxed">
                          {(project.productionFlow || 'song_lyrics') === 'story_voiceover'
                            ? 'Uses your Story Script, generated Voice-Over audio, and cast to recommend timed scenes with visual & animation prompts. You will validate each scene, test low-res frames, and checkout when confident.'
                            : 'Uses your Song audio, Lyrics / timed transcription, and cast to recommend timed scenes with visual & animation prompts. You will validate each scene, test low-res frames, and checkout when confident.'}
                        </p>
                      </div>
                      <span className="text-xs font-medium text-[#2563EB] bg-blue-50 border border-blue-200 rounded-md px-2.5 py-1 whitespace-nowrap">
                        {(project.productionFlow || 'song_lyrics') === 'story_voiceover'
                          ? 'Story Script & Voice-Over Flow'
                          : 'Song & Lyrics Flow'}
                      </span>
                    </div>

                    <div className="flex flex-col sm:flex-row items-stretch sm:items-center gap-2.5">
                      <button
                        type="button"
                        disabled={isRecommendingScenes || analyzing || !project.audio}
                        onClick={handleRecommendScenesWithAI}
                        className="flex-1 min-h-[48px] px-5 py-3 text-sm font-semibold text-white bg-[#2563EB] hover:bg-blue-700 disabled:bg-slate-300 rounded-xl transition-colors flex items-center justify-center gap-2"
                      >
                        {isRecommendingScenes ? (
                          <Loader2 className="w-4 h-4 shrink-0 animate-spin" />
                        ) : (
                          <Sparkles className="w-4 h-4 shrink-0" />
                        )}
                        <span>
                          {isRecommendingScenes
                            ? 'Recommending Scenes with Timelines & Prompts...'
                            : `Recommend Scenes with Timelines & Prompts (${getAgentModelCredits(
                                project.deliverables.agentModel || modelPrefs.agentModel,
                                'all'
                              )} cr)`}
                        </span>
                      </button>

                      <button
                        type="button"
                        disabled={analyzing || isRecommendingScenes || !project.audio}
                        onClick={handleBuildLocalBeatGrid}
                        className="min-h-[48px] px-4 py-3 text-xs font-semibold text-slate-700 bg-white border border-slate-300 hover:bg-slate-50 disabled:opacity-45 rounded-xl transition-colors flex items-center justify-center gap-2 whitespace-nowrap shrink-0"
                      >
                        <Clapperboard className="w-4 h-4 shrink-0" />
                        <span>
                          {analyzing ? 'Building...' : 'Quick Local Grid (0 cr)'}
                        </span>
                      </button>
                    </div>

                    {banner && (
                      <div
                        className={`rounded-lg border px-3.5 py-2.5 text-xs leading-relaxed ${
                          banner.type === 'error'
                            ? 'bg-red-50 border-red-200 text-red-700'
                            : banner.type === 'success'
                              ? 'bg-emerald-50 border-emerald-200 text-emerald-800'
                              : 'bg-blue-50 border-blue-200 text-blue-800'
                        }`}
                      >
                        {banner.message}
                      </div>
                    )}
                  </div>
                </div>
              )}

              {/* STAGE 2: MANDATORY PRE-GENERATION TIMELINE REVIEW, AGENT, FRAMES & CONTINUOUS CLIPS */}
              {pipelineStage === 'review' && project.audio && (
                <TimelineReviewGate
                  productionFlow={project.productionFlow || 'song_lyrics'}
                  audio={project.audio}
                  scenes={project.scenes}
                  characters={projectAvailableCharacters}
                  castCharacterIds={project.castCharacterIds}
                  vocalMode={project.vocalMode || 'mixed'}
                  deliverables={project.deliverables}
                  agentMemory={project.agentMemory}
                  estimate={estimate}
                  projectCreditBudget={projectCreditBudget}
                  projectSpentCredits={projectSpentCredits}
                  approved={project.approvedForGeneration}
                  studioStatus={studioStatus}
                  isGenerating={isGenerating}
                  generatingSceneId={generatingSceneId}
                  isAssembling={isAssembling}
                  isAgentDirecting={isAgentDirecting}
                  agentDirectingSceneId={agentDirectingSceneId}
                  generatingFrameSceneId={generatingFrameSceneId}
                  generatingFrameTier={generatingFrameTier}
                  batchFramesBusy={batchFramesBusy}
                  onUpdateVocalMode={handleUpdateVocalMode}
                  onUpdateScene={handleUpdateScene}
                  onReplaceScenes={handleReplaceScenes}
                  onAddScene={handleAddScene}
                  onDeleteScene={handleRequestDeleteScene}
                  onUpdateDeliverables={handleUpdateDeliverables}
                  onUpdateProjectCreditBudget={handleUpdateProjectCreditBudget}
                  onUpdateAgentMemory={handleUpdateAgentMemory}
                  onAgentDirect={handleAgentDirect}
                  onGenerateFrame={handleGenerateFrame}
                  onGenerateAllFrames={handleGenerateAllFrames}
                  onGenerateSingleSceneClip={handleRegenerateSingleScene}
                  onSetApproved={(val) =>
                    persistProject({ ...project, approvedForGeneration: val })
                  }
                  onApproveAndGenerate={handleApproveAndGenerate}
                  onRenderAnimaticPreview={(ratio) =>
                    handleAssemble(ratio, { allowAnimaticFallback: true })
                  }
                  onOpenCreditsTab={() => setProjectTab('credits')}
                  onOpenModelsView={() => setStudioView('models')}
                />
              )}
                </div>
              )}

              {/* PROJECT TAB 2: PROJECT CHARACTER VAULT */}
              {projectTab === 'characters' && (
                <CharacterVaultView
                  key={`project-vault-${project.id}`}
                  vaultMode="project"
                  characters={characters}
                  activeCastIds={project.castCharacterIds}
                  activeProjectId={project.id}
                  activeProjectTitle={project.title}
                  studioStatus={studioStatus}
                  projectBudgetRemaining={projectBudgetRemaining}
                  isCloudSignedIn={Boolean(authUser)}
                  selectedImageModel={activeImageModel}
                  selectedImageSize={activeImageSize}
                  onSelectImageModel={handleSelectImageModel}
                  onSelectImageSize={handleSelectImageSize}
                  onOpenModelsView={() => setStudioView('models')}
                  onToggleCast={handleToggleCast}
                  onCharactersChanged={refreshCharacters}
                  onCharacterSaved={handleCharacterSavedCloud}
                  onCharacterDeleted={handleCharacterDeletedCloud}
                  onCharactersImported={handleCharactersImportedCloud}
                  onInfo={(msg) => setBanner({ type: 'success', message: msg })}
                  onError={(msg) => setBanner({ type: 'error', message: msg })}
                />
              )}

              {/* PROJECT TAB 3: EXPORTS & POST-GENERATION SHORTS */}
              {projectTab === 'exports' && (
                <ExportsShortsView
                  project={project}
                  characters={projectAvailableCharacters}
                  projectBudgetRemaining={projectBudgetRemaining}
                  isGenerating={isGenerating}
                  isAssembling={isAssembling}
                  generatingSceneId={generatingSceneId}
                  onRegenerateScene={handleRegenerateSingleScene}
                  onResumeRemainingClips={handleResumeRemainingClips}
                  onAssemble={(format, opts) => handleAssemble(format, opts)}
                  onToggleShortScene={(sceneId, include) => {
                    const nextScenes = project.scenes.map((sc) =>
                      sc.id === sceneId ? { ...sc, includeInShort: include } : sc
                    );
                    void persistProject({ ...project, scenes: nextScenes }, true, true);
                  }}
                  onGenerateNativeShortsHighlights={handleGenerateNativeShortsHighlights}
                />
              )}

              {/* PROJECT TAB 4: CREDITS USAGE & PER-PROJECT BUDGET CAP */}
              {projectTab === 'credits' && (
                <CreditsEconomicsView
                  ledger={projectLedger}
                  activeProjectTitle={project.title}
                  projectCreditBudget={projectCreditBudget}
                  projectSpentCredits={projectSpentCredits}
                  estimatedProjectCredits={estimate.totalCredits}
                  activeDeliverables={project.deliverables}
                  onUpdateProjectCreditBudget={handleUpdateProjectCreditBudget}
                  onApplyLowCostPreset={handleApplyLowCostPreset}
                />
              )}
            </div>
          )}
        </main>
      </div>

      {/* Confirmation Dialog for Dangerous Project Delete */}
      <ConfirmDialog
        open={Boolean(pendingDeleteProject)}
        title={`Delete project "${pendingDeleteProject?.title || ''}"?`}
        description="This will permanently delete the project, all of its scenes, timeline edits, and Firestore cloud records. This action cannot be undone."
        confirmLabel="Delete Project"
        busy={deletingProject}
        onConfirm={confirmDeleteProject}
        onCancel={() => setPendingDeleteProject(null)}
      />

      {/* Confirmation Dialog for Dangerous Scene Delete */}
      <ConfirmDialog
        open={Boolean(pendingDeleteScene)}
        title={`Delete Scene ${pendingDeleteScene?.index ?? ''}${pendingDeleteScene?.title ? `: "${pendingDeleteScene.title}"` : ''}?`}
        description="Removing this scene will merge its duration into the adjacent scene so the audio stays synced. Any clip already generated for this scene will be detached."
        confirmLabel="Delete Scene"
        onConfirm={confirmDeleteScene}
        onCancel={() => setPendingDeleteScene(null)}
      />
    </div>
  );
}
