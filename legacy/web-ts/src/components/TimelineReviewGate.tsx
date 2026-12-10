import React, { useEffect, useMemo, useState } from 'react';
import {
  AlertTriangle,
  Bot,
  Check,
  CheckCircle2,
  ChevronRight,
  Copy,
  Film,
  Image as ImageIcon,
  Link2,
  Loader2,
  Merge,
  Mic,
  Minus,
  Play,
  Plus,
  RefreshCw,
  Scissors,
  ShieldCheck,
  Smartphone,
  Sparkles,
  Trash2,
  Tv,
  Wand2,
  X,
} from 'lucide-react';
import type {
  AgentModelId,
  AudioAsset,
  CharacterProfile,
  CostEstimate,
  ImageModelId,
  ImageResolution,
  OutputDeliverables,
  ProductionFlow,
  ProjectMemory,
  ScenePlan,
  ShortsMode,
  StudioStatus,
  VocalMode,
} from '../types';
import { formatTimecode } from '../lib/credits';
import {
  AGENT_MODELS,
  DEFAULT_AGENT_MODEL,
  DEFAULT_DRAFT_IMAGE_MODEL,
  DEFAULT_IMAGE_MODEL,
  getAgentModelCredits,
  getDraftFrameCredits,
  getImageModelCredits,
  getImageModelOption,
  getVideoCreditsPerSec,
  getVideoModelProfile,
  IMAGE_MODELS,
  VIDEO_MODEL_PROFILES,
} from '../lib/models';
import {
  applySceneRenameAndAdjust,
  MIN_SCENE_SEC,
  normalizeFollowingScenes,
  readjustPromptsForTimelineChange,
  rippleAdjustSceneEnd,
  rippleAdjustSceneStart,
} from '../lib/timelineSync';
import { AudioWaveformTimeline } from './AudioWaveformTimeline';

interface TimelineReviewGateProps {
  productionFlow?: ProductionFlow;
  audio: AudioAsset;
  scenes: ScenePlan[];
  characters: CharacterProfile[];
  castCharacterIds: string[];
  vocalMode: VocalMode;
  deliverables: OutputDeliverables;
  agentMemory: ProjectMemory | null | undefined;
  estimate: CostEstimate;
  projectCreditBudget: number | null;
  projectSpentCredits: number;
  approved: boolean;
  studioStatus: StudioStatus | null;
  isGenerating: boolean;
  generatingSceneId: string | null;
  isAssembling: boolean;
  isAgentDirecting: boolean;
  agentDirectingSceneId: string | null;
  generatingFrameSceneId: string | null;
  generatingFrameTier: 'draft' | 'final' | null;
  batchFramesBusy: 'draft' | 'final' | null;
  onUpdateVocalMode: (mode: VocalMode, applyToExistingScenes?: boolean) => void;
  onUpdateScene: (sceneId: string, patch: Partial<ScenePlan>) => void;
  onReplaceScenes: (nextScenes: ScenePlan[]) => void;
  onAddScene: () => void;
  onDeleteScene: (sceneId: string) => void;
  onUpdateDeliverables: (patch: Partial<OutputDeliverables>) => void;
  onUpdateProjectCreditBudget: (nextBudget: number | null) => void;
  onUpdateAgentMemory: (memory: ProjectMemory) => void;
  onAgentDirect: (
    scope: 'all' | 'single',
    targetSceneId?: string,
    customInstruction?: string
  ) => Promise<void>;
  onGenerateFrame: (
    scene: ScenePlan,
    tier: 'draft' | 'final',
    options?: { repromptInstruction?: string; useCurrentFrameAsBase?: boolean }
  ) => Promise<void>;
  onGenerateAllFrames: (tier: 'draft' | 'final') => Promise<void>;
  onGenerateSingleSceneClip: (scene: ScenePlan, ratio: '16:9' | '9:16') => Promise<void>;
  onSetApproved: (val: boolean) => void;
  onApproveAndGenerate: () => void;
  onRenderAnimaticPreview: (format: '16:9' | '9:16') => void;
  onOpenCreditsTab: () => void;
  onOpenModelsView?: () => void;
}

const SECTION_PRESETS: Array<ScenePlan['sectionType']> = [
  'Opening Music',
  'Hook',
  'Intro',
  'Verse',
  'Chorus',
  'Bridge',
  'Outro',
];

function parseTimeInput(raw: string): number | null {
  const clean = raw.trim();
  if (!clean) return null;
  if (clean.includes(':')) {
    const [mStr, sStr] = clean.split(':');
    const m = Number(mStr);
    const s = Number(sStr);
    if (Number.isFinite(m) && Number.isFinite(s) && m >= 0 && s >= 0) {
      return Math.round(m * 60 + s);
    }
    return null;
  }
  const n = Number(clean);
  return Number.isFinite(n) && n >= 0 ? Math.round(n) : null;
}

export const TimelineReviewGate: React.FC<TimelineReviewGateProps> = ({
  productionFlow = 'song_lyrics',
  audio,
  scenes,
  characters,
  castCharacterIds,
  vocalMode,
  deliverables,
  agentMemory,
  estimate,
  projectCreditBudget,
  projectSpentCredits,
  approved,
  studioStatus,
  isGenerating,
  generatingSceneId,
  isAssembling,
  isAgentDirecting,
  agentDirectingSceneId,
  generatingFrameSceneId,
  generatingFrameTier,
  batchFramesBusy,
  onUpdateVocalMode,
  onUpdateScene,
  onReplaceScenes,
  onAddScene,
  onDeleteScene,
  onUpdateDeliverables,
  onUpdateProjectCreditBudget,
  onUpdateAgentMemory,
  onAgentDirect,
  onGenerateFrame,
  onGenerateAllFrames,
  onGenerateSingleSceneClip,
  onSetApproved,
  onApproveAndGenerate,
  onRenderAnimaticPreview,
  onOpenCreditsTab,
  onOpenModelsView,
}) => {
  const isStoryFlow = productionFlow === 'story_voiceover';
  const activeVideoProfile = getVideoModelProfile(deliverables.resolution, deliverables.videoModel);
  const selectedAgentModel: AgentModelId = deliverables.agentModel || DEFAULT_AGENT_MODEL;
  const selectedDraftModel: ImageModelId = deliverables.draftImageModel || DEFAULT_DRAFT_IMAGE_MODEL;
  const selectedFinalModel: ImageModelId = deliverables.imageModel || DEFAULT_IMAGE_MODEL;
  const finalModelOpt = getImageModelOption(selectedFinalModel);
  const selectedFinalSize: ImageResolution =
    deliverables.imageSize && finalModelOpt.resolutions.includes(deliverables.imageSize)
      ? deliverables.imageSize
      : finalModelOpt.defaultResolution;

  const allAgentCredits = getAgentModelCredits(selectedAgentModel, 'all');
  const singleAgentCredits = getAgentModelCredits(selectedAgentModel, 'single');
  const draftFrameCredits = getDraftFrameCredits(selectedDraftModel);
  const finalFrameCredits = getImageModelCredits(selectedFinalModel, selectedFinalSize);
  const videoPerSecRate = getVideoCreditsPerSec(deliverables.resolution);

  const [activeSceneId, setActiveSceneId] = useState<string | null>(scenes[0]?.id || null);
  const [seekTrigger, setSeekTrigger] = useState<{ timeSec: number; nonce: number } | null>(null);
  const [editingTimeField, setEditingTimeField] = useState<Record<string, string>>({});
  const [sceneAgentPrompt, setSceneAgentPrompt] = useState<Record<string, string>>({});
  const [repromptDrafts, setRepromptDrafts] = useState<Record<string, string>>({});
  const [agentDrawerOpen, setAgentDrawerOpen] = useState(false);
  const [globalDirective, setGlobalDirective] = useState('');
  const [batchFrameTier, setBatchFrameTier] = useState<'draft' | 'final'>('draft');
  const [timelineAdjustedNotice, setTimelineAdjustedNotice] = useState(false);

  // Keep activeSceneId valid whenever scenes list changes (e.g. script applied or scene deleted)
  useEffect(() => {
    if (scenes.length === 0) {
      setActiveSceneId(null);
      return;
    }
    if (activeSceneId && !scenes.some((s) => s.id === activeSceneId)) {
      setActiveSceneId(scenes[0].id);
    }
  }, [scenes, activeSceneId]);

  const charMap = useMemo(() => new Map(characters.map((c) => [c.id, c])), [characters]);
  const castCharacters = useMemo(() => {
    const selected = characters.filter((c) => castCharacterIds.includes(c.id));
    return selected.length > 0 ? selected : characters;
  }, [characters, castCharacterIds]);

  const selectedSceneIdx = useMemo(
    () => (activeSceneId ? scenes.findIndex((s) => s.id === activeSceneId) : -1),
    [scenes, activeSceneId]
  );
  const selectedScene = selectedSceneIdx >= 0 ? scenes[selectedSceneIdx] : null;

  const confirmedCount = scenes.filter((s) => Boolean(s.sceneApproved)).length;
  const allScenesConfirmed = scenes.length > 0 && confirmedCount === scenes.length;
  const firstUnconfirmedScene = scenes.find((s) => !s.sceneApproved) || null;

  const frameEligibleScenes = scenes.filter(
    (s) => !(deliverables.enableChorusReuse && s.reuseSourceSceneId) && !s.extendPreviousScene
  );
  const batchFrameCredits =
    frameEligibleScenes.length *
    (batchFrameTier === 'draft' ? draftFrameCredits : finalFrameCredits);

  const recommendedCount = scenes.filter((s) => s.isRecommendedShort).length;
  const hasBudgetCap = projectCreditBudget !== null && projectCreditBudget > 0;
  const projectBudgetRemaining = hasBudgetCap
    ? Math.max(0, projectCreditBudget - projectSpentCredits)
    : null;
  const withinProjectBudget =
    projectBudgetRemaining === null || estimate.totalCredits <= projectBudgetRemaining;
  const budgetShortfall =
    projectBudgetRemaining === null
      ? 0
      : Math.max(0, estimate.totalCredits - projectBudgetRemaining);

  const memoryData: ProjectMemory = agentMemory || {
    worldBible: '',
    characterContinuity: '',
    storyArcSummary: '',
    userDirectives: '',
    sceneContinuityLog: '',
    updatedAt: '',
    version: 0,
  };

  const handleMemoryFieldChange = (
    field: keyof Pick<
      ProjectMemory,
      'worldBible' | 'characterContinuity' | 'storyArcSummary' | 'userDirectives' | 'sceneContinuityLog'
    >,
    value: string
  ) => {
    onUpdateAgentMemory({
      ...memoryData,
      [field]: value,
      updatedAt: new Date().toISOString(),
      version: Math.max(1, memoryData.version || 1),
    });
  };

  const handleJumpAndPlay = (sc: ScenePlan) => {
    setActiveSceneId(sc.id);
    setSeekTrigger({ timeSec: sc.startSec, nonce: Date.now() });
  };

  const handleTimelineScenesReplace = (nextScenes: ScenePlan[], timelineAdjusted = false) => {
    const normalized = normalizeFollowingScenes(nextScenes, 0, castCharacters, vocalMode);
    const synced = timelineAdjusted
      ? readjustPromptsForTimelineChange(scenes, normalized)
      : normalized;
    onReplaceScenes(synced);
    if (timelineAdjusted) {
      setTimelineAdjustedNotice(true);
    }
  };

  const toggleCharacterInScene = (sc: ScenePlan, charId: string) => {
    const realIdx = scenes.findIndex((item) => item.id === sc.id);
    const exists = sc.characterIds.includes(charId);
    let next = exists
      ? sc.characterIds.filter((id) => id !== charId)
      : [...sc.characterIds, charId];
    if (next.length === 0) next = [charId];
    const isNonSinging =
      sc.lipSyncIntensity === 'reaction_only' || sc.lipSyncIntensity === 'action_response';
    const nextSinger = isNonSinging
      ? null
      : sc.singingCharacterId && next.includes(sc.singingCharacterId)
        ? sc.singingCharacterId
        : next[0];
    const updated = scenes.map((item) =>
      item.id === sc.id ? { ...item, characterIds: next, singingCharacterId: nextSinger } : item
    );
    onReplaceScenes(normalizeFollowingScenes(updated, Math.max(0, realIdx), castCharacters, vocalMode));
  };

  const handleRenameScene = (sceneId: string, title: string) => {
    const next = applySceneRenameAndAdjust(scenes, sceneId, title, castCharacters, vocalMode);
    onReplaceScenes(next);
  };

  const handleAdjustSceneEnd = (sceneIdx: number, newEndSec: number) => {
    const updated = rippleAdjustSceneEnd(
      scenes,
      sceneIdx,
      newEndSec,
      audio.durationSec || 32,
      castCharacters,
      vocalMode
    );
    onReplaceScenes(updated);
    setTimelineAdjustedNotice(true);
  };

  const handleAdjustSceneStart = (sceneIdx: number, newStartSec: number) => {
    const updated = rippleAdjustSceneStart(
      scenes,
      sceneIdx,
      newStartSec,
      audio.durationSec || 32,
      castCharacters,
      vocalMode
    );
    onReplaceScenes(updated);
    setTimelineAdjustedNotice(true);
  };

  const handleMergeWithNext = (sceneIdx: number) => {
    if (sceneIdx < 0 || sceneIdx >= scenes.length - 1) return;
    const current = scenes[sceneIdx];
    const nextSc = scenes[sceneIdx + 1];
    const merged: ScenePlan = {
      ...current,
      endSec: nextSc.endSec,
      durationSec: nextSc.endSec - current.startSec,
      lyrics: [current.lyrics, nextSc.lyrics]
        .filter((t) => t && !t.startsWith('[Enter or transcribe'))
        .join(' '),
      characterIds: Array.from(new Set([...current.characterIds, ...nextSc.characterIds])),
      includeInShort: current.includeInShort || nextSc.includeInShort,
      isRecommendedShort: current.isRecommendedShort || nextSc.isRecommendedShort,
      sceneApproved: false,
    };
    const updated = [
      ...scenes.slice(0, sceneIdx),
      merged,
      ...scenes.slice(sceneIdx + 2),
    ].map((item, idx) => ({ ...item, index: idx + 1 }));
    const normalized = normalizeFollowingScenes(updated, sceneIdx, castCharacters, vocalMode);
    onReplaceScenes(readjustPromptsForTimelineChange(scenes, normalized));
    setTimelineAdjustedNotice(true);
    setActiveSceneId(merged.id);
  };

  const handleConfirmScene = (sc: ScenePlan, advanceToNext = false) => {
    onUpdateScene(sc.id, { sceneApproved: true });
    if (advanceToNext) {
      const nextUnconfirmed =
        scenes.find((item, idx) => idx > selectedSceneIdx && !item.sceneApproved) ||
        scenes.find((item) => item.id !== sc.id && !item.sceneApproved) ||
        scenes[selectedSceneIdx + 1] ||
        null;
      if (nextUnconfirmed) {
        setActiveSceneId(nextUnconfirmed.id);
      }
    }
  };

  const busyAny = isAgentDirecting || batchFramesBusy !== null || isGenerating;

  return (
    <div className="space-y-6">
      {/* ===================================================================== */}
      {/* SECTION 1 (ONLY TIMELINE WORKSPACE SECTION): SCENES BY TIMELINE       */}
      {/* ===================================================================== */}
      <section className="bg-white border border-slate-200 rounded-xl overflow-hidden">
        {/* Clean Section Header */}
        <div className="px-5 py-4 border-b border-slate-200 flex flex-wrap items-center justify-between gap-3">
          <div className="min-w-0">
            <div className="flex flex-wrap items-center gap-2">
              <h2 className="text-base font-semibold text-slate-900">Scenes by Timeline</h2>
              <span className="text-xs font-medium text-[#2563EB] bg-blue-50 border border-blue-200 rounded-md px-2 py-0.5">
                {isStoryFlow ? 'Story Script & Voice-Over' : 'Song & Lyrics'}
              </span>
            </div>
            <p className="text-xs text-slate-500 mt-0.5 font-mono tabular-nums">
              {scenes.length} scenes · {confirmedCount}/{scenes.length} confirmed ·{' '}
              {frameEligibleScenes.filter((s) => Boolean(s.finalFrameUrl || s.draftFrameUrl)).length}/
              {frameEligibleScenes.length} starting frames ready
            </p>
          </div>

          <div className="flex flex-wrap items-center gap-2 shrink-0">
            <button
              type="button"
              onClick={() => setAgentDrawerOpen((prev) => !prev)}
              className={`min-h-[38px] px-3.5 py-1.5 text-xs font-medium rounded-lg border transition-colors inline-flex items-center gap-1.5 whitespace-nowrap shrink-0 ${
                agentDrawerOpen
                  ? 'bg-[#0F172A] text-white border-[#0F172A]'
                  : 'bg-white text-slate-700 border-slate-300 hover:bg-slate-50'
              }`}
            >
              <Bot className="w-3.5 h-3.5" />
              AI Director &amp; Memory
            </button>

            <button
              type="button"
              onClick={onAddScene}
              className="min-h-[38px] px-3.5 py-1.5 text-xs font-medium text-slate-700 bg-white border border-slate-300 hover:bg-slate-50 rounded-lg transition-colors inline-flex items-center gap-1.5 whitespace-nowrap shrink-0"
            >
              <Plus className="w-3.5 h-3.5" />
              Add Scene
            </button>
          </div>
        </div>

        {/* Collapsible Drawer B: Compact Project Director Agent & Memory File */}
        {agentDrawerOpen && (
          <div className="border-b border-slate-200 bg-slate-50/70 px-5 py-4 space-y-4">
            <div className="flex flex-wrap items-start justify-between gap-3">
              <div>
                <div className="flex items-center gap-2 text-sm font-semibold text-slate-900">
                  <Bot className="w-4 h-4 text-[#2563EB]" />
                  <span>Project Director Agent &amp; Memory File</span>
                  <span className="text-xs font-mono font-normal text-slate-500">
                    · {memoryData.version > 0 ? `v${memoryData.version}` : 'not initialized'}
                  </span>
                </div>
                <p className="text-xs text-slate-500 mt-0.5">
                  Uses a low-cost LLM + persistent project memory to generate character casting, visual prompts, and animation pacing across all scenes or any individual scene.
                </p>
              </div>
              <button
                type="button"
                onClick={() => setAgentDrawerOpen(false)}
                className="h-9 w-9 rounded-lg text-slate-500 hover:text-slate-800 hover:bg-slate-200/70 flex items-center justify-center shrink-0"
                aria-label="Close AI Director drawer"
              >
                <X className="w-4 h-4" />
              </button>
            </div>

            <div className="grid grid-cols-1 md:grid-cols-3 gap-3">
              <div>
                <label className="block text-[11px] font-semibold text-slate-600 mb-1">
                  Director Agent LLM
                </label>
                <select
                  value={selectedAgentModel}
                  onChange={(e) =>
                    onUpdateDeliverables({ agentModel: e.target.value as AgentModelId })
                  }
                  className="w-full min-h-[38px] px-3 py-1.5 text-xs bg-white border border-slate-200 rounded-lg focus:outline-none focus:border-[#2563EB]"
                >
                  {AGENT_MODELS.map((m) => (
                    <option key={m.id} value={m.id}>
                      {m.name} ({m.creditsPerBatch} cr all / {m.creditsPerScene} cr scene)
                    </option>
                  ))}
                </select>
              </div>

              <div>
                <label className="block text-[11px] font-semibold text-slate-600 mb-1">
                  Low-Res Draft Frame Model
                </label>
                <select
                  value={selectedDraftModel}
                  onChange={(e) =>
                    onUpdateDeliverables({ draftImageModel: e.target.value as ImageModelId })
                  }
                  className="w-full min-h-[38px] px-3 py-1.5 text-xs bg-white border border-slate-200 rounded-lg focus:outline-none focus:border-[#2563EB]"
                >
                  {IMAGE_MODELS.map((m) => (
                    <option key={m.id} value={m.id}>
                      {m.name} ({m.draftCredits} cr / draft)
                    </option>
                  ))}
                </select>
              </div>

              <div>
                <label className="block text-[11px] font-semibold text-slate-600 mb-1">
                  Final Starting Frame Model &amp; Size
                </label>
                <div className="flex items-center gap-1.5">
                  <select
                    value={selectedFinalModel}
                    onChange={(e) => {
                      const nextId = e.target.value as ImageModelId;
                      const opt = getImageModelOption(nextId);
                      onUpdateDeliverables({
                        imageModel: nextId,
                        imageSize: opt.resolutions.includes(selectedFinalSize)
                          ? selectedFinalSize
                          : opt.defaultResolution,
                      });
                    }}
                    className="flex-1 min-w-0 min-h-[38px] px-2.5 py-1.5 text-xs bg-white border border-slate-200 rounded-lg focus:outline-none focus:border-[#2563EB]"
                  >
                    {IMAGE_MODELS.map((m) => (
                      <option key={m.id} value={m.id}>
                        {m.name}
                      </option>
                    ))}
                  </select>
                  <select
                    value={selectedFinalSize}
                    onChange={(e) =>
                      onUpdateDeliverables({ imageSize: e.target.value as ImageResolution })
                    }
                    className="w-24 min-h-[38px] px-2 py-1.5 text-xs font-mono bg-white border border-slate-200 rounded-lg focus:outline-none focus:border-[#2563EB]"
                    aria-label="Final starting frame size"
                  >
                    {finalModelOpt.resolutions.map((sz) => (
                      <option key={sz} value={sz}>
                        {sz} ({finalModelOpt.creditsBySize[sz]}cr)
                      </option>
                    ))}
                  </select>
                </div>
              </div>
            </div>

            <div className="flex flex-col sm:flex-row items-stretch sm:items-center gap-2">
              <input
                type="text"
                value={globalDirective}
                onChange={(e) => setGlobalDirective(e.target.value)}
                placeholder="Optional project-wide direction (e.g., golden hour lighting, keep Scene 2 continuous with Scene 1)..."
                className="flex-1 min-h-[40px] px-3 py-2 text-xs bg-white border border-slate-200 rounded-lg focus:outline-none focus:border-[#2563EB]"
              />
              <button
                type="button"
                disabled={busyAny || scenes.length === 0}
                onClick={async () => {
                  await onAgentDirect('all', undefined, globalDirective.trim() || undefined);
                  setGlobalDirective('');
                }}
                className="min-h-[40px] px-4 py-2 text-xs font-semibold text-white bg-[#0F172A] hover:bg-slate-800 disabled:opacity-45 rounded-lg transition-colors inline-flex items-center justify-center gap-1.5 whitespace-nowrap shrink-0"
              >
                {isAgentDirecting && !agentDirectingSceneId ? (
                  <Loader2 className="w-3.5 h-3.5 animate-spin" />
                ) : (
                  <Wand2 className="w-3.5 h-3.5" />
                )}
                AI Direct All Scenes ({allAgentCredits} cr)
              </button>
            </div>

            <div className="grid grid-cols-1 md:grid-cols-2 gap-3 pt-2 border-t border-slate-200/80">
              <div>
                <label className="block text-[11px] font-semibold text-slate-600 mb-1">
                  World Bible &amp; Visual Rules
                </label>
                <textarea
                  rows={2}
                  value={memoryData.worldBible}
                  onChange={(e) => handleMemoryFieldChange('worldBible', e.target.value)}
                  placeholder="Setting, lighting palette, textures, props..."
                  className="w-full px-3 py-1.5 text-xs bg-white border border-slate-200 rounded-lg focus:outline-none focus:border-[#2563EB]"
                />
              </div>
              <div>
                <label className="block text-[11px] font-semibold text-slate-600 mb-1">
                  Character Continuity &amp; Casting
                </label>
                <textarea
                  rows={2}
                  value={memoryData.characterContinuity}
                  onChange={(e) => handleMemoryFieldChange('characterContinuity', e.target.value)}
                  placeholder="Outfits, heights, recurring props, singer vs action roles..."
                  className="w-full px-3 py-1.5 text-xs bg-white border border-slate-200 rounded-lg focus:outline-none focus:border-[#2563EB]"
                />
              </div>
            </div>
          </div>
        )}

        {/* Waveform + Row 1 (Scenes Cards Row) + Row 2 (Aligned Starting Frame Cards Row) */}
        <AudioWaveformTimeline
          audio={audio}
          scenes={scenes}
          characters={characters}
          vocalMode={vocalMode}
          enableChorusReuse={deliverables.enableChorusReuse}
          activeSceneId={activeSceneId}
          generatingFrameSceneId={generatingFrameSceneId}
          generatingSceneId={generatingSceneId}
          onSelectScene={setActiveSceneId}
          onReplaceScenes={handleTimelineScenesReplace}
          onRenameScene={handleRenameScene}
          seekTrigger={seekTrigger}
        />

        {/* Subtle notice when timeline adjustments automatically readjusted visual & animation prompts */}
        {timelineAdjustedNotice && (
          <div className="mx-5 mb-3 px-3.5 py-2 rounded-lg bg-blue-50/70 border border-blue-200/80 flex flex-wrap items-center justify-between gap-2 text-xs text-slate-700">
            <span>
              Visual &amp; animation prompts automatically readjusted to match the updated scene timeline.
            </span>
            <div className="flex items-center gap-2 shrink-0">
              <button
                type="button"
                disabled={busyAny}
                onClick={async () => {
                  await onAgentDirect(
                    'all',
                    undefined,
                    'Readjust all visual prompts and animation/camera motion pacing to match the newly resized scene time windows.'
                  );
                  setTimelineAdjustedNotice(false);
                }}
                className="text-xs font-semibold text-[#2563EB] hover:text-blue-700 whitespace-nowrap"
              >
                Deep-Refine with AI ({allAgentCredits} cr)
              </button>
              <button
                type="button"
                onClick={() => setTimelineAdjustedNotice(false)}
                className="text-slate-400 hover:text-slate-700"
                aria-label="Dismiss notice"
              >
                <X className="w-3.5 h-3.5" />
              </button>
            </div>
          </div>
        )}

        {/* Confirmation Progress & Generate All Starting Frames Bar */}
        <div className="px-5 py-3.5 border-t border-slate-200 bg-slate-50/60 flex flex-wrap items-center justify-between gap-3">
          <div className="flex flex-wrap items-center gap-3 text-xs">
            <span
              className={`font-semibold inline-flex items-center gap-1.5 ${
                allScenesConfirmed ? 'text-emerald-700' : 'text-slate-800'
              }`}
            >
              <CheckCircle2
                className={`w-4 h-4 ${allScenesConfirmed ? 'text-emerald-600' : 'text-slate-400'}`}
              />
              <span className="font-mono tabular-nums">
                {confirmedCount}/{scenes.length}
              </span>{' '}
              scenes confirmed
            </span>

            {!allScenesConfirmed && firstUnconfirmedScene && (
              <button
                type="button"
                onClick={() => setActiveSceneId(firstUnconfirmedScene.id)}
                className="text-xs font-medium text-[#2563EB] hover:text-blue-700 whitespace-nowrap"
              >
                Review S{firstUnconfirmedScene.index}: {firstUnconfirmedScene.title} →
              </button>
            )}
          </div>

          <div className="flex flex-wrap items-center gap-2">
            {/* Quality Tier Segmented Toggle for Batch Starting Frames */}
            <div className="flex items-center gap-1 p-1 bg-slate-200/70 rounded-lg">
              <button
                type="button"
                onClick={() => setBatchFrameTier('draft')}
                className={`min-h-[32px] px-2.5 py-1 text-xs font-medium rounded-md transition-colors whitespace-nowrap ${
                  batchFrameTier === 'draft'
                    ? 'bg-white text-slate-900 shadow-xs'
                    : 'text-slate-600 hover:text-slate-900'
                }`}
              >
                Low-Res Draft ({draftFrameCredits} cr/ea)
              </button>
              <button
                type="button"
                onClick={() => setBatchFrameTier('final')}
                className={`min-h-[32px] px-2.5 py-1 text-xs font-medium rounded-md transition-colors whitespace-nowrap ${
                  batchFrameTier === 'final'
                    ? 'bg-white text-slate-900 shadow-xs'
                    : 'text-slate-600 hover:text-slate-900'
                }`}
              >
                Final {selectedFinalSize} ({finalFrameCredits} cr/ea)
              </button>
            </div>

            <button
              type="button"
              disabled={!allScenesConfirmed || busyAny || frameEligibleScenes.length === 0}
              onClick={() => onGenerateAllFrames(batchFrameTier)}
              title={
                allScenesConfirmed
                  ? `Generate ${batchFrameTier} starting frames for all ${frameEligibleScenes.length} approved scenes`
                  : `Confirm all ${scenes.length} scenes in Scene Details below to unlock`
              }
              className="min-h-[40px] px-4 py-2 text-xs font-semibold text-white bg-[#2563EB] hover:bg-blue-700 disabled:bg-slate-300 disabled:cursor-not-allowed rounded-xl transition-colors inline-flex items-center gap-1.5 whitespace-nowrap shrink-0"
            >
              {batchFramesBusy !== null ? (
                <Loader2 className="w-3.5 h-3.5 animate-spin" />
              ) : (
                <Sparkles className="w-3.5 h-3.5" />
              )}
              {batchFramesBusy !== null
                ? 'Generating Starting Frames...'
                : allScenesConfirmed
                  ? `Generate All Starting Frames (${batchFrameCredits} cr)`
                  : `Confirm All Scenes to Generate Frames (${scenes.length - confirmedCount} left)`}
            </button>
          </div>
        </div>

        {/* ================================================================= */}
        {/* SELECTED SCENE DETAILS INSPECTOR (OPENS BELOW WHEN SCENE CLICKED) */}
        {/* ================================================================= */}
        {selectedScene ? (() => {
          const sc = selectedScene;
          const realIdx = selectedSceneIdx;
          const earlierScenes = scenes.filter(
            (other) => other.index < sc.index && !other.reuseSourceSceneId
          );
          const prevScene = realIdx > 0 ? scenes[realIdx - 1] : null;
          const nextScene = realIdx < scenes.length - 1 ? scenes[realIdx + 1] : null;
          const startKey = `${sc.id}_start`;
          const endKey = `${sc.id}_end`;
          const activeFrameUrl = sc.finalFrameUrl || sc.draftFrameUrl || null;
          const isFrameBusy = generatingFrameSceneId === sc.id;
          const isClipBusy = generatingSceneId === sc.id;
          const isReused = Boolean(deliverables.enableChorusReuse && sc.reuseSourceSceneId);
          const effectiveClipDur = sc.extendPreviousScene
            ? Math.max(3, Math.min(10, Math.round(sc.durationSec || 8)))
            : Math.max(3, Math.min(15, Math.round(sc.durationSec || 8)));
          const singleClipCredits = effectiveClipDur * videoPerSecRate;
          const prevSourceScene = prevScene?.reuseSourceSceneId
            ? scenes.find((other) => other.id === prevScene.reuseSourceSceneId) || null
            : null;
          const missingPrevClipForExtension =
            Boolean(sc.extendPreviousScene && sc.index > 1) &&
            !prevScene?.clip16x9Url &&
            !prevScene?.videoInteractionId16x9 &&
            !prevSourceScene?.clip16x9Url &&
            !prevSourceScene?.videoInteractionId16x9;

          return (
            <div className="border-t border-slate-200 px-5 py-5 space-y-5 bg-white">
              {/* Selected Scene Top Bar + Confirm Button */}
              <div className="flex flex-wrap items-center justify-between gap-3 pb-4 border-b border-slate-200">
                <div className="flex flex-wrap items-center gap-2.5 min-w-0 flex-1">
                  <button
                    type="button"
                    onClick={() => handleJumpAndPlay(sc)}
                    className="h-10 w-10 rounded-xl bg-slate-100 hover:bg-[#0F172A] hover:text-white text-slate-700 flex items-center justify-center transition-colors shrink-0"
                    title="Play this scene segment"
                    aria-label={`Play Scene ${sc.index}`}
                  >
                    <Play className="w-4 h-4 ml-0.5" />
                  </button>

                  <span className="text-sm font-mono font-bold text-slate-900 shrink-0">
                    S{sc.index}
                  </span>

                  <input
                    type="text"
                    value={sc.title}
                    onChange={(e) => handleRenameScene(sc.id, e.target.value)}
                    placeholder="Scene title"
                    className="min-h-[38px] text-sm font-semibold text-slate-900 bg-slate-50 hover:bg-slate-100/80 focus:bg-white border border-slate-200 focus:border-[#2563EB] focus:outline-none rounded-lg px-2.5 py-1.5 min-w-[160px] flex-1 max-w-xs"
                  />

                  <select
                    value={sc.sectionType}
                    onChange={(e) => {
                      const nextType = e.target.value as ScenePlan['sectionType'];
                      const patched = scenes.map((item) => {
                        if (item.id !== sc.id) return item;
                        const nextItem: ScenePlan = { ...item, sectionType: nextType };
                        if (nextType === 'Opening Music') {
                          nextItem.lipSyncIntensity = 'reaction_only';
                          nextItem.singingCharacterId = null;
                          nextItem.includeInShort = false;
                        } else if (nextType === 'Hook' || nextType === 'Chorus') {
                          if (
                            vocalMode === 'offscreen_singer' ||
                            item.lipSyncIntensity === 'action_response'
                          ) {
                            nextItem.lipSyncIntensity = 'action_response';
                            nextItem.singingCharacterId = null;
                          } else {
                            nextItem.lipSyncIntensity = 'full_singing';
                          }
                          nextItem.includeInShort = true;
                          nextItem.isRecommendedShort = true;
                          if (castCharacters.length > 0) {
                            nextItem.characterIds = castCharacters.slice(0, 3).map((c) => c.id);
                          }
                        }
                        return nextItem;
                      });
                      onReplaceScenes(
                        normalizeFollowingScenes(patched, realIdx, castCharacters, vocalMode)
                      );
                    }}
                    className="min-h-[38px] text-xs text-slate-700 bg-white border border-slate-200 rounded-lg px-2.5 py-1.5 focus:outline-none focus:border-[#2563EB]"
                  >
                    {SECTION_PRESETS.map((preset) => (
                      <option key={preset} value={preset}>
                        {preset}
                      </option>
                    ))}
                  </select>
                </div>

                {/* Scene Confirm / Approval Controls */}
                <div className="flex flex-wrap items-center gap-2 shrink-0">
                  {sc.sceneApproved ? (
                    <button
                      type="button"
                      onClick={() => onUpdateScene(sc.id, { sceneApproved: false })}
                      className="min-h-[40px] px-3.5 py-2 text-xs font-semibold text-emerald-800 bg-emerald-50 border border-emerald-200 hover:bg-emerald-100/70 rounded-xl transition-colors inline-flex items-center gap-1.5 whitespace-nowrap"
                    >
                      <Check className="w-4 h-4 text-emerald-600" />
                      Scene S{sc.index} Confirmed
                    </button>
                  ) : (
                    <button
                      type="button"
                      onClick={() => handleConfirmScene(sc, Boolean(nextScene))}
                      className="min-h-[40px] px-4 py-2 text-xs font-semibold text-white bg-emerald-600 hover:bg-emerald-700 rounded-xl transition-colors inline-flex items-center gap-1.5 whitespace-nowrap"
                    >
                      <CheckCircle2 className="w-4 h-4" />
                      {nextScene ? `Confirm S${sc.index} & Next` : `Confirm Scene S${sc.index}`}
                    </button>
                  )}

                  {nextScene && (
                    <button
                      type="button"
                      onClick={() => setActiveSceneId(nextScene.id)}
                      className="min-h-[40px] px-3 py-2 text-xs font-medium text-slate-700 bg-white border border-slate-200 hover:bg-slate-50 rounded-xl transition-colors inline-flex items-center gap-1 whitespace-nowrap"
                    >
                      S{nextScene.index}
                      <ChevronRight className="w-3.5 h-3.5" />
                    </button>
                  )}
                </div>
              </div>

              {/* Exact Timing Row + Quick Scene Operations */}
              <div className="flex flex-wrap items-center justify-between gap-3 text-xs">
                <div className="flex flex-wrap items-center gap-2 font-mono tabular-nums text-slate-600">
                  <div className="flex items-center gap-1">
                    <span className="font-sans text-[11px] text-slate-400">Start</span>
                    <input
                      type="text"
                      disabled={realIdx === 0}
                      value={editingTimeField[startKey] ?? formatTimecode(sc.startSec)}
                      onChange={(e) =>
                        setEditingTimeField((prev) => ({ ...prev, [startKey]: e.target.value }))
                      }
                      onBlur={() => {
                        const parsed = parseTimeInput(
                          editingTimeField[startKey] ?? formatTimecode(sc.startSec)
                        );
                        setEditingTimeField((prev) => {
                          const next = { ...prev };
                          delete next[startKey];
                          return next;
                        });
                        if (parsed !== null) handleAdjustSceneStart(realIdx, parsed);
                      }}
                      onKeyDown={(e) => {
                        if (e.key === 'Enter') (e.target as HTMLInputElement).blur();
                      }}
                      className="w-16 min-h-[34px] px-2 py-1 text-center text-xs bg-slate-50 border border-slate-200 rounded-lg disabled:opacity-60 focus:bg-white focus:border-[#2563EB] focus:outline-none"
                    />
                  </div>

                  <span className="text-slate-400">–</span>

                  <div className="flex items-center gap-1">
                    <span className="font-sans text-[11px] text-slate-400">End</span>
                    <input
                      type="text"
                      value={editingTimeField[endKey] ?? formatTimecode(sc.endSec)}
                      onChange={(e) =>
                        setEditingTimeField((prev) => ({ ...prev, [endKey]: e.target.value }))
                      }
                      onBlur={() => {
                        const parsed = parseTimeInput(
                          editingTimeField[endKey] ?? formatTimecode(sc.endSec)
                        );
                        setEditingTimeField((prev) => {
                          const next = { ...prev };
                          delete next[endKey];
                          return next;
                        });
                        if (parsed !== null) handleAdjustSceneEnd(realIdx, parsed);
                      }}
                      onKeyDown={(e) => {
                        if (e.key === 'Enter') (e.target as HTMLInputElement).blur();
                      }}
                      className="w-16 min-h-[34px] px-2 py-1 text-center text-xs bg-slate-50 border border-slate-200 rounded-lg focus:bg-white focus:border-[#2563EB] focus:outline-none"
                    />
                  </div>

                  <div className="flex items-center gap-1 ml-1">
                    <button
                      type="button"
                      onClick={() => handleAdjustSceneEnd(realIdx, sc.endSec - 1)}
                      disabled={sc.durationSec <= MIN_SCENE_SEC}
                      className="h-8 w-8 rounded-lg border border-slate-200 bg-white hover:bg-slate-50 disabled:opacity-35 flex items-center justify-center text-slate-600"
                      title="Shorten scene by 1 second"
                      aria-label="Shorten scene by 1 second"
                    >
                      <Minus className="w-3.5 h-3.5" />
                    </button>
                    <span className="px-1.5 text-xs font-semibold text-slate-800">
                      {sc.durationSec}s
                    </span>
                    <button
                      type="button"
                      onClick={() => handleAdjustSceneEnd(realIdx, sc.endSec + 1)}
                      className="h-8 w-8 rounded-lg border border-slate-200 bg-white hover:bg-slate-50 flex items-center justify-center text-slate-600"
                      title="Extend scene by 1 second"
                      aria-label="Extend scene by 1 second"
                    >
                      <Plus className="w-3.5 h-3.5" />
                    </button>
                  </div>

                  {sc.durationSec > 15 && (
                    <span className="font-sans text-[11px] text-amber-700">
                      Over 15s (auto-stitched in render)
                    </span>
                  )}
                </div>

                <div className="flex flex-wrap items-center gap-2">
                  <label className="min-h-[36px] px-2.5 rounded-lg hover:bg-slate-50 flex items-center gap-2 text-xs cursor-pointer select-none whitespace-nowrap">
                    <input
                      type="checkbox"
                      checked={sc.includeInShort}
                      onChange={(e) =>
                        onUpdateScene(sc.id, { includeInShort: e.target.checked })
                      }
                      className="h-4 w-4 rounded border-slate-300 text-[#D97706]"
                    />
                    <span className={sc.includeInShort ? 'font-medium text-[#B45309]' : 'text-slate-600'}>
                      Include in 9:16 Short
                    </span>
                  </label>

                  {realIdx < scenes.length - 1 && (
                    <button
                      type="button"
                      onClick={() => handleMergeWithNext(realIdx)}
                      className="min-h-[36px] px-2.5 py-1 text-xs font-medium text-slate-600 hover:text-[#2563EB] hover:bg-blue-50 rounded-lg transition-colors inline-flex items-center gap-1 whitespace-nowrap"
                    >
                      <Merge className="w-3.5 h-3.5" />
                      Merge with S{sc.index + 1}
                    </button>
                  )}

                  {scenes.length > 1 && (
                    <button
                      type="button"
                      onClick={() => onDeleteScene(sc.id)}
                      className="min-h-[36px] px-2.5 py-1 text-xs font-medium text-slate-500 hover:text-red-600 hover:bg-red-50 rounded-lg transition-colors inline-flex items-center gap-1 whitespace-nowrap"
                    >
                      <Trash2 className="w-3.5 h-3.5" />
                      Delete
                    </button>
                  )}
                </div>
              </div>

              {sc.isRecommendedShort && (
                <div className="flex items-center gap-2 text-xs text-amber-800 bg-amber-50/70 border border-amber-200/80 rounded-lg px-3 py-2">
                  <Scissors className="w-3.5 h-3.5 shrink-0 text-[#D97706]" />
                  <span>
                    <strong className="font-semibold">Recommended Shorts Highlight:</strong>{' '}
                    {sc.shortReason}
                  </span>
                </div>
              )}

              {/* Clean 2-Column Scene Details Grid */}
              <div className="grid grid-cols-1 lg:grid-cols-12 gap-6 pt-1">
                {/* LEFT COLUMN: Ideation, Lyrics, Visual Prompt, Animation Prompt, Single-Scene AI Director */}
                <div className="lg:col-span-6 space-y-3.5">
                  <div>
                    <label className="block text-xs font-medium text-slate-700 mb-1">
                      Optional Scene Ideation ({isStoryFlow ? 'story action, props, who speaks, mood' : 'what happens, props, who sings/acts, mood'})
                    </label>
                    <textarea
                      rows={2}
                      value={sc.ideationNotes || ''}
                      onChange={(e) => onUpdateScene(sc.id, { ideationNotes: e.target.value })}
                      placeholder={
                        isStoryFlow
                          ? 'Optional: e.g., Luna kneels beside a glowing firefly while Milo holds a wooden lantern; warm narrator tone...'
                          : 'Optional: e.g., Luna holds a glowing paper lantern while Milo points at the moon; off-screen singer...'
                      }
                      className="w-full px-3 py-2 text-xs text-slate-900 bg-slate-50 border border-slate-200 rounded-lg focus:bg-white focus:outline-none focus:ring-2 focus:ring-[#2563EB]/20 focus:border-[#2563EB]"
                    />
                  </div>

                  <div>
                    <label className="block text-xs font-medium text-slate-700 mb-1">
                      {isStoryFlow
                        ? 'Synced Voice-Over / Dialogue Script'
                        : 'Synced Lyrics (leave blank for instrumental)'}
                    </label>
                    <textarea
                      rows={2}
                      value={sc.lyrics}
                      onChange={(e) => onUpdateScene(sc.id, { lyrics: e.target.value })}
                      className="w-full px-3 py-2 text-xs text-slate-900 bg-slate-50 border border-slate-200 rounded-lg focus:bg-white focus:outline-none focus:ring-2 focus:ring-[#2563EB]/20 focus:border-[#2563EB]"
                    />
                  </div>

                  <div>
                    <label className="block text-xs font-medium text-slate-700 mb-1">
                      Visual Prompt (Starting Frame &amp; Staging)
                    </label>
                    <textarea
                      rows={3}
                      value={sc.visualPrompt}
                      onChange={(e) => onUpdateScene(sc.id, { visualPrompt: e.target.value })}
                      className="w-full px-3 py-2 text-xs text-slate-800 bg-slate-50 border border-slate-200 rounded-lg focus:bg-white focus:outline-none focus:ring-2 focus:ring-[#2563EB]/20 focus:border-[#2563EB]"
                    />
                  </div>

                  <div>
                    <label className="block text-xs font-medium text-slate-700 mb-1">
                      Animation &amp; Camera Motion Prompt (Auto-readjusted when timeline changes)
                    </label>
                    <textarea
                      rows={2}
                      value={sc.cameraMotion}
                      onChange={(e) => onUpdateScene(sc.id, { cameraMotion: e.target.value })}
                      placeholder="Describe camera glide, action tempo, and character animation flow..."
                      className="w-full px-3 py-2 text-xs text-slate-800 bg-slate-50 border border-slate-200 rounded-lg focus:bg-white focus:outline-none focus:ring-2 focus:ring-[#2563EB]/20 focus:border-[#2563EB]"
                    />
                  </div>

                  {/* Single-Scene AI Director Bar */}
                  <div className="flex flex-wrap sm:flex-nowrap items-center gap-2 pt-1">
                    <input
                      type="text"
                      value={sceneAgentPrompt[sc.id] || ''}
                      onChange={(e) =>
                        setSceneAgentPrompt((prev) => ({ ...prev, [sc.id]: e.target.value }))
                      }
                      placeholder={`Ask AI Director to rewrite Scene S${sc.index} (optional note)...`}
                      className="flex-1 min-w-[160px] min-h-[38px] px-3 py-1.5 text-xs bg-white border border-slate-200 rounded-lg focus:outline-none focus:border-[#2563EB]"
                    />
                    <button
                      type="button"
                      disabled={isAgentDirecting || isGenerating}
                      onClick={async () => {
                        await onAgentDirect(
                          'single',
                          sc.id,
                          sceneAgentPrompt[sc.id]?.trim() || undefined
                        );
                        setSceneAgentPrompt((prev) => ({ ...prev, [sc.id]: '' }));
                      }}
                      className="min-h-[38px] px-3.5 py-1.5 text-xs font-semibold text-white bg-[#0F172A] hover:bg-slate-800 disabled:opacity-45 rounded-lg transition-colors inline-flex items-center gap-1.5 whitespace-nowrap shrink-0"
                    >
                      {isAgentDirecting && agentDirectingSceneId === sc.id ? (
                        <Loader2 className="w-3.5 h-3.5 animate-spin" />
                      ) : (
                        <Wand2 className="w-3.5 h-3.5" />
                      )}
                      {isAgentDirecting && agentDirectingSceneId === sc.id
                        ? 'Directing...'
                        : `AI Direct S${sc.index} (${singleAgentCredits} cr)`}
                    </button>
                  </div>
                </div>

                {/* RIGHT COLUMN: Characters, Singer, Continuity & Single-Scene Starting Frame / Clip Redo */}
                <div className="lg:col-span-6 space-y-4">
                  {/* Characters Involved */}
                  <div>
                    <div className="flex items-center justify-between gap-2 mb-1.5">
                      <label className="text-xs font-medium text-slate-700">
                        Characters Involved (Reference Images Locked)
                      </label>
                      <select
                        value={vocalMode}
                        onChange={(e) =>
                          onUpdateVocalMode(
                            e.target.value as VocalMode,
                            e.target.value !== 'mixed'
                          )
                        }
                        className="text-[11px] text-slate-600 bg-slate-50 border border-slate-200 rounded-md px-2 py-1 focus:outline-none focus:border-[#2563EB]"
                        aria-label={isStoryFlow ? 'Project voice mode' : 'Project vocal mode'}
                      >
                        <option value="offscreen_singer">
                          {isStoryFlow ? 'All: Off-Screen Narrator' : 'All: Off-Screen Singer'}
                        </option>
                        <option value="mixed">
                          {isStoryFlow ? 'Voice Mode: Mixed' : 'Vocal Mode: Mixed'}
                        </option>
                        <option value="onscreen_characters">
                          {isStoryFlow ? 'All: Characters Speak On-Screen' : 'All: On-Screen Singing'}
                        </option>
                      </select>
                    </div>
                    <div className="flex flex-wrap gap-2">
                      {castCharacters.map((ch) => {
                        const inScene = sc.characterIds.includes(ch.id);
                        const isSinger = sc.singingCharacterId === ch.id && inScene;
                        return (
                          <button
                            key={ch.id}
                            type="button"
                            onClick={() => toggleCharacterInScene(sc, ch.id)}
                            className={`min-h-[38px] flex items-center gap-2 pr-3 pl-1.5 py-1 rounded-xl border text-xs transition-colors ${
                              inScene
                                ? 'border-[#2563EB] bg-blue-50/70 text-slate-900'
                                : 'border-slate-200 bg-white text-slate-500 hover:bg-slate-50'
                            }`}
                          >
                            {ch.referenceImages[0] ? (
                              <img
                                src={ch.referenceImages[0]}
                                alt={ch.name}
                                referrerPolicy="no-referrer"
                                className="w-6 h-6 rounded-md object-cover shrink-0"
                              />
                            ) : (
                              <span className="w-6 h-6 rounded-md bg-slate-200 flex items-center justify-center text-[10px] font-semibold">
                                {ch.name[0]}
                              </span>
                            )}
                            <span className="font-medium whitespace-nowrap">{ch.name}</span>
                            {isSinger && <Mic className="w-3.5 h-3.5 text-[#2563EB] shrink-0" />}
                          </button>
                        );
                      })}
                    </div>
                  </div>

                  {/* On-Screen Singer / Speaker & Performance Mode */}
                  <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
                    <div>
                      <label className="block text-xs font-medium text-slate-700 mb-1">
                        {isStoryFlow ? 'On-Screen Speaker' : 'On-Screen Singer'}
                      </label>
                      <select
                        value={sc.singingCharacterId || ''}
                        onChange={(e) => {
                          const val = e.target.value || null;
                          const updated = scenes.map((item) =>
                            item.id === sc.id
                              ? {
                                  ...item,
                                  singingCharacterId: val,
                                  lipSyncIntensity: val
                                    ? item.lipSyncIntensity === 'reaction_only' ||
                                      item.lipSyncIntensity === 'action_response'
                                      ? ('full_singing' as const)
                                      : item.lipSyncIntensity
                                    : item.sectionType === 'Opening Music'
                                      ? ('reaction_only' as const)
                                      : ('action_response' as const),
                                }
                              : item
                          );
                          onReplaceScenes(
                            normalizeFollowingScenes(updated, realIdx, castCharacters, vocalMode)
                          );
                        }}
                        className="w-full min-h-[38px] px-2.5 py-1.5 text-xs bg-white border border-slate-200 rounded-lg focus:outline-none focus:border-[#2563EB]"
                      >
                        <option value="">
                          {isStoryFlow
                            ? 'Off-Screen Narrator (No Character Talking)'
                            : 'Off-Screen Singer (No Character Singing)'}
                        </option>
                        {sc.characterIds.map((cid) => {
                          const ch = charMap.get(cid);
                          return (
                            <option key={cid} value={cid}>
                              {ch?.name || cid} ({isStoryFlow ? 'Speaks On-Camera' : 'Sings On-Camera'})
                            </option>
                          );
                        })}
                      </select>
                    </div>

                    <div>
                      <label className="block text-xs font-medium text-slate-700 mb-1">
                        Character Performance Mode
                      </label>
                      <select
                        value={sc.lipSyncIntensity}
                        onChange={(e) => {
                          const mode = e.target.value as ScenePlan['lipSyncIntensity'];
                          const updated = scenes.map((item) =>
                            item.id === sc.id
                              ? {
                                  ...item,
                                  lipSyncIntensity: mode,
                                  singingCharacterId:
                                    mode === 'reaction_only' || mode === 'action_response'
                                      ? null
                                      : item.singingCharacterId || item.characterIds[0] || null,
                                }
                              : item
                          );
                          onReplaceScenes(
                            normalizeFollowingScenes(updated, realIdx, castCharacters, vocalMode)
                          );
                        }}
                        className="w-full min-h-[38px] px-2.5 py-1.5 text-xs bg-white border border-slate-200 rounded-lg focus:outline-none focus:border-[#2563EB]"
                      >
                        <option value="action_response">
                          {isStoryFlow
                            ? 'Act & Respond (Off-Screen Narrator)'
                            : 'Act & Respond (Off-Screen Singer)'}
                        </option>
                        <option value="full_singing">
                          {isStoryFlow
                            ? 'On-Screen Speaking (Full Lip-Sync)'
                            : 'On-Screen Singing (Full Lip-Sync)'}
                        </option>
                        <option value="gentle_hum">
                          {isStoryFlow ? 'Soft Spoken / Gentle Reaction' : 'Gentle Singing / Rhythmic Sway'}
                        </option>
                        <option value="reaction_only">
                          {isStoryFlow ? 'Visual Beat / Silent Pause' : 'Instrumental / Music Only'}
                        </option>
                      </select>
                    </div>
                  </div>

                  {/* Continuous Scene Extension (Scene 2+) & Chorus Reuse */}
                  <div className="space-y-2.5">
                    {sc.index > 1 && (
                      <label
                        className={`flex items-start gap-2.5 p-3 rounded-xl border cursor-pointer select-none transition-colors ${
                          sc.extendPreviousScene
                            ? 'border-[#2563EB] bg-blue-50/50'
                            : 'border-slate-200 bg-slate-50/60 hover:bg-slate-50'
                        }`}
                      >
                        <input
                          type="checkbox"
                          checked={Boolean(sc.extendPreviousScene)}
                          onChange={(e) => {
                            const enabled = e.target.checked;
                            onUpdateScene(sc.id, {
                              extendPreviousScene: enabled,
                              ...(enabled ? { reuseSourceSceneId: null } : {}),
                            });
                          }}
                          className="mt-0.5 h-4 w-4 rounded border-slate-300 text-[#2563EB]"
                        />
                        <div className="min-w-0 flex-1">
                          <div className="flex items-center gap-1.5 text-xs font-semibold text-slate-900">
                            <Link2 className="w-3.5 h-3.5 text-[#2563EB] shrink-0" />
                            <span>Extend Scene S{sc.index - 1} Continuously</span>
                          </div>
                          <p className="text-[11px] text-slate-600 mt-0.5 leading-snug">
                            Continues seamlessly from Scene S{sc.index - 1}&apos;s ending frame &amp; motion (3s–10s).
                          </p>
                        </div>
                      </label>
                    )}

                    {!isStoryFlow && earlierScenes.length > 0 && !sc.extendPreviousScene && (
                      <div>
                        <label className="flex items-center gap-1.5 text-xs font-medium text-slate-600 mb-1">
                          <Copy className="w-3.5 h-3.5 text-slate-400" />
                          Reuse Repeated Chorus Clip (Optional Cost Saver)
                        </label>
                        <select
                          value={sc.reuseSourceSceneId || ''}
                          onChange={(e) =>
                            onUpdateScene(sc.id, {
                              reuseSourceSceneId: e.target.value || null,
                            })
                          }
                          className="w-full min-h-[38px] px-2.5 py-1.5 text-xs bg-white border border-slate-200 rounded-lg focus:outline-none focus:border-[#2563EB]"
                        >
                          <option value="">Generate fresh clip for Scene S{sc.index}</option>
                          {earlierScenes.map((prev) => (
                            <option key={prev.id} value={prev.id}>
                              Reuse Scene S{prev.index} ({prev.title}) — 0 credits
                            </option>
                          ))}
                        </select>
                      </div>
                    )}
                  </div>

                  {/* Single-Scene Starting Frame Preview, Redo & Clip Generation */}
                  {!isReused && (
                    <div className="pt-3 border-t border-slate-200 space-y-3">
                      <div className="flex items-center justify-between text-xs">
                        <span className="font-semibold text-slate-900">
                          Scene S{sc.index} Starting Frame &amp; Clip
                        </span>
                        <span className="font-mono text-[11px] text-slate-500">
                          {sc.clip16x9Url
                            ? '16:9 Clip Ready'
                            : sc.finalFrameUrl
                              ? `Final · ${sc.finalFrameSize || selectedFinalSize}`
                              : sc.draftFrameUrl
                                ? `Low-Res Draft${sc.repromptHistoryCount ? ` · Rev ${sc.repromptHistoryCount + 1}` : ''}`
                                : sc.extendPreviousScene
                                  ? `Extends S${sc.index - 1}`
                                  : 'Not generated yet'}
                        </span>
                      </div>

                      {sc.clip16x9Url ? (
                        <div className="aspect-video w-full rounded-xl overflow-hidden bg-slate-950 border border-slate-200">
                          <video
                            key={sc.clip16x9Url}
                            src={sc.clip16x9Url}
                            poster={activeFrameUrl || undefined}
                            controls
                            className="w-full h-full object-contain"
                          />
                        </div>
                      ) : activeFrameUrl ? (
                        <div className="aspect-video w-full rounded-xl overflow-hidden bg-slate-100 border border-slate-200">
                          <img
                            src={activeFrameUrl}
                            alt={`Scene ${sc.index} starting frame`}
                            referrerPolicy="no-referrer"
                            className="w-full h-full object-cover"
                          />
                        </div>
                      ) : (
                        <div className="aspect-video w-full rounded-xl border border-dashed border-slate-300 bg-slate-50 flex flex-col items-center justify-center p-4 text-center">
                          {sc.extendPreviousScene ? (
                            <>
                              <Link2 className="w-5 h-5 text-[#2563EB] mb-1.5" />
                              <div className="text-xs font-medium text-slate-700">
                                Continues directly from Scene S{sc.index - 1}
                              </div>
                              <div className="text-[11px] text-slate-500 mt-0.5">
                                No standalone starting frame needed when extending the previous scene.
                              </div>
                            </>
                          ) : (
                            <>
                              <ImageIcon className="w-5 h-5 text-slate-400 mb-1.5" />
                              <div className="text-xs font-medium text-slate-700">
                                Generate Starting Frame for Scene S{sc.index}
                              </div>
                              <div className="text-[11px] text-slate-500 mt-0.5">
                                Generate a low-res draft to preview, reprompt until happy, or render final frame.
                              </div>
                            </>
                          )}
                        </div>
                      )}

                      {!sc.extendPreviousScene && (
                        <>
                          <div className="flex flex-wrap items-center gap-2">
                            <button
                              type="button"
                              disabled={isFrameBusy || batchFramesBusy !== null || isGenerating}
                              onClick={() => onGenerateFrame(sc, 'draft')}
                              className="min-h-[38px] px-3 py-1.5 text-xs font-semibold text-slate-800 bg-slate-100 hover:bg-slate-200 disabled:opacity-45 rounded-lg transition-colors inline-flex items-center gap-1.5 whitespace-nowrap"
                            >
                              {isFrameBusy && generatingFrameTier === 'draft' ? (
                                <Loader2 className="w-3.5 h-3.5 animate-spin" />
                              ) : (
                                <ImageIcon className="w-3.5 h-3.5" />
                              )}
                              {sc.draftFrameUrl
                                ? `Redo S${sc.index} Draft (${draftFrameCredits} cr)`
                                : `Generate S${sc.index} Draft (${draftFrameCredits} cr)`}
                            </button>

                            <button
                              type="button"
                              disabled={isFrameBusy || batchFramesBusy !== null || isGenerating}
                              onClick={() => onGenerateFrame(sc, 'final')}
                              className="min-h-[38px] px-3 py-1.5 text-xs font-semibold text-white bg-[#2563EB] hover:bg-blue-700 disabled:opacity-45 rounded-lg transition-colors inline-flex items-center gap-1.5 whitespace-nowrap"
                            >
                              {isFrameBusy && generatingFrameTier === 'final' ? (
                                <Loader2 className="w-3.5 h-3.5 animate-spin" />
                              ) : (
                                <Sparkles className="w-3.5 h-3.5" />
                              )}
                              {sc.finalFrameUrl
                                ? `Redo S${sc.index} Final · ${selectedFinalSize} (${finalFrameCredits} cr)`
                                : `Generate S${sc.index} Final · ${selectedFinalSize} (${finalFrameCredits} cr)`}
                            </button>
                          </div>

                          {/* Reprompt Draft Bar */}
                          <div className="flex flex-wrap sm:flex-nowrap items-center gap-2">
                            <input
                              type="text"
                              value={repromptDrafts[sc.id] || ''}
                              onChange={(e) =>
                                setRepromptDrafts((prev) => ({
                                  ...prev,
                                  [sc.id]: e.target.value,
                                }))
                              }
                              placeholder={
                                activeFrameUrl
                                  ? 'Reprompt frame edit (e.g., warmer sunlight, move Milo closer)...'
                                  : 'Optional framing tweak before generating draft...'
                              }
                              className="flex-1 min-w-[150px] min-h-[38px] px-3 py-1.5 text-xs bg-slate-50 border border-slate-200 rounded-lg focus:bg-white focus:outline-none focus:border-[#2563EB]"
                            />
                            <button
                              type="button"
                              disabled={
                                isFrameBusy ||
                                batchFramesBusy !== null ||
                                isGenerating ||
                                !repromptDrafts[sc.id]?.trim()
                              }
                              onClick={async () => {
                                const instr = repromptDrafts[sc.id]?.trim();
                                if (!instr) return;
                                await onGenerateFrame(sc, 'draft', {
                                  repromptInstruction: instr,
                                  useCurrentFrameAsBase: Boolean(activeFrameUrl),
                                });
                                setRepromptDrafts((prev) => ({ ...prev, [sc.id]: '' }));
                              }}
                              className="min-h-[38px] px-3 py-1.5 text-xs font-medium text-slate-700 bg-white border border-slate-300 hover:bg-slate-50 disabled:opacity-45 rounded-lg transition-colors inline-flex items-center gap-1.5 whitespace-nowrap shrink-0"
                            >
                              <RefreshCw className="w-3.5 h-3.5" />
                              Reprompt ({draftFrameCredits} cr)
                            </button>
                          </div>
                        </>
                      )}

                      {/* Single-Scene Video Clip Generation */}
                      <div className="pt-2 border-t border-slate-100 flex flex-wrap items-center justify-between gap-2">
                        <span className="text-[11px] text-slate-500">
                          {missingPrevClipForExtension
                            ? `Generate Scene S${sc.index - 1}'s clip first to extend seamlessly.`
                            : sc.extendPreviousScene
                              ? `Extends S${sc.index - 1} (${effectiveClipDur}s · ${deliverables.resolution.toUpperCase()})`
                              : `Animates Scene S${sc.index} (${effectiveClipDur}s · ${deliverables.resolution.toUpperCase()})`}
                        </span>
                        <button
                          type="button"
                          disabled={
                            isGenerating ||
                            isClipBusy ||
                            isFrameBusy ||
                            missingPrevClipForExtension
                          }
                          onClick={() => onGenerateSingleSceneClip(sc, '16:9')}
                          className="min-h-[38px] px-3.5 py-1.5 text-xs font-semibold text-white bg-[#0F172A] hover:bg-slate-800 disabled:opacity-45 rounded-lg transition-colors inline-flex items-center gap-1.5 whitespace-nowrap shrink-0"
                        >
                          {isClipBusy ? (
                            <Loader2 className="w-3.5 h-3.5 animate-spin" />
                          ) : (
                            <Film className="w-3.5 h-3.5" />
                          )}
                          {isClipBusy
                            ? 'Generating Clip...'
                            : sc.clip16x9Url
                              ? `Redo S${sc.index} Clip (${singleClipCredits} cr)`
                              : sc.extendPreviousScene
                                ? `Extend from S${sc.index - 1} (${singleClipCredits} cr)`
                                : `Generate S${sc.index} Clip (${singleClipCredits} cr)`}
                        </button>
                      </div>
                    </div>
                  )}
                </div>
              </div>
            </div>
          );
        })() : (
          <div className="border-t border-slate-200 px-5 py-8 text-center text-xs text-slate-500">
            Select any scene card above (e.g. S1) to inspect its details, edit prompts, confirm the scene, or regenerate its starting frame.
          </div>
        )}
      </section>

      {/* ===================================================================== */}
      {/* SECTION 2: YOUTUBE OUTPUT FORMATS                                     */}
      {/* ===================================================================== */}
      <section className="bg-white border border-slate-200 rounded-xl p-5 sm:p-6 space-y-4">
        <div>
          <h2 className="text-base font-semibold text-slate-900">YouTube Output Formats</h2>
          <p className="text-xs text-slate-500 mt-0.5">
            Choose which deliverables to generate now, or add 9:16 Shorts highlights afterward.
          </p>
        </div>

        <div className="grid grid-cols-1 md:grid-cols-2 gap-3">
          <label className="flex items-start gap-3 p-4 rounded-xl border border-slate-200 hover:bg-slate-50/70 cursor-pointer transition-colors">
            <input
              type="checkbox"
              checked={deliverables.generate16x9}
              onChange={(e) => onUpdateDeliverables({ generate16x9: e.target.checked })}
              className="mt-0.5 h-4 w-4 rounded border-slate-300 text-[#2563EB]"
            />
            <div className="min-w-0 flex-1">
              <div className="flex items-center gap-1.5 text-sm font-semibold text-slate-900">
                <Tv className="w-4 h-4 text-slate-500" />
                16:9 YouTube Long Video
              </div>
              <p className="text-xs text-slate-500 mt-1">
                Full {formatTimecode(estimate.longDurationSec)} nursery rhyme synced to your master audio.
              </p>
            </div>
          </label>

          <label className="flex items-start gap-3 p-4 rounded-xl border border-slate-200 hover:bg-slate-50/70 cursor-pointer transition-colors">
            <input
              type="checkbox"
              checked={deliverables.generate9x16}
              onChange={(e) => onUpdateDeliverables({ generate9x16: e.target.checked })}
              className="mt-0.5 h-4 w-4 rounded border-slate-300 text-[#2563EB]"
            />
            <div className="min-w-0 flex-1">
              <div className="flex items-center gap-1.5 text-sm font-semibold text-slate-900">
                <Smartphone className="w-4 h-4 text-slate-500" />
                9:16 YouTube Shorts
              </div>
              <p className="text-xs text-slate-500 mt-1">
                {estimate.shortHighlightScenes} highlight segment
                {estimate.shortHighlightScenes === 1 ? '' : 's'} ({estimate.shortDurationSec}s) ·{' '}
                {recommendedCount} recommended.
              </p>
            </div>
          </label>
        </div>

        {deliverables.generate9x16 && (
          <div className="pt-1 space-y-2">
            <div className="text-xs font-medium text-slate-700">
              9:16 Shorts Strategy (Cost Control)
            </div>
            <div className="grid grid-cols-1 md:grid-cols-3 gap-2.5">
              {(
                [
                  {
                    id: 'reframe_highlights',
                    title: 'Highlight Smart Reframe',
                    desc: 'Auto-crops 16:9 highlight scenes to 9:16 via FFmpeg · 0 extra video credits',
                  },
                  {
                    id: 'native_highlights',
                    title: 'Native 9:16 AI — Highlights Only',
                    desc: `Dedicated vertical AI clips for ${estimate.shortHighlightScenes} highlight scene(s)`,
                  },
                  {
                    id: 'native_full',
                    title: 'Native 9:16 AI — Full Song',
                    desc: 'Regenerates every scene vertically (highest credit spend)',
                  },
                ] as Array<{ id: ShortsMode; title: string; desc: string }>
              ).map((opt) => (
                <button
                  key={opt.id}
                  type="button"
                  onClick={() => onUpdateDeliverables({ shortsMode: opt.id })}
                  className={`text-left p-3 rounded-xl border transition-colors ${
                    deliverables.shortsMode === opt.id
                      ? 'border-[#2563EB] bg-blue-50/60'
                      : 'border-slate-200 hover:bg-slate-50'
                  }`}
                >
                  <div className="text-xs font-semibold text-slate-900">{opt.title}</div>
                  <div className="text-[11px] text-slate-500 mt-0.5 leading-snug">{opt.desc}</div>
                </button>
              ))}
            </div>
          </div>
        )}

        <div
          className={`pt-3 border-t border-slate-100 grid grid-cols-1 ${
            isStoryFlow ? 'md:grid-cols-2' : 'md:grid-cols-3'
          } gap-3`}
        >
          <label className="flex items-center justify-between gap-2 px-3.5 py-2.5 rounded-lg bg-slate-50 border border-slate-200/80 text-xs text-slate-700 cursor-pointer">
            <span>Upscale 720p → 1080p in FFmpeg (0 cr)</span>
            <input
              type="checkbox"
              checked={deliverables.upscaleTo1080pWithFfmpeg}
              onChange={(e) =>
                onUpdateDeliverables({ upscaleTo1080pWithFfmpeg: e.target.checked })
              }
              className="h-4 w-4 rounded border-slate-300 text-[#2563EB] shrink-0"
            />
          </label>

          {!isStoryFlow && (
            <label className="flex items-center justify-between gap-2 px-3.5 py-2.5 rounded-lg bg-slate-50 border border-slate-200/80 text-xs text-slate-700 cursor-pointer">
              <span>Reuse repeated chorus clips</span>
              <input
                type="checkbox"
                checked={deliverables.enableChorusReuse}
                onChange={(e) =>
                  onUpdateDeliverables({ enableChorusReuse: e.target.checked })
                }
                className="h-4 w-4 rounded border-slate-300 text-[#2563EB] shrink-0"
              />
            </label>
          )}

          <label className="flex items-center justify-between gap-2 px-3.5 py-2.5 rounded-lg bg-slate-50 border border-slate-200/80 text-xs text-slate-700 cursor-pointer">
            <span>{isStoryFlow ? 'Burn story captions onto video' : 'Burn synced lyrics onto video'}</span>
            <input
              type="checkbox"
              checked={deliverables.burnSubtitles}
              onChange={(e) =>
                onUpdateDeliverables({ burnSubtitles: e.target.checked })
              }
              className="h-4 w-4 rounded border-slate-300 text-[#2563EB] shrink-0"
            />
          </label>
        </div>
      </section>

      {/* ===================================================================== */}
      {/* SECTION 3: VIDEO GENERATION MODEL & QUALITY                           */}
      {/* ===================================================================== */}
      <section className="bg-white border border-slate-200 rounded-xl p-5 sm:p-6 space-y-4">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div>
            <h2 className="text-base font-semibold text-slate-900">
              Video Generation Model &amp; Quality
            </h2>
            <p className="text-xs text-slate-500 mt-0.5">
              Select the resolution and credit tier for Gemini Omni 1.2 Flash animation &amp; continuous scene extensions.
            </p>
          </div>
          {onOpenModelsView && (
            <button
              type="button"
              onClick={onOpenModelsView}
              className="text-xs font-medium text-[#2563EB] hover:text-blue-700 whitespace-nowrap"
            >
              Compare AI Models →
            </button>
          )}
        </div>

        <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">
          {VIDEO_MODEL_PROFILES.map((profile) => {
            const selected =
              deliverables.resolution === profile.resolution &&
              (deliverables.videoModel || 'gemini-omni-1.2-flash') === profile.modelId;
            return (
              <button
                key={profile.profileId}
                type="button"
                onClick={() =>
                  onUpdateDeliverables({
                    videoModel: profile.modelId,
                    resolution: profile.resolution,
                  })
                }
                className={`p-3.5 text-left rounded-xl border transition-colors ${
                  selected
                    ? 'border-[#2563EB] bg-blue-50/60 text-slate-900'
                    : 'border-slate-200 hover:bg-slate-50 text-slate-700'
                }`}
              >
                <div className="flex items-center justify-between gap-2">
                  <span className="text-sm font-semibold uppercase">{profile.resolution}</span>
                  <span className="text-xs font-mono tabular-nums font-semibold text-slate-900">
                    {profile.creditsPerSec} cr/s
                  </span>
                </div>
                <div className="text-xs text-slate-600 mt-1 font-medium">{profile.tierLabel}</div>
                <div className="text-[11px] text-slate-500 mt-1 line-clamp-2 leading-snug">
                  {profile.bestFor}
                </div>
              </button>
            );
          })}
        </div>

        <div className="px-3.5 py-2.5 rounded-lg bg-slate-50 border border-slate-200/80 text-xs text-slate-600">
          <span className="font-mono font-semibold text-slate-800">
            {activeVideoProfile.modelId}
          </span>{' '}
          · {activeVideoProfile.capabilities[0]} · Up to {activeVideoProfile.maxReferenceImages} reference images · 3s–15s clips (3s–10s continuous extensions).
        </div>
      </section>

      {/* ===================================================================== */}
      {/* SECTION 4: PRE-GENERATION CREDIT SUMMARY                              */}
      {/* ===================================================================== */}
      <section className="bg-white border border-slate-200 rounded-xl p-5 sm:p-6 space-y-5">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div>
            <h2 className="text-base font-semibold text-slate-900">
              Pre-Generation Credit Summary
            </h2>
            <p className="text-xs text-slate-500 mt-0.5">
              Review exact estimated spend and budget limits before rendering AI video clips.
            </p>
          </div>
          <span className="text-xs font-mono tabular-nums text-emerald-700 font-medium whitespace-nowrap">
            {estimate.savedCredits > 0 ? `Saving ${estimate.savedCredits} credits` : 'Baseline estimate'}
          </span>
        </div>

        <div className="grid grid-cols-1 lg:grid-cols-12 gap-6 items-start">
          {/* Left: Itemized Credit Breakdown */}
          <div className="lg:col-span-7 divide-y divide-slate-100 border-t border-b border-slate-100 text-xs">
            {estimate.lines.map((line) => (
              <div key={line.label} className="py-2.5 flex items-start justify-between gap-4">
                <div className="min-w-0">
                  <div className="font-medium text-slate-800">{line.label}</div>
                  <div className="text-[11px] text-slate-500 mt-0.5">{line.detail}</div>
                </div>
                <div className="text-right font-mono tabular-nums shrink-0 font-semibold text-slate-900">
                  {line.credits} credits
                </div>
              </div>
            ))}
          </div>

          {/* Right: Total Spend, Project Credit Budget & Final Generate Gate */}
          <div className="lg:col-span-5 space-y-4">
            <div className="flex items-baseline justify-between gap-3 pb-3 border-b border-slate-200">
              <div>
                <div className="text-xs font-medium text-slate-500">Total Estimated Spend</div>
                {estimate.savedCredits > 0 && (
                  <div className="text-[11px] text-emerald-700 mt-0.5">
                    Saved {estimate.savedCredits} credits vs unoptimized 1080p + full 9:16
                  </div>
                )}
              </div>
              <div className="text-right font-mono tabular-nums text-2xl font-bold text-slate-900 whitespace-nowrap">
                {estimate.totalCredits} credits
              </div>
            </div>

            {/* Project Credit Budget Limit */}
            <div className="space-y-2 text-xs">
              <div className="flex items-center justify-between gap-2">
                <label className="text-slate-700 font-medium">Project Credit Budget Limit</label>
                <div className="flex items-center gap-1.5">
                  <input
                    type="number"
                    min={0}
                    max={1000000}
                    value={projectCreditBudget ?? 0}
                    onChange={(e) => {
                      const val = Math.max(0, Math.round(Number(e.target.value) || 0));
                      onUpdateProjectCreditBudget(val === 0 ? null : val);
                    }}
                    className="w-24 px-2 py-1 text-right text-xs font-mono tabular-nums bg-slate-50 border border-slate-300 rounded-md focus:bg-white focus:border-[#2563EB] focus:outline-none"
                    aria-label="Project credit budget limit"
                  />
                  <span className="text-[11px] text-slate-500">credits</span>
                </div>
              </div>
              <div className="flex items-center justify-between text-[11px] text-slate-500">
                <span>{hasBudgetCap ? 'Budget Remaining (0 = no cap)' : 'No credit cap set on this project'}</span>
                <span
                  className={`font-mono tabular-nums font-semibold ${
                    withinProjectBudget ? 'text-emerald-700' : 'text-red-600'
                  }`}
                >
                  {projectBudgetRemaining === null
                    ? 'Unlimited'
                    : `${projectBudgetRemaining} credits left`}
                </span>
              </div>
              {projectSpentCredits > 0 && (
                <div className="flex items-center justify-between text-[11px] text-slate-500">
                  <span>Already Spent on This Project</span>
                  <span className="font-mono tabular-nums">{projectSpentCredits} credits</span>
                </div>
              )}
            </div>

            {!withinProjectBudget && (
              <div className="p-3 rounded-lg bg-red-50 border border-red-200 text-xs text-red-900 space-y-2">
                <div className="flex items-start gap-2">
                  <AlertTriangle className="w-4 h-4 text-red-600 shrink-0 mt-0.5" />
                  <div>
                    <div className="font-semibold">Exceeds Project Budget</div>
                    <p className="text-[11px] text-red-800 mt-0.5 leading-relaxed">
                      Estimated spend ({estimate.totalCredits} credits) exceeds remaining budget (
                      {projectBudgetRemaining} credits) by {budgetShortfall} credits.
                    </p>
                  </div>
                </div>
                <button
                  type="button"
                  onClick={onOpenCreditsTab}
                  className="w-full px-3 py-1.5 text-xs font-semibold text-red-900 bg-white border border-red-300 hover:bg-red-100/60 rounded-md transition-colors"
                >
                  Open Budget &amp; Cost Controls
                </button>
              </div>
            )}

            <div className="pt-2 border-t border-slate-100 space-y-3">
              <label className="flex items-start gap-2.5 text-xs text-slate-700 cursor-pointer select-none">
                <input
                  type="checkbox"
                  checked={approved}
                  onChange={(e) => onSetApproved(e.target.checked)}
                  className="mt-0.5 h-4 w-4 rounded border-slate-300 text-[#2563EB]"
                />
                <span>
                  I have reviewed the scenes, starting frames, output formats, and credit estimate. Approve AI video generation.
                </span>
              </label>

              <button
                type="button"
                disabled={
                  !approved ||
                  !withinProjectBudget ||
                  isGenerating ||
                  (!deliverables.generate16x9 && !deliverables.generate9x16)
                }
                onClick={onApproveAndGenerate}
                className="w-full min-h-[46px] px-4 py-2.5 text-sm font-semibold text-white bg-[#2563EB] hover:bg-blue-700 disabled:bg-slate-300 disabled:cursor-not-allowed rounded-xl transition-colors flex items-center justify-center gap-2"
              >
                {!withinProjectBudget ? (
                  <AlertTriangle className="w-4 h-4" />
                ) : approved ? (
                  <ShieldCheck className="w-4 h-4" />
                ) : (
                  <CheckCircle2 className="w-4 h-4" />
                )}
                {isGenerating
                  ? 'Generating Synced AI Scenes...'
                  : !withinProjectBudget
                    ? `Over Project Budget by ${budgetShortfall} Credits`
                    : 'Approve & Generate AI Video'}
              </button>

              {!studioStatus?.geminiConfigured && (
                <p className="text-[11px] text-slate-500 leading-relaxed">
                  Add <code className="font-mono text-slate-700">GEMINI_API_KEY</code> in Settings &gt; Secrets to enable live AI generation, or test FFmpeg audio-synced assembly below:
                </p>
              )}

              <div className="grid grid-cols-2 gap-2">
                <button
                  type="button"
                  disabled={isAssembling}
                  onClick={() => onRenderAnimaticPreview('16:9')}
                  className="min-h-[40px] px-3 py-2 text-xs font-medium text-slate-700 bg-slate-100 hover:bg-slate-200 disabled:opacity-50 rounded-xl transition-colors flex items-center justify-center gap-1.5 whitespace-nowrap"
                >
                  <Film className="w-3.5 h-3.5 shrink-0" />
                  16:9 Animatic (0 cr)
                </button>
                <button
                  type="button"
                  disabled={isAssembling || estimate.shortHighlightScenes === 0}
                  onClick={() => onRenderAnimaticPreview('9:16')}
                  className="min-h-[40px] px-3 py-2 text-xs font-medium text-slate-700 bg-slate-100 hover:bg-slate-200 disabled:opacity-50 rounded-xl transition-colors flex items-center justify-center gap-1.5 whitespace-nowrap"
                >
                  <Sparkles className="w-3.5 h-3.5 shrink-0" />
                  9:16 Short (0 cr)
                </button>
              </div>
            </div>
          </div>
        </div>
      </section>
    </div>
  );
};
