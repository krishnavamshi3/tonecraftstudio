import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { onAuthStateChanged, type User } from 'firebase/auth';
import {
  AlertCircle,
  Check,
  Clapperboard,
  Cloud,
  Coins,
  Download,
  FileAudio,
  Folder,
  Globe,
  LayoutGrid,
  LogOut,
  Music,
  Plus,
  Save,
  ShieldCheck,
  Sparkles,
  Trash2,
  Upload,
  Users,
  Wand2,
  X,
} from 'lucide-react';
import type {
  AspectRatioTarget,
  AudioAsset,
  CharacterProfile,
  CreditLedgerEntry,
  OutputDeliverables,
  ScenePlan,
  ShortsMode,
  StudioProject,
  StudioStatus,
} from './types';
import { calculateProjectEstimate, CREDIT_RATES, formatTimecode } from './lib/credits';
import { normalizeFollowingScenes } from './lib/timelineSync';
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
  saveProjectToFirestore,
  upsertCharacterInFirestore,
} from './lib/firestoreStore';
import { AuthGateView } from './components/AuthGateView';
import { ProjectsDashboardView } from './components/ProjectsDashboardView';
import { CharacterVaultView } from './components/CharacterVaultView';
import { TimelineReviewGate } from './components/TimelineReviewGate';
import { ExportsShortsView } from './components/ExportsShortsView';
import { CreditsEconomicsView } from './components/CreditsEconomicsView';
import { AdminAccessView } from './components/AdminAccessView';

type StudioTab = 'dashboard' | 'pipeline' | 'characters' | 'exports' | 'credits' | 'admin';
type PipelineStage = 'setup' | 'review';

const VISUAL_STYLES = [
  '3D Stop-Motion Felt Storybook',
  'Soft Pixar-Inspired 3D Animation',
  'Warm Hand-Painted Picture Book 2D',
  'Cozy Claymation Miniature World',
  'Pastel Watercolor Lullaby',
];

function createBlankProject(defaultCastIds: string[]): StudioProject {
  const now = new Date().toISOString();
  return {
    id: `proj_${Date.now().toString(36)}`,
    title: 'Twinkle Twinkle Starry Meadow',
    concept:
      'Luna, Milo the Bear, and Pip the Owl gather on a lantern-lit twilight hilltop meadow singing under a glowing crescent moon and twinkling stars.',
    visualStyle: VISUAL_STYLES[0],
    targetAge: 'Toddlers 2–5 yrs',
    audio: null,
    castCharacterIds: defaultCastIds,
    scenes: [],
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
    creditBudget: 300,
    outputs: {},
    createdAt: now,
    updatedAt: now,
  };
}

export default function App() {
  const [activeTab, setActiveTab] = useState<StudioTab>('dashboard');
  const [pipelineStage, setPipelineStage] = useState<PipelineStage>('setup');

  const [studioStatus, setStudioStatus] = useState<StudioStatus | null>(null);
  const [characters, setCharacters] = useState<CharacterProfile[]>([]);
  const [projects, setProjects] = useState<StudioProject[]>([]);
  const [cloudProjectIds, setCloudProjectIds] = useState<Set<string>>(() => new Set());
  const [project, setProject] = useState<StudioProject>(() =>
    createBlankProject(['char_luna', 'char_milo', 'char_pip'])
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

  const [uploadingAudio, setUploadingAudio] = useState(false);
  const [analyzing, setAnalyzing] = useState(false);
  const [isGenerating, setIsGenerating] = useState(false);
  const [generatingSceneId, setGeneratingSceneId] = useState<string | null>(null);
  const [generationStatusMsg, setGenerationStatusMsg] = useState<string | null>(null);
  const [isAssembling, setIsAssembling] = useState(false);
  const [banner, setBanner] = useState<{ type: 'error' | 'info' | 'success'; message: string } | null>(
    null
  );

  const authUserRef = useRef<User | null>(null);
  const saveTimerRef = useRef<number | null>(null);
  const lastSavedDigestRef = useRef<string>('');
  const syncedLedgerIdsRef = useRef<Set<string>>(new Set());

  useEffect(() => {
    authUserRef.current = authUser;
  }, [authUser]);

  const loadBootstrap = useCallback(async () => {
    try {
      const [statusRes, charsRes, projRes, ledgerRes] = await Promise.all([
        fetch('/api/status'),
        fetch('/api/characters'),
        fetch('/api/projects'),
        fetch('/api/ledger'),
      ]);
      if (statusRes.ok) setStudioStatus(await statusRes.json());
      let loadedChars: CharacterProfile[] = [];
      if (charsRes.ok) {
        const cData = await charsRes.json();
        loadedChars = cData.characters || [];
        setCharacters(loadedChars);
      }
      if (projRes.ok) {
        const pData = await projRes.json();
        const saved: StudioProject[] = pData.projects || [];
        setProjects(saved);
        if (saved.length > 0) {
          setProject(saved[0]);
          if (saved[0].scenes.length > 0) {
            setPipelineStage('review');
          }
        } else if (loadedChars.length > 0) {
          setProject(createBlankProject(loadedChars.slice(0, 3).map((c) => c.id)));
        }
      }
      if (ledgerRes.ok) {
        const lData = await ledgerRes.json();
        setLedger(lData.ledger || []);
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

  const syncFromCloud = useCallback(async (user: User, selectFirstProject = false) => {
    setCloudLoading(true);
    try {
      const [cloudChars, cloudProjects, cloudLedger] = await Promise.all([
        fetchUserCharacters(user.uid),
        fetchUserProjects(user.uid),
        fetchUserLedger(user.uid),
      ]);

      setCloudProjectIds(new Set(cloudProjects.map((p) => p.id)));

      if (cloudChars.length > 0) {
        setCharacters((localChars) => {
          const byId = new Map<string, CharacterProfile>();
          cloudChars.forEach((c) => byId.set(c.id, c));
          localChars.forEach((c) => {
            if (!byId.has(c.id)) byId.set(c.id, c);
          });
          return Array.from(byId.values());
        });
      }

      if (cloudProjects.length > 0) {
        const firstScenes = await fetchProjectScenes(user.uid, cloudProjects[0].id);
        const firstFull: StudioProject = {
          ...cloudProjects[0],
          scenes: firstScenes,
          sceneCount: firstScenes.length,
        };
        const hydratedProjects = [firstFull, ...cloudProjects.slice(1)];

        setProjects((localProjects) => {
          const byId = new Map<string, StudioProject>();
          hydratedProjects.forEach((p) => byId.set(p.id, p));
          localProjects.forEach((p) => {
            if (!byId.has(p.id)) byId.set(p.id, p);
          });
          return Array.from(byId.values()).sort((a, b) => (a.updatedAt < b.updatedAt ? 1 : -1));
        });

        if (selectFirstProject) {
          setProject(firstFull);
          lastSavedDigestRef.current = JSON.stringify(firstFull);
          setSaveState('saved');
          setPipelineStage(firstFull.scenes.length > 0 ? 'review' : 'setup');
        }
      }

      if (cloudLedger.length > 0) {
        cloudLedger.forEach((e) => syncedLedgerIdsRef.current.add(e.id));
        setLedger((localLedger) => {
          const byId = new Map<string, CreditLedgerEntry>();
          cloudLedger.forEach((e) => byId.set(e.id, e));
          localLedger.forEach((e) => {
            if (!byId.has(e.id)) byId.set(e.id, e);
          });
          return Array.from(byId.values()).sort((a, b) => (a.createdAt < b.createdAt ? 1 : -1));
        });
      }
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
    const res = await fetch('/api/characters', { headers: { Accept: 'application/json' } });
    const data = await parseJsonResponse<{ characters?: CharacterProfile[] }>(res);
    const localChars = data.characters || [];

    const user = authUserRef.current;
    if (user) {
      try {
        const cloudChars = await fetchUserCharacters(user.uid);
        const byId = new Map<string, CharacterProfile>();
        cloudChars.forEach((c) => byId.set(c.id, c));
        localChars.forEach((c) => {
          if (!byId.has(c.id)) byId.set(c.id, c);
        });
        setCharacters(Array.from(byId.values()));
        return;
      } catch {
        // Fallback to local list if cloud read fails
      }
    }
    setCharacters(localChars);
  }, []);

  const refreshLedger = useCallback(async () => {
    const res = await fetch('/api/ledger', { headers: { Accept: 'application/json' } });
    const data = await parseJsonResponse<{ ledger?: CreditLedgerEntry[] }>(res);
    const localEntries = data.ledger || [];
    setLedger(localEntries);

    const user = authUserRef.current;
    if (user) {
      for (const entry of localEntries.slice(0, 5)) {
        if (!syncedLedgerIdsRef.current.has(entry.id)) {
          syncedLedgerIdsRef.current.add(entry.id);
          appendLedgerToFirestore(user.uid, entry).catch(() => {
            syncedLedgerIdsRef.current.delete(entry.id);
          });
        }
      }
    }
  }, []);

  const flushProjectSave = useCallback(async (target: StudioProject, showFeedback = false) => {
    const digest = JSON.stringify(target);
    if (!showFeedback && digest === lastSavedDigestRef.current) {
      return;
    }

    setSaveState('saving');
    try {
      // 1. Save to local studio server (keeps FFmpeg / local workspace synced)
      const res = await fetch(`/api/projects/${target.id}`, {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(target),
      });
      let savedProj = target;
      if (res.ok) {
        const parsed = await res.json();
        if (parsed.project) savedProj = parsed.project;
      }

      // 2. Save full project + scenes subcollection to Firebase Firestore when signed in
      const user = authUserRef.current;
      if (user) {
        await saveProjectToFirestore(user.uid, savedProj);
        setCloudProjectIds((prev) => {
          const next = new Set(prev);
          next.add(savedProj.id);
          return next;
        });
      }

      const withCount: StudioProject = {
        ...savedProj,
        sceneCount: savedProj.scenes.length,
      };
      setProjects((prev) => {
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
    async (next: StudioProject, immediate = false) => {
      const normalized: StudioProject = {
        ...next,
        sceneCount: next.scenes.length,
        updatedAt: new Date().toISOString(),
      };
      setProject(normalized);
      setProjects((prev) => {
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
        await flushProjectSave(normalized, false);
        return;
      }

      setSaveState('dirty');
      saveTimerRef.current = window.setTimeout(() => {
        saveTimerRef.current = null;
        flushProjectSave(normalized, false);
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
      setActiveTab('dashboard');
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
      setActiveTab('dashboard');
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

  const handleSelectProject = async (selected: StudioProject) => {
    if (saveTimerRef.current) {
      window.clearTimeout(saveTimerRef.current);
      saveTimerRef.current = null;
      await flushProjectSave(project, false);
    }

    let nextProj = selected;
    const user = authUserRef.current;
    if (user && selected.scenes.length === 0 && (selected.sceneCount || 0) > 0) {
      setLoadingProjectId(selected.id);
      try {
        const scenes = await fetchProjectScenes(user.uid, selected.id);
        nextProj = { ...selected, scenes, sceneCount: scenes.length };
        setProjects((prev) => prev.map((p) => (p.id === nextProj.id ? nextProj : p)));
      } catch (err) {
        setBanner({
          type: 'error',
          message: err instanceof Error ? err.message : 'Could not load project scenes from cloud.',
        });
      } finally {
        setLoadingProjectId(null);
      }
    }

    setProject(nextProj);
    lastSavedDigestRef.current = JSON.stringify(nextProj);
    setSaveState(user ? 'saved' : 'idle');
    setActiveTab('pipeline');
    setPipelineStage(nextProj.scenes.length > 0 ? 'review' : 'setup');
  };

  const handleDeleteProject = async (e: React.MouseEvent, targetProject: StudioProject) => {
    e.stopPropagation();
    try {
      await fetch(`/api/projects/${targetProject.id}`, { method: 'DELETE' });
      const user = authUserRef.current;
      if (user) {
        await deleteProjectFromFirestore(user.uid, targetProject.id);
      }
      const remaining = projects.filter((p) => p.id !== targetProject.id);
      setProjects(remaining);
      if (project.id === targetProject.id) {
        if (remaining.length > 0) {
          await handleSelectProject(remaining[0]);
        } else {
          const castIds =
            characters.length > 0
              ? characters.slice(0, 3).map((c) => c.id)
              : ['char_luna', 'char_milo'];
          setProject(createBlankProject(castIds));
          setPipelineStage('setup');
        }
      }
      setBanner({
        type: 'info',
        message: `Deleted project "${targetProject.title}".`,
      });
    } catch (err) {
      setBanner({
        type: 'error',
        message: err instanceof Error ? err.message : 'Could not delete project.',
      });
    }
  };

  const handleCharacterSavedCloud = async (char: CharacterProfile) => {
    const user = authUserRef.current;
    if (!user) return;
    await upsertCharacterInFirestore(user.uid, char);
  };

  const handleCharacterDeletedCloud = async (charId: string) => {
    const user = authUserRef.current;
    if (!user) return;
    await deleteCharacterInFirestore(charId);
  };

  const handleCharactersImportedCloud = async (imported: CharacterProfile[]) => {
    const user = authUserRef.current;
    if (!user) return;
    for (const char of imported) {
      await upsertCharacterInFirestore(user.uid, char);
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

  // Characters eligible for the active project: Global Vault + characters scoped to this project
  const projectAvailableCharacters = useMemo(
    () => characters.filter((c) => !c.projectId || c.projectId === project.id),
    [characters, project.id]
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
        audio: audioAsset,
        scenes: [],
        approvedForGeneration: false,
      };
      await persistProject(updated, true);
      setBanner({
        type: 'success',
        message: `Loaded "${audioAsset.originalName}" (${formatTimecode(audioAsset.durationSec)}). Click Analyze Audio to preview the scene timeline before generation.`,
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

  // Load real synthesized sample lullaby + curated Twinkle Star timeline
  const handleLoadSampleProject = async () => {
    setUploadingAudio(true);
    setBanner(null);
    try {
      const audioRes = await fetch('/api/audio/sample', { method: 'POST' });
      const audioData = await audioRes.json();
      if (!audioRes.ok) throw new Error(audioData.error || 'Failed to create sample lullaby.');

      const castIds =
        characters.length > 0 ? characters.slice(0, 3).map((c) => c.id) : project.castCharacterIds;

      const analyzeRes = await fetch(`/api/projects/${project.id}/analyze`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          mode: 'local_grid',
          audio: audioData.audio,
          concept:
            'Luna, Milo the Bear, and Pip the Owl gather on a lantern-lit twilight hilltop meadow singing Twinkle, Twinkle Little Star under a glowing crescent moon.',
          visualStyle: VISUAL_STYLES[0],
          castCharacterIds: castIds,
          title: 'Twinkle Twinkle Starry Meadow',
        }),
      });
      const analyzeData = await analyzeRes.json();
      if (!analyzeRes.ok) throw new Error(analyzeData.error || 'Could not build sample timeline.');

      const updated: StudioProject = {
        ...project,
        title: 'Twinkle Twinkle Starry Meadow',
        concept:
          'Luna, Milo the Bear, and Pip the Owl gather on a lantern-lit twilight hilltop meadow singing Twinkle, Twinkle Little Star under a glowing crescent moon.',
        audio: audioData.audio,
        castCharacterIds: castIds,
        scenes: analyzeData.scenes || [],
        approvedForGeneration: false,
      };
      await persistProject(updated, true);
      setActiveTab('pipeline');
      setPipelineStage('review');
      setBanner({
        type: 'info',
        message:
          'Sample project loaded with real audio & 4 beat-aligned scenes. Inspect the timeline, character cast, Shorts highlights, and credit estimate below.',
      });
    } catch (err) {
      setBanner({
        type: 'error',
        message: err instanceof Error ? err.message : 'Could not load sample project.',
      });
    } finally {
      setUploadingAudio(false);
    }
  };

  // Analyze audio into scene timeline (AI or Zero-Credit Local Beat Grid)
  const handleAnalyzeAudio = async (mode: 'ai' | 'local_grid') => {
    if (!project.audio) {
      setBanner({
        type: 'error',
        message: 'Upload a nursery rhyme audio file (or load the sample lullaby) first.',
      });
      return;
    }
    if (
      mode === 'ai' &&
      projectBudgetRemaining !== null &&
      projectBudgetRemaining < CREDIT_RATES.audioAnalysisAndPlan
    ) {
      setBanner({
        type: 'error',
        message: `Project budget limit reached: AI audio analysis requires ${CREDIT_RATES.audioAnalysisAndPlan} credits, but only ${projectBudgetRemaining} credits remain in "${project.title}"'s budget. Raise the project budget in Credits & Cost or use Local Beat-Grid (0 credits).`,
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
          mode,
          audio: project.audio,
          concept: project.concept,
          visualStyle: project.visualStyle,
          castCharacterIds: project.castCharacterIds,
          title: project.title,
        }),
      });
      const data = await res.json();
      if (!res.ok) throw new Error(data.error || 'Timeline analysis failed.');

      const updated: StudioProject = {
        ...project,
        scenes: data.scenes || [],
        approvedForGeneration: false,
      };
      await persistProject(updated, true);
      setPipelineStage('review');
      if (mode === 'ai') await refreshLedger();
      setBanner({
        type: 'success',
        message:
          mode === 'ai'
            ? `AI mapped ${data.scenes.length} lip-synced scenes and flagged recommended 9:16 Shorts highlights. Review & approve below before video generation.`
            : `Built ${data.scenes.length}-scene local timeline grid (0 credits). Review lyrics, characters, and Shorts highlights below before approving.`,
      });
    } catch (err) {
      setBanner({
        type: 'error',
        message: err instanceof Error ? err.message : 'Audio analysis failed.',
      });
    } finally {
      setAnalyzing(false);
    }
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
    const lead = project.castCharacterIds[0] || characters[0]?.id || 'char_luna';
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
        const next = normalizeFollowingScenes(
          [
            ...project.scenes.slice(0, splitIdx),
            firstHalf,
            secondHalf,
            ...project.scenes.slice(splitIdx + 1),
          ],
          splitIdx,
          characters.filter((c) => project.castCharacterIds.includes(c.id))
        );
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
      characterIds: [lead],
      singingCharacterId: lead,
      lipSyncIntensity: 'full_singing',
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
      characters.filter((c) => project.castCharacterIds.includes(c.id))
    );
    persistProject({
      ...project,
      scenes: nextWithCreated,
      approvedForGeneration: false,
    });
  };

  const handleDeleteScene = (sceneId: string) => {
    const idx = project.scenes.findIndex((s) => s.id === sceneId);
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
      characters.filter((c) => project.castCharacterIds.includes(c.id))
    );
    persistProject({ ...project, scenes: normalized, approvedForGeneration: false });
  };

  const handleUpdateDeliverables = (patch: Partial<OutputDeliverables>) => {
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
      await persistProject(updated, true);
      setActiveTab('exports');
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

  // Generate single scene clip via Gemini Omni Flash
  const generateSingleSceneClip = async (
    workingProject: StudioProject,
    scene: ScenePlan,
    ratio: AspectRatioTarget
  ): Promise<StudioProject> => {
    setGeneratingSceneId(scene.id);
    setGenerationStatusMsg(
      `Generating Scene ${scene.index} (${ratio} · ${scene.durationSec}s) with locked character references...`
    );

    const res = await fetch(`/api/projects/${workingProject.id}/generate-scene`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        scene,
        aspectRatio: ratio,
        resolution: workingProject.deliverables.resolution,
        visualStyle: workingProject.visualStyle,
        projectTitle: workingProject.title,
      }),
    });
    const data = await res.json();
    if (!res.ok) {
      throw new Error(data.error || `Scene ${scene.index} generation failed.`);
    }

    const updatedScenes = workingProject.scenes.map((sc) => {
      if (sc.id !== scene.id) return sc;
      if (ratio === '16:9') {
        return { ...sc, clip16x9Url: data.clipUrl, status16x9: 'ready' as const, errorMessage: undefined };
      }
      return { ...sc, clip9x16Url: data.clipUrl, status9x16: 'ready' as const, errorMessage: undefined };
    });

    const nextProj = { ...workingProject, scenes: updatedScenes };
    await persistProject(nextProj, true);
    await refreshLedger();
    return nextProj;
  };

  // Full automated approved pipeline runner
  const handleApproveAndGenerate = async () => {
    if (!project.approvedForGeneration) return;
    if (projectBudgetRemaining !== null && projectBudgetRemaining < estimate.totalCredits) {
      setBanner({
        type: 'error',
        message: `Generation stopped: Estimated spend (${estimate.totalCredits} credits) exceeds "${project.title}"'s remaining credit budget (${projectBudgetRemaining} credits left of ${projectCreditBudget} credits). Reduce cost or raise this project's credit limit.`,
      });
      return;
    }
    setIsGenerating(true);
    setBanner(null);

    let working: StudioProject = {
      ...project,
      approvedAt: new Date().toISOString(),
    };

    try {
      setActiveTab('exports');

      // 1. Generate unique 16:9 scenes if requested (or needed for 9:16 Smart Reframe)
      const needs16x9 =
        working.deliverables.generate16x9 ||
        (working.deliverables.generate9x16 &&
          working.deliverables.shortsMode === 'reframe_highlights');

      if (needs16x9) {
        for (const sc of working.scenes) {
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
          working = await generateSingleSceneClip(working, sc, '16:9');
        }
      }

      // 2. Generate native 9:16 clips if user selected native_highlights or native_full
      if (
        working.deliverables.generate9x16 &&
        working.deliverables.shortsMode !== 'reframe_highlights'
      ) {
        const scenesFor9x16 =
          working.deliverables.shortsMode === 'native_highlights'
            ? working.scenes.filter((s) => s.includeInShort)
            : working.scenes;

        for (const sc of scenesFor9x16) {
          if (working.deliverables.enableChorusReuse && sc.reuseSourceSceneId) {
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

  // Re-roll a single scene clip
  const handleRegenerateSingleScene = async (scene: ScenePlan, ratio: AspectRatioTarget) => {
    const perSec =
      project.deliverables.resolution === '1080p'
        ? CREDIT_RATES.videoPerSec1080p
        : CREDIT_RATES.videoPerSec720p;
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

    const perSec =
      project.deliverables.resolution === '1080p'
        ? CREDIT_RATES.videoPerSec1080p
        : CREDIT_RATES.videoPerSec720p;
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
    const globalChars = characters.filter((c) => !c.projectId);
    const castIds =
      globalChars.length > 0 ? globalChars.slice(0, 3).map((c) => c.id) : ['char_luna', 'char_milo'];
    const fresh = createBlankProject(castIds);
    fresh.title = `Nursery Rhyme #${projects.length + 1}`;
    fresh.concept = '';
    setActiveTab('pipeline');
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

  const tabTitles: Record<StudioTab, string> = {
    dashboard: 'Projects Dashboard',
    pipeline: pipelineStage === 'review' ? 'Timeline Review & Approval' : 'Audio & Cast Setup',
    characters: 'Character Vault',
    exports: 'Exports & 9:16 Shorts',
    credits: 'Credits & Project Budget',
    admin: 'Admin Access Control',
  };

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

  return (
    <div className="min-h-screen flex bg-[#F8FAFC] text-[#0F172A]">
      {/* Left Studio Sidebar Rail (256px) */}
      <aside className="w-[256px] shrink-0 bg-white border-r border-slate-200 hidden md:flex flex-col justify-between">
        <div>
          {/* Single-element Brand Wordmark */}
          <button
            type="button"
            onClick={() => setActiveTab('dashboard')}
            className="w-full h-14 px-5 border-b border-slate-200 flex items-center text-left hover:bg-slate-50/70 transition-colors"
          >
            <span className="font-display text-lg font-bold tracking-tight text-slate-900 whitespace-nowrap">
              ToneCraft
            </span>
          </button>

          {/* Primary Navigation */}
          <nav className="p-3 space-y-1">
            {(
              [
                {
                  id: 'dashboard',
                  label: 'Projects Dashboard',
                  icon: LayoutGrid,
                  meta: `${projects.length}`,
                },
                { id: 'pipeline', label: 'Production Pipeline', icon: Clapperboard },
                {
                  id: 'characters',
                  label: 'Character Vault',
                  icon: Users,
                  meta: `${projectAvailableCharacters.length}`,
                },
                { id: 'exports', label: 'Exports & Shorts', icon: Download },
                {
                  id: 'credits',
                  label: 'Credits & Budget',
                  icon: Coins,
                  meta: projectCreditBudget ? `${projectCreditBudget} cap` : undefined,
                },
                ...(isAdmin
                  ? [
                      {
                        id: 'admin' as StudioTab,
                        label: 'Admin Access',
                        icon: ShieldCheck,
                      },
                    ]
                  : []),
              ] as Array<{
                id: StudioTab;
                label: string;
                icon: React.ComponentType<{ className?: string }>;
                meta?: string;
              }>
            ).map((item) => {
              const Icon = item.icon;
              const active = activeTab === item.id;
              return (
                <button
                  key={item.id}
                  type="button"
                  onClick={() => setActiveTab(item.id)}
                  className={`w-full px-3 py-2.5 rounded-lg text-sm font-medium flex items-center justify-between gap-2 transition-colors whitespace-nowrap ${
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
                      className={`text-[11px] font-mono tabular-nums ${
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

          {/* Quick Project Switcher */}
          <div className="mt-4 px-4 pt-4 border-t border-slate-100">
            <div className="flex items-center justify-between mb-2">
              <span className="text-xs font-semibold text-slate-500">Saved Projects</span>
              <button
                type="button"
                onClick={handleNewProject}
                className="text-xs font-medium text-[#2563EB] hover:text-blue-700 flex items-center gap-1"
              >
                <Plus className="w-3 h-3" />
                New
              </button>
            </div>
            <div className="space-y-1 max-h-52 overflow-y-auto">
              {projects.length === 0 ? (
                <div className="text-xs text-slate-400 py-2">
                  Create a project to save it in Firestore.
                </div>
              ) : (
                projects.map((p) => {
                  const count = p.scenes.length || p.sceneCount || 0;
                  const active = p.id === project.id && activeTab !== 'dashboard';
                  return (
                    <div
                      key={p.id}
                      onClick={() => handleSelectProject(p)}
                      role="button"
                      tabIndex={0}
                      onKeyDown={(e) => {
                        if (e.key === 'Enter' || e.key === ' ') {
                          e.preventDefault();
                          handleSelectProject(p);
                        }
                      }}
                      className={`group w-full text-left px-2.5 py-2 rounded-lg text-xs transition-colors flex items-start justify-between gap-2 cursor-pointer ${
                        active
                          ? 'bg-blue-50 text-[#1D4ED8] font-medium'
                          : 'text-slate-600 hover:bg-slate-100'
                      }`}
                    >
                      <div className="min-w-0 flex-1">
                        <div className="truncate">{p.title}</div>
                        <div className="text-[11px] text-slate-400 font-mono tabular-nums mt-0.5">
                          {loadingProjectId === p.id
                            ? 'Loading scenes...'
                            : `${count} scenes · ${p.audio ? formatTimecode(p.audio.durationSec) : 'No audio'}`}
                        </div>
                      </div>
                      <button
                        type="button"
                        onClick={(e) => handleDeleteProject(e, p)}
                        className="p-1 text-slate-400 hover:text-red-600 opacity-0 group-hover:opacity-100 focus:opacity-100 rounded transition-opacity shrink-0"
                        title={`Delete ${p.title}`}
                        aria-label={`Delete ${p.title}`}
                      >
                        <Trash2 className="w-3.5 h-3.5" />
                      </button>
                    </div>
                  );
                })
              )}
            </div>
          </div>
        </div>

        {/* Cloud Sync & Studio Status Footer */}
        <div className="border-t border-slate-200 divide-y divide-slate-100">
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
              className="w-full px-2.5 py-1.5 text-[11px] font-medium text-slate-700 bg-slate-100 hover:bg-slate-200 disabled:opacity-50 rounded-md transition-colors"
            >
              {cloudLoading ? 'Syncing Vault & Project...' : 'Backup Cast & Project to Cloud'}
            </button>
          </div>

          {/* Quiet Gemini API Readiness Note */}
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
      </aside>

      {/* Right Main Viewport */}
      <div className="flex-1 flex flex-col min-w-0">
        {/* Top Bar Contract: Breadcrumb on left, Save Project + User Profile on top right */}
        <header className="h-14 bg-white border-b border-slate-200 px-6 flex items-center justify-between gap-4 shrink-0">
          <div className="flex items-center gap-2 text-sm min-w-0">
            <span className="font-display font-bold text-slate-900 md:hidden whitespace-nowrap">
              ToneCraft
            </span>
            <button
              type="button"
              onClick={() => setActiveTab('dashboard')}
              className="text-slate-500 hover:text-slate-900 hidden sm:inline whitespace-nowrap transition-colors"
            >
              ToneCraft
            </button>
            <span className="text-slate-300 hidden sm:inline">/</span>
            <span className="text-slate-600 hidden sm:inline whitespace-nowrap">
              {tabTitles[activeTab]}
            </span>
            {activeTab !== 'dashboard' && activeTab !== 'admin' && (
              <>
                <span className="text-slate-300">/</span>
                <span className="font-semibold text-slate-900 truncate">{project.title}</span>
              </>
            )}
          </div>

          <div className="flex items-center gap-3 shrink-0">
            {activeTab !== 'dashboard' && activeTab !== 'admin' && (
              <button
                type="button"
                disabled={saveState === 'saving'}
                onClick={handleManualSaveProject}
                className="px-3 py-1.5 text-xs font-medium text-slate-700 bg-white border border-slate-300 hover:bg-slate-50 disabled:opacity-50 rounded-lg transition-colors flex items-center gap-1.5 whitespace-nowrap shrink-0"
              >
                {saveState === 'saved' ? (
                  <Check className="w-3.5 h-3.5 text-emerald-600" />
                ) : (
                  <Save className="w-3.5 h-3.5" />
                )}
                {saveState === 'saving'
                  ? 'Saving...'
                  : saveState === 'dirty'
                    ? 'Save Changes'
                    : saveState === 'saved'
                      ? 'Saved to Cloud'
                      : 'Save Project'}
              </button>
            )}

            {/* Signed-in User Profile (Top Right) */}
            <div className="flex items-center gap-2.5 pl-3 border-l border-slate-200 shrink-0">
              {authUser.photoURL ? (
                <img
                  src={authUser.photoURL}
                  alt={authUser.displayName || authUser.email || 'User'}
                  referrerPolicy="no-referrer"
                  className="w-8 h-8 rounded-full object-cover border border-slate-200 shrink-0"
                />
              ) : (
                <div className="w-8 h-8 rounded-full bg-slate-900 text-white text-xs font-bold flex items-center justify-center shrink-0">
                  {userInitials}
                </div>
              )}
              <div className="hidden sm:block text-left leading-tight max-w-[180px]">
                <div className="flex items-center gap-1.5">
                  <span className="text-xs font-semibold text-slate-900 truncate">
                    {authUser.displayName || 'ToneCraft Creator'}
                  </span>
                  {isAdmin && (
                    <span className="text-[10px] font-semibold px-1.5 py-0.5 rounded bg-blue-50 text-[#2563EB] border border-blue-200 shrink-0">
                      Admin
                    </span>
                  )}
                </div>
                <div className="text-[11px] text-slate-500 truncate">{authUser.email}</div>
              </div>
              <button
                type="button"
                disabled={authBusy}
                onClick={handleSignOut}
                className="p-1.5 text-slate-400 hover:text-red-600 hover:bg-red-50 rounded-md transition-colors shrink-0"
                title="Sign out"
                aria-label="Sign out"
              >
                <LogOut className="w-4 h-4" />
              </button>
            </div>
          </div>
        </header>

        {/* Mobile Tab Switcher */}
        <div className="md:hidden bg-white border-b border-slate-200 px-4 py-2 flex items-center gap-1 overflow-x-auto">
          {(
            [
              { id: 'dashboard', label: 'Projects' },
              { id: 'pipeline', label: 'Pipeline' },
              { id: 'characters', label: 'Characters' },
              { id: 'exports', label: 'Exports' },
              { id: 'credits', label: 'Budget' },
              ...(isAdmin ? [{ id: 'admin' as StudioTab, label: 'Admin' }] : []),
            ] as Array<{ id: StudioTab; label: string }>
          ).map((t) => (
            <button
              key={t.id}
              type="button"
              onClick={() => setActiveTab(t.id)}
              className={`px-3 py-1.5 text-xs font-medium rounded-md whitespace-nowrap ${
                activeTab === t.id ? 'bg-slate-900 text-white' : 'text-slate-600'
              }`}
            >
              {t.label}
            </button>
          ))}
        </div>

        {/* Main Scrollable Content Canvas */}
        <main className="flex-1 overflow-y-auto px-6 py-7 max-w-[1360px] w-full mx-auto space-y-6">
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

          {/* TAB 0: FIREBASE PROJECTS DASHBOARD */}
          {activeTab === 'dashboard' && (
            <ProjectsDashboardView
              user={authUser}
              isAdmin={isAdmin}
              projects={projects}
              cloudProjectIds={cloudProjectIds}
              activeProjectId={project.id}
              characters={characters}
              ledger={ledger}
              cloudLoading={cloudLoading}
              loadingProjectId={loadingProjectId}
              onOpenProject={handleSelectProject}
              onCreateProject={handleNewProject}
              onLoadSampleProject={handleLoadSampleProject}
              onDeleteProject={handleDeleteProject}
              onRefreshCloud={() => syncFromCloud(authUser, false)}
              onSyncProjectToCloud={handleSyncSingleProjectToCloud}
              onOpenCharacters={() => setActiveTab('characters')}
              onOpenCredits={() => setActiveTab('credits')}
              onOpenAdmin={isAdmin ? () => setActiveTab('admin') : undefined}
            />
          )}

          {/* TAB 1: PRODUCTION PIPELINE */}
          {activeTab === 'pipeline' && (
            <div className="space-y-6">
              {/* Stage Navigation Bar */}
              <div className="flex flex-wrap items-center justify-between gap-4 border-b border-slate-200 pb-4">
                <div className="flex items-center gap-2">
                  <button
                    type="button"
                    onClick={() => setPipelineStage('setup')}
                    className={`px-3.5 py-2 text-xs font-semibold rounded-lg transition-colors whitespace-nowrap ${
                      pipelineStage === 'setup'
                        ? 'bg-[#0F172A] text-white'
                        : 'bg-white border border-slate-200 text-slate-600 hover:text-slate-900'
                    }`}
                  >
                    01. Audio, Concept &amp; Cast
                  </button>
                  <span className="text-slate-300">/</span>
                  <button
                    type="button"
                    disabled={project.scenes.length === 0}
                    onClick={() => setPipelineStage('review')}
                    className={`px-3.5 py-2 text-xs font-semibold rounded-lg transition-colors whitespace-nowrap disabled:opacity-40 ${
                      pipelineStage === 'review'
                        ? 'bg-[#0F172A] text-white'
                        : 'bg-white border border-slate-200 text-slate-600 hover:text-slate-900'
                    }`}
                  >
                    02. Timeline Review &amp; Approval ({project.scenes.length})
                  </button>
                  <span className="text-slate-300">/</span>
                  <button
                    type="button"
                    onClick={() => setActiveTab('exports')}
                    className="px-3.5 py-2 text-xs font-semibold rounded-lg bg-white border border-slate-200 text-slate-600 hover:text-slate-900 transition-colors whitespace-nowrap"
                  >
                    03. Exports &amp; Shorts
                  </button>
                </div>

                {pipelineStage === 'setup' && (
                  <button
                    type="button"
                    disabled={uploadingAudio}
                    onClick={handleLoadSampleProject}
                    className="px-3.5 py-2 text-xs font-medium text-[#2563EB] bg-blue-50 hover:bg-blue-100 rounded-lg transition-colors flex items-center gap-1.5 whitespace-nowrap shrink-0"
                  >
                    <Music className="w-3.5 h-3.5" />
                    {uploadingAudio ? 'Preparing Sample...' : 'Load Sample Lullaby Project'}
                  </button>
                )}
              </div>

              {/* STAGE 1: AUDIO, CONCEPT & REUSABLE CAST SETUP */}
              {pipelineStage === 'setup' && (
                <div className="grid grid-cols-1 lg:grid-cols-12 gap-6 items-start">
                  {/* Left: Audio & Story Direction */}
                  <div className="lg:col-span-7 space-y-5">
                    {/* Audio Master Upload */}
                    <div className="bg-white border border-slate-200 rounded-xl p-5 space-y-4">
                      <div className="flex items-center justify-between gap-2">
                        <div>
                          <h2 className="text-base font-semibold text-slate-900">
                            Master Nursery Rhyme Audio
                          </h2>
                          <p className="text-xs text-slate-500 mt-0.5">
                            Every scene cut and lip-sync window locks automatically to this audio track—no CapCut syncing required.
                          </p>
                        </div>
                        {project.audio && (
                          <span className="text-xs font-mono tabular-nums text-emerald-700 font-medium whitespace-nowrap">
                            {formatTimecode(project.audio.durationSec)} ready
                          </span>
                        )}
                      </div>

                      <label className="flex flex-col items-center justify-center border border-dashed border-slate-300 hover:border-[#2563EB] bg-slate-50/70 rounded-xl p-6 cursor-pointer transition-colors">
                        <Upload className="w-6 h-6 text-slate-400 mb-2" />
                        <span className="text-sm font-semibold text-slate-800">
                          {uploadingAudio
                            ? 'Inspecting audio duration via FFprobe...'
                            : project.audio
                              ? `Replace Audio (${project.audio.originalName})`
                              : 'Upload Nursery Rhyme Audio (MP3, WAV, M4A, OGG)'}
                        </span>
                        <span className="text-xs text-slate-500 mt-1">
                          Exact duration &amp; waveform analyzed locally on upload (0 credits)
                        </span>
                        <input
                          type="file"
                          accept="audio/*"
                          className="hidden"
                          onChange={(e) => handleAudioUpload(e.target.files?.[0] || null)}
                        />
                      </label>

                      {project.audio && (
                        <div className="flex items-center justify-between gap-3 px-3.5 py-2.5 rounded-lg bg-slate-50 border border-slate-200">
                          <div className="flex items-center gap-2.5 min-w-0">
                            <FileAudio className="w-4 h-4 text-[#2563EB] shrink-0" />
                            <div className="min-w-0">
                              <div className="text-xs font-semibold text-slate-900 truncate">
                                {project.audio.originalName}
                              </div>
                              <div className="text-[11px] text-slate-500 font-mono tabular-nums">
                                Duration {formatTimecode(project.audio.durationSec)} ·{' '}
                                {project.audio.sampleRate || 44100} Hz
                              </div>
                            </div>
                          </div>
                          <audio src={project.audio.url} controls className="h-8 max-w-[220px]" />
                        </div>
                      )}
                    </div>

                    {/* Concept & Art Direction */}
                    <div className="bg-white border border-slate-200 rounded-xl p-5 space-y-4">
                      <h2 className="text-base font-semibold text-slate-900">
                        Concept &amp; Visual Direction
                      </h2>

                      <div className="grid grid-cols-1 sm:grid-cols-2 gap-3.5">
                        <div>
                          <label className="block text-xs font-medium text-slate-700 mb-1">
                            YouTube Video Title
                          </label>
                          <input
                            type="text"
                            value={project.title}
                            onChange={(e) => persistProject({ ...project, title: e.target.value })}
                            placeholder="e.g., Wheels on the Bus — Cozy Village"
                            className="w-full px-3 py-2 text-sm bg-white border border-slate-300 rounded-lg focus:outline-none focus:ring-2 focus:ring-[#2563EB]/20 focus:border-[#2563EB]"
                          />
                        </div>
                        <div>
                          <label className="block text-xs font-medium text-slate-700 mb-1">
                            Consistent Visual Art Style
                          </label>
                          <select
                            value={project.visualStyle}
                            onChange={(e) =>
                              persistProject({ ...project, visualStyle: e.target.value })
                            }
                            className="w-full px-3 py-2 text-sm bg-white border border-slate-300 rounded-lg focus:outline-none focus:ring-2 focus:ring-[#2563EB]/20 focus:border-[#2563EB]"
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
                        <label className="block text-xs font-medium text-slate-700 mb-1">
                          Story Concept &amp; Setting
                        </label>
                        <textarea
                          rows={3}
                          value={project.concept}
                          onChange={(e) => persistProject({ ...project, concept: e.target.value })}
                          placeholder="Describe the world, props, lighting, and how your characters interact across the rhyme..."
                          className="w-full px-3 py-2 text-sm bg-white border border-slate-300 rounded-lg focus:outline-none focus:ring-2 focus:ring-[#2563EB]/20 focus:border-[#2563EB]"
                        />
                      </div>
                    </div>
                  </div>

                  {/* Right: Reusable Cast Selection + Analyze Actions */}
                  <div className="lg:col-span-5 space-y-5">
                    <div className="bg-white border border-slate-200 rounded-xl p-5 space-y-4">
                      <div className="flex items-center justify-between gap-2">
                        <div>
                          <h2 className="text-base font-semibold text-slate-900">
                            Reusable Character Cast
                          </h2>
                          <p className="text-xs text-slate-500 mt-0.5">
                            Selected characters are locked across every scene in this video.
                          </p>
                        </div>
                        <button
                          type="button"
                          onClick={() => setActiveTab('characters')}
                          className="text-xs font-medium text-[#2563EB] hover:text-blue-700 whitespace-nowrap"
                        >
                          + Add Character
                        </button>
                      </div>

                      <div className="space-y-2.5">
                        {projectAvailableCharacters.map((ch) => {
                          const selected = project.castCharacterIds.includes(ch.id);
                          const isProjectOnly = ch.projectId === project.id;
                          return (
                            <button
                              key={ch.id}
                              type="button"
                              onClick={() => handleToggleCast(ch.id)}
                              className={`w-full flex items-center gap-3 p-2.5 rounded-lg border text-left transition-colors ${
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
                                  <span className="text-xs font-semibold text-slate-900 truncate">
                                    {ch.name}
                                  </span>
                                  <span
                                    className={`inline-flex items-center gap-0.5 text-[10px] font-medium px-1.5 py-0.5 rounded shrink-0 ${
                                      isProjectOnly
                                        ? 'bg-indigo-50 text-indigo-700'
                                        : 'bg-slate-100 text-slate-600'
                                    }`}
                                  >
                                    {isProjectOnly ? (
                                      <>
                                        <Folder className="w-2.5 h-2.5" />
                                        Project
                                      </>
                                    ) : (
                                      <>
                                        <Globe className="w-2.5 h-2.5" />
                                        Global
                                      </>
                                    )}
                                  </span>
                                </div>
                                <div className="text-[11px] text-slate-500">
                                  {ch.role} ·{' '}
                                  {ch.referenceImages.length > 0
                                    ? `${ch.referenceImages.length} ref image${ch.referenceImages.length === 1 ? '' : 's'}`
                                    : 'Written description'}
                                </div>
                              </div>
                              <div
                                className={`w-5 h-5 rounded-md border flex items-center justify-center shrink-0 ${
                                  selected
                                    ? 'bg-[#2563EB] border-[#2563EB] text-white'
                                    : 'border-slate-300 bg-white'
                                }`}
                              >
                                {selected && <Check className="w-3.5 h-3.5" />}
                              </div>
                            </button>
                          );
                        })}
                      </div>
                    </div>

                    {/* Analyze Audio -> Build Pre-Generation Review Timeline */}
                    <div className="bg-white border border-slate-200 rounded-xl p-5 space-y-3.5">
                      <div>
                        <h3 className="text-sm font-semibold text-slate-900">
                          Step 2: Build Review Timeline (No Video Generated Yet)
                        </h3>
                        <p className="text-xs text-slate-500 mt-1">
                          Nothing will generate until you inspect the scene timeline, characters involved, 9:16 Shorts recommendations, and project budget cap on the next screen.
                        </p>
                      </div>

                      <button
                        type="button"
                        disabled={
                          analyzing ||
                          !project.audio ||
                          (projectBudgetRemaining !== null &&
                            projectBudgetRemaining < CREDIT_RATES.audioAnalysisAndPlan)
                        }
                        onClick={() => handleAnalyzeAudio('ai')}
                        className="w-full px-4 py-2.5 text-sm font-semibold text-white bg-[#2563EB] hover:bg-blue-700 disabled:bg-slate-300 rounded-lg transition-colors flex items-center justify-center gap-2"
                      >
                        <Wand2 className="w-4 h-4" />
                        {analyzing
                          ? 'Transcribing & Mapping Scenes...'
                          : projectBudgetRemaining !== null &&
                              projectBudgetRemaining < CREDIT_RATES.audioAnalysisAndPlan
                            ? `Over Project Budget (Need ${CREDIT_RATES.audioAnalysisAndPlan} credits)`
                            : `Analyze Audio & Recommend Shorts (${CREDIT_RATES.audioAnalysisAndPlan} credits)`}
                      </button>

                      <button
                        type="button"
                        disabled={analyzing || !project.audio}
                        onClick={() => handleAnalyzeAudio('local_grid')}
                        className="w-full px-4 py-2 text-xs font-medium text-slate-700 bg-slate-100 hover:bg-slate-200 disabled:opacity-40 rounded-lg transition-colors"
                      >
                        Build Local Beat-Grid Timeline (0 credits · Works Without API Key)
                      </button>
                    </div>
                  </div>
                </div>
              )}

              {/* STAGE 2: MANDATORY PRE-GENERATION TIMELINE REVIEW & APPROVAL GATE */}
              {pipelineStage === 'review' && project.audio && (
                <TimelineReviewGate
                  audio={project.audio}
                  scenes={project.scenes}
                  characters={projectAvailableCharacters}
                  castCharacterIds={project.castCharacterIds}
                  deliverables={project.deliverables}
                  estimate={estimate}
                  projectCreditBudget={projectCreditBudget}
                  projectSpentCredits={projectSpentCredits}
                  approved={project.approvedForGeneration}
                  studioStatus={studioStatus}
                  isGenerating={isGenerating}
                  isAssembling={isAssembling}
                  onUpdateScene={handleUpdateScene}
                  onReplaceScenes={handleReplaceScenes}
                  onAddScene={handleAddScene}
                  onDeleteScene={handleDeleteScene}
                  onUpdateDeliverables={handleUpdateDeliverables}
                  onUpdateProjectCreditBudget={handleUpdateProjectCreditBudget}
                  onSetApproved={(val) =>
                    persistProject({ ...project, approvedForGeneration: val })
                  }
                  onApproveAndGenerate={handleApproveAndGenerate}
                  onRenderAnimaticPreview={(ratio) =>
                    handleAssemble(ratio, { allowAnimaticFallback: true })
                  }
                  onOpenCreditsTab={() => setActiveTab('credits')}
                />
              )}
            </div>
          )}

          {/* TAB 2: GLOBAL & PROJECT CHARACTER VAULT */}
          {activeTab === 'characters' && (
            <CharacterVaultView
              characters={characters}
              activeCastIds={project.castCharacterIds}
              activeProjectId={project.id}
              activeProjectTitle={project.title}
              studioStatus={studioStatus}
              projectBudgetRemaining={projectBudgetRemaining}
              isCloudSignedIn={Boolean(authUser)}
              onToggleCast={handleToggleCast}
              onCharactersChanged={refreshCharacters}
              onCharacterSaved={handleCharacterSavedCloud}
              onCharacterDeleted={handleCharacterDeletedCloud}
              onCharactersImported={handleCharactersImportedCloud}
              onInfo={(msg) => setBanner({ type: 'success', message: msg })}
              onError={(msg) => setBanner({ type: 'error', message: msg })}
            />
          )}

          {/* TAB 3: EXPORTS & POST-GENERATION SHORTS */}
          {activeTab === 'exports' && (
            <ExportsShortsView
              project={project}
              characters={projectAvailableCharacters}
              projectBudgetRemaining={projectBudgetRemaining}
              isGenerating={isGenerating}
              isAssembling={isAssembling}
              generatingSceneId={generatingSceneId}
              onRegenerateScene={handleRegenerateSingleScene}
              onAssemble={(format, opts) => handleAssemble(format, opts)}
              onToggleShortScene={(sceneId, include) =>
                handleUpdateScene(sceneId, { includeInShort: include })
              }
              onGenerateNativeShortsHighlights={handleGenerateNativeShortsHighlights}
            />
          )}

          {/* TAB 4: CREDITS USAGE & PER-PROJECT BUDGET CAP */}
          {activeTab === 'credits' && (
            <CreditsEconomicsView
              ledger={ledger}
              activeProjectTitle={project.title}
              projectCreditBudget={projectCreditBudget}
              projectSpentCredits={projectSpentCredits}
              estimatedProjectCredits={estimate.totalCredits}
              activeDeliverables={project.deliverables}
              onUpdateProjectCreditBudget={handleUpdateProjectCreditBudget}
              onApplyLowCostPreset={handleApplyLowCostPreset}
            />
          )}

          {/* TAB 5: ADMIN ACCESS CONTROL (ADMIN ONLY) */}
          {activeTab === 'admin' && isAdmin && (
            <AdminAccessView
              adminUid={authUser.uid}
              adminEmail={authUser.email || ''}
              onInfo={(msg) => setBanner({ type: 'success', message: msg })}
              onError={(msg) => setBanner({ type: 'error', message: msg })}
            />
          )}
        </main>
      </div>
    </div>
  );
}
