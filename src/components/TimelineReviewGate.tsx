import React, { useMemo, useState } from 'react';
import {
  AlertTriangle,
  CheckCircle2,
  Copy,
  Film,
  Merge,
  Mic,
  Minus,
  Play,
  Plus,
  Scissors,
  ShieldCheck,
  Smartphone,
  Sparkles,
  Trash2,
  Tv,
} from 'lucide-react';
import type {
  AudioAsset,
  CharacterProfile,
  CostEstimate,
  OutputDeliverables,
  ScenePlan,
  ShortsMode,
  StudioStatus,
} from '../types';
import { formatTimecode } from '../lib/credits';
import {
  applySceneRenameAndAdjust,
  MIN_SCENE_SEC,
  normalizeFollowingScenes,
  rippleAdjustSceneEnd,
  rippleAdjustSceneStart,
} from '../lib/timelineSync';
import { AudioWaveformTimeline } from './AudioWaveformTimeline';

interface TimelineReviewGateProps {
  audio: AudioAsset;
  scenes: ScenePlan[];
  characters: CharacterProfile[];
  castCharacterIds: string[];
  deliverables: OutputDeliverables;
  estimate: CostEstimate;
  projectCreditBudget: number | null;
  projectSpentCredits: number;
  approved: boolean;
  studioStatus: StudioStatus | null;
  isGenerating: boolean;
  isAssembling: boolean;
  onUpdateScene: (sceneId: string, patch: Partial<ScenePlan>) => void;
  onReplaceScenes: (nextScenes: ScenePlan[]) => void;
  onAddScene: () => void;
  onDeleteScene: (sceneId: string) => void;
  onUpdateDeliverables: (patch: Partial<OutputDeliverables>) => void;
  onUpdateProjectCreditBudget: (nextBudget: number | null) => void;
  onSetApproved: (val: boolean) => void;
  onApproveAndGenerate: () => void;
  onRenderAnimaticPreview: (format: '16:9' | '9:16') => void;
  onOpenCreditsTab: () => void;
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
  audio,
  scenes,
  characters,
  castCharacterIds,
  deliverables,
  estimate,
  projectCreditBudget,
  projectSpentCredits,
  approved,
  studioStatus,
  isGenerating,
  isAssembling,
  onUpdateScene,
  onReplaceScenes,
  onAddScene,
  onDeleteScene,
  onUpdateDeliverables,
  onUpdateProjectCreditBudget,
  onSetApproved,
  onApproveAndGenerate,
  onRenderAnimaticPreview,
  onOpenCreditsTab,
}) => {
  const [activeSceneId, setActiveSceneId] = useState<string | null>(scenes[0]?.id || null);
  const [seekTrigger, setSeekTrigger] = useState<{ timeSec: number; nonce: number } | null>(null);
  const [filterMode, setFilterMode] = useState<'all' | 'shorts'>('all');
  const [editingTimeField, setEditingTimeField] = useState<Record<string, string>>({});

  const charMap = useMemo(() => new Map(characters.map((c) => [c.id, c])), [characters]);
  const castCharacters = useMemo(() => {
    const selected = characters.filter((c) => castCharacterIds.includes(c.id));
    return selected.length > 0 ? selected : characters;
  }, [characters, castCharacterIds]);

  const visibleScenes =
    filterMode === 'shorts' ? scenes.filter((s) => s.includeInShort) : scenes;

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

  const handleJumpAndPlay = (sc: ScenePlan) => {
    setActiveSceneId(sc.id);
    setSeekTrigger({ timeSec: sc.startSec, nonce: Date.now() });
  };

  const toggleCharacterInScene = (sc: ScenePlan, charId: string) => {
    const realIdx = scenes.findIndex((item) => item.id === sc.id);
    const exists = sc.characterIds.includes(charId);
    let next = exists
      ? sc.characterIds.filter((id) => id !== charId)
      : [...sc.characterIds, charId];
    if (next.length === 0) next = [charId];
    const nextSinger =
      sc.lipSyncIntensity === 'reaction_only'
        ? null
        : sc.singingCharacterId && next.includes(sc.singingCharacterId)
          ? sc.singingCharacterId
          : next[0];
    const updated = scenes.map((item) =>
      item.id === sc.id ? { ...item, characterIds: next, singingCharacterId: nextSinger } : item
    );
    onReplaceScenes(normalizeFollowingScenes(updated, Math.max(0, realIdx), castCharacters));
  };

  const handleRenameScene = (sceneId: string, title: string) => {
    const next = applySceneRenameAndAdjust(scenes, sceneId, title, castCharacters);
    onReplaceScenes(next);
  };

  // Adjust a scene's endSec and ripple ALL following scene timelines & character involvement
  const handleAdjustSceneEnd = (sceneIdx: number, newEndSec: number) => {
    const updated = rippleAdjustSceneEnd(
      scenes,
      sceneIdx,
      newEndSec,
      audio.durationSec || 32,
      castCharacters
    );
    onReplaceScenes(updated);
  };

  // Adjust a scene's startSec and ripple neighboring/following scene timelines
  const handleAdjustSceneStart = (sceneIdx: number, newStartSec: number) => {
    const updated = rippleAdjustSceneStart(
      scenes,
      sceneIdx,
      newStartSec,
      audio.durationSec || 32,
      castCharacters
    );
    onReplaceScenes(updated);
  };

  // Merge scene with next scene (great for turning two short chunks into a 00:05-00:18 Hook)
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
    };
    const updated = [
      ...scenes.slice(0, sceneIdx),
      merged,
      ...scenes.slice(sceneIdx + 2),
    ].map((item, idx) => ({ ...item, index: idx + 1 }));
    onReplaceScenes(normalizeFollowingScenes(updated, sceneIdx, castCharacters));
    setActiveSceneId(merged.id);
  };

  return (
    <div className="space-y-6">
      {/* Interactive Audio Waveform & Draggable Visual Timeline */}
      <AudioWaveformTimeline
        audio={audio}
        scenes={scenes}
        characters={characters}
        activeSceneId={activeSceneId}
        onSelectScene={setActiveSceneId}
        onReplaceScenes={(next) => onReplaceScenes(normalizeFollowingScenes(next, 0, castCharacters))}
        onRenameScene={handleRenameScene}
        seekTrigger={seekTrigger}
      />

      {/* Main 12-col split: Scene Breakdown Table (8) + Deliverables & Credit Approval Gate (4) */}
      <div className="grid grid-cols-1 xl:grid-cols-12 gap-6 items-start">
        {/* Left: Scene Timeline & Character Involvement Review */}
        <div className="xl:col-span-8 space-y-4">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <div>
              <h2 className="text-base font-semibold text-slate-900">
                Scene Timeline &amp; Character Involvement
              </h2>
              <p className="text-xs text-slate-500 mt-0.5">
                Drag dividers on the waveform above or edit exact start/end times and scene names (e.g., Opening Music 00:00–00:05, Hook 00:05–00:18).
              </p>
            </div>

            <div className="flex items-center gap-2">
              <div className="flex items-center gap-1 p-1 bg-slate-100 rounded-lg">
                <button
                  type="button"
                  onClick={() => setFilterMode('all')}
                  className={`px-3 py-1.5 text-xs font-medium rounded-md transition-colors whitespace-nowrap ${
                    filterMode === 'all'
                      ? 'bg-white text-slate-900 shadow-xs'
                      : 'text-slate-600 hover:text-slate-900'
                  }`}
                >
                  All Scenes ({scenes.length})
                </button>
                <button
                  type="button"
                  onClick={() => setFilterMode('shorts')}
                  className={`px-3 py-1.5 text-xs font-medium rounded-md transition-colors whitespace-nowrap ${
                    filterMode === 'shorts'
                      ? 'bg-white text-slate-900 shadow-xs'
                      : 'text-slate-600 hover:text-slate-900'
                  }`}
                >
                  9:16 Shorts ({estimate.shortHighlightScenes})
                </button>
              </div>
              <button
                type="button"
                onClick={onAddScene}
                className="px-3 py-2 text-xs font-medium text-slate-700 bg-white border border-slate-300 hover:bg-slate-50 rounded-lg transition-colors flex items-center gap-1.5 whitespace-nowrap shrink-0"
              >
                <Plus className="w-3.5 h-3.5" />
                Add Scene
              </button>
            </div>
          </div>

          <div className="space-y-3">
            {visibleScenes.map((sc) => {
              const realIdx = scenes.findIndex((item) => item.id === sc.id);
              const isSelected = sc.id === activeSceneId;
              const earlierScenes = scenes.filter(
                (other) => other.index < sc.index && !other.reuseSourceSceneId
              );
              const startKey = `${sc.id}_start`;
              const endKey = `${sc.id}_end`;

              return (
                <div
                  key={sc.id}
                  onClick={() => setActiveSceneId(sc.id)}
                  className={`bg-white border rounded-xl p-4 transition-colors ${
                    isSelected ? 'border-[#2563EB]' : 'border-slate-200 hover:border-slate-300'
                  }`}
                >
                  {/* Top Scene Name + Exact Start/End Timecode Row */}
                  <div className="flex flex-wrap items-center justify-between gap-3 pb-3 border-b border-slate-100">
                    <div className="flex items-center gap-3 min-w-0 flex-1">
                      <button
                        type="button"
                        onClick={(e) => {
                          e.stopPropagation();
                          handleJumpAndPlay(sc);
                        }}
                        className="h-8 w-8 rounded-lg bg-slate-100 hover:bg-[#0F172A] hover:text-white text-slate-700 flex items-center justify-center transition-colors shrink-0"
                        title="Play this scene segment"
                      >
                        <Play className="w-3.5 h-3.5 ml-0.5" />
                      </button>

                      <div className="min-w-0 flex-1 space-y-1.5">
                        {/* Scene Name + Section Tag Row */}
                        <div className="flex flex-wrap items-center gap-2">
                          <span className="text-xs font-mono font-semibold text-slate-500">
                            S{sc.index}
                          </span>
                          <input
                            type="text"
                            value={sc.title}
                            onClick={(e) => e.stopPropagation()}
                            onChange={(e) => handleRenameScene(sc.id, e.target.value)}
                            placeholder="Scene name (e.g., Opening Music, Hook)"
                            className="text-sm font-semibold text-slate-900 bg-slate-50/80 hover:bg-slate-100/80 focus:bg-white border border-slate-200 focus:border-[#2563EB] focus:outline-none rounded-md px-2.5 py-1 min-w-[180px] flex-1 max-w-xs"
                          />
                          <select
                            value={sc.sectionType}
                            onClick={(e) => e.stopPropagation()}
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
                                  nextItem.lipSyncIntensity = 'full_singing';
                                  nextItem.includeInShort = true;
                                  nextItem.isRecommendedShort = true;
                                  if (castCharacters.length > 0) {
                                    nextItem.characterIds = castCharacters.slice(0, 3).map((c) => c.id);
                                  }
                                }
                                return nextItem;
                              });
                              onReplaceScenes(
                                normalizeFollowingScenes(patched, realIdx, castCharacters)
                              );
                            }}
                            className="text-xs text-slate-700 bg-white border border-slate-200 rounded-md px-2 py-1 focus:outline-none focus:border-[#2563EB]"
                          >
                            {SECTION_PRESETS.map((preset) => (
                              <option key={preset} value={preset}>
                                {preset}
                              </option>
                            ))}
                          </select>
                        </div>

                        {/* Editable Start – End Timecode Controls */}
                        <div
                          onClick={(e) => e.stopPropagation()}
                          className="flex flex-wrap items-center gap-2 text-xs text-slate-600 font-mono tabular-nums"
                        >
                          <div className="flex items-center gap-1">
                            <span className="font-sans text-[11px] text-slate-400">Start</span>
                            <input
                              type="text"
                              disabled={realIdx === 0}
                              value={editingTimeField[startKey] ?? formatTimecode(sc.startSec)}
                              onChange={(e) =>
                                setEditingTimeField((prev) => ({
                                  ...prev,
                                  [startKey]: e.target.value,
                                }))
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
                              className="w-14 px-1.5 py-0.5 text-center text-xs bg-slate-50 border border-slate-200 rounded disabled:opacity-60 focus:bg-white focus:border-[#2563EB] focus:outline-none"
                              title="Format MM:SS or seconds"
                            />
                          </div>

                          <span className="text-slate-400">–</span>

                          <div className="flex items-center gap-1">
                            <span className="font-sans text-[11px] text-slate-400">End</span>
                            <input
                              type="text"
                              value={editingTimeField[endKey] ?? formatTimecode(sc.endSec)}
                              onChange={(e) =>
                                setEditingTimeField((prev) => ({
                                  ...prev,
                                  [endKey]: e.target.value,
                                }))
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
                              className="w-14 px-1.5 py-0.5 text-center text-xs bg-slate-50 border border-slate-200 rounded focus:bg-white focus:border-[#2563EB] focus:outline-none"
                              title="Format MM:SS or seconds"
                            />
                          </div>

                          {/* -1s / +1s precision nudge buttons */}
                          <div className="flex items-center gap-0.5 ml-1">
                            <button
                              type="button"
                              onClick={() => handleAdjustSceneEnd(realIdx, sc.endSec - 1)}
                              disabled={sc.durationSec <= MIN_SCENE_SEC}
                              className="h-6 w-6 rounded border border-slate-200 bg-white hover:bg-slate-50 disabled:opacity-35 flex items-center justify-center text-slate-600"
                              title="Shorten scene by 1 second"
                            >
                              <Minus className="w-3 h-3" />
                            </button>
                            <span className="px-1.5 text-[11px] font-semibold text-slate-800">
                              {sc.durationSec}s
                            </span>
                            <button
                              type="button"
                              onClick={() => handleAdjustSceneEnd(realIdx, sc.endSec + 1)}
                              className="h-6 w-6 rounded border border-slate-200 bg-white hover:bg-slate-50 flex items-center justify-center text-slate-600"
                              title="Extend scene by 1 second"
                            >
                              <Plus className="w-3 h-3" />
                            </button>
                          </div>

                          {sc.durationSec > 15 && (
                            <span className="font-sans text-[11px] text-amber-700">
                              Over 15s (auto-stitched in render)
                            </span>
                          )}
                        </div>
                      </div>
                    </div>

                    <div className="flex items-center gap-2.5 shrink-0">
                      {/* 9:16 Shorts Highlight Toggle */}
                      <label
                        onClick={(e) => e.stopPropagation()}
                        className="flex items-center gap-2 text-xs cursor-pointer select-none whitespace-nowrap"
                      >
                        <input
                          type="checkbox"
                          checked={sc.includeInShort}
                          onChange={(e) =>
                            onUpdateScene(sc.id, { includeInShort: e.target.checked })
                          }
                          className="h-4 w-4 rounded border-slate-300 text-[#D97706] focus:ring-[#D97706]"
                        />
                        <span
                          className={
                            sc.includeInShort
                              ? 'font-medium text-[#B45309]'
                              : 'text-slate-600'
                          }
                        >
                          9:16 Short
                        </span>
                      </label>

                      {realIdx < scenes.length - 1 && (
                        <button
                          type="button"
                          onClick={(e) => {
                            e.stopPropagation();
                            handleMergeWithNext(realIdx);
                          }}
                          className="p-1.5 text-slate-400 hover:text-[#2563EB] rounded-md transition-colors"
                          title={`Merge Scene ${sc.index} with Scene ${sc.index + 1}`}
                        >
                          <Merge className="w-3.5 h-3.5" />
                        </button>
                      )}

                      {scenes.length > 1 && (
                        <button
                          type="button"
                          onClick={(e) => {
                            e.stopPropagation();
                            onDeleteScene(sc.id);
                          }}
                          className="p-1.5 text-slate-400 hover:text-red-600 rounded-md transition-colors"
                          title="Delete scene and close gap"
                        >
                          <Trash2 className="w-3.5 h-3.5" />
                        </button>
                      )}
                    </div>
                  </div>

                  {/* Recommended Short Rationale */}
                  {sc.isRecommendedShort && (
                    <div className="mt-2.5 flex items-center gap-2 text-xs text-amber-800 bg-amber-50/80 border border-amber-200/80 rounded-lg px-3 py-1.5">
                      <Scissors className="w-3.5 h-3.5 shrink-0 text-[#D97706]" />
                      <span>
                        <strong className="font-semibold">Recommended Shorts Highlight:</strong>{' '}
                        {sc.shortReason}
                      </span>
                    </div>
                  )}

                  {/* Body Grid: Lyrics + Characters Involved + Visual Direction */}
                  <div className="mt-3.5 grid grid-cols-1 md:grid-cols-12 gap-4">
                    {/* Lyrics & Lip-Sync */}
                    <div className="md:col-span-6 space-y-2.5">
                      <div>
                        <label className="block text-[11px] font-medium text-slate-500 mb-1">
                          Exact Lyrics Synced to This Window (leave blank for instrumental/opening music)
                        </label>
                        <textarea
                          rows={2}
                          value={sc.lyrics}
                          onChange={(e) => onUpdateScene(sc.id, { lyrics: e.target.value })}
                          className="w-full px-3 py-2 text-xs text-slate-900 bg-slate-50 border border-slate-200 rounded-lg focus:bg-white focus:outline-none focus:ring-2 focus:ring-[#2563EB]/20 focus:border-[#2563EB]"
                        />
                      </div>

                      <div>
                        <label className="block text-[11px] font-medium text-slate-500 mb-1">
                          Visual Staging &amp; Camera Direction
                        </label>
                        <textarea
                          rows={2}
                          value={sc.visualPrompt}
                          onChange={(e) => onUpdateScene(sc.id, { visualPrompt: e.target.value })}
                          className="w-full px-3 py-2 text-xs text-slate-700 bg-slate-50 border border-slate-200 rounded-lg focus:bg-white focus:outline-none focus:ring-2 focus:ring-[#2563EB]/20 focus:border-[#2563EB]"
                        />
                      </div>
                    </div>

                    {/* Characters Involved & Lip-Sync Role */}
                    <div className="md:col-span-6 space-y-3">
                      <div>
                        <label className="block text-[11px] font-medium text-slate-500 mb-1.5">
                          Characters Involved (Reference Images Locked)
                        </label>
                        <div className="flex flex-wrap gap-2">
                          {castCharacters.map((ch) => {
                            const inScene = sc.characterIds.includes(ch.id);
                            const isSinger = sc.singingCharacterId === ch.id && inScene;
                            return (
                              <button
                                key={ch.id}
                                type="button"
                                onClick={(e) => {
                                  e.stopPropagation();
                                  toggleCharacterInScene(sc, ch.id);
                                }}
                                className={`flex items-center gap-2 pr-2.5 pl-1 py-1 rounded-lg border text-xs transition-colors ${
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
                                {isSinger && (
                                  <Mic className="w-3 h-3 text-[#2563EB] shrink-0" />
                                )}
                              </button>
                            );
                          })}
                        </div>
                      </div>

                      <div className="grid grid-cols-2 gap-2.5">
                        <div>
                          <label className="block text-[11px] font-medium text-slate-500 mb-1">
                            Active Lip-Sync Singer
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
                                        ? item.lipSyncIntensity === 'reaction_only'
                                          ? ('full_singing' as const)
                                          : item.lipSyncIntensity
                                        : ('reaction_only' as const),
                                    }
                                  : item
                              );
                              onReplaceScenes(
                                normalizeFollowingScenes(updated, realIdx, castCharacters)
                              );
                            }}
                            className="w-full px-2.5 py-1.5 text-xs bg-white border border-slate-200 rounded-lg focus:outline-none focus:border-[#2563EB]"
                          >
                            <option value="">None (Instrumental / Reaction Only)</option>
                            {sc.characterIds.map((cid) => {
                              const ch = charMap.get(cid);
                              return (
                                <option key={cid} value={cid}>
                                  {ch?.name || cid}
                                </option>
                              );
                            })}
                          </select>
                        </div>

                        <div>
                          <label className="block text-[11px] font-medium text-slate-500 mb-1">
                            Lip-Sync Mode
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
                                        mode === 'reaction_only'
                                          ? null
                                          : item.singingCharacterId || item.characterIds[0] || null,
                                    }
                                  : item
                              );
                              onReplaceScenes(
                                normalizeFollowingScenes(updated, realIdx, castCharacters)
                              );
                            }}
                            className="w-full px-2.5 py-1.5 text-xs bg-white border border-slate-200 rounded-lg focus:outline-none focus:border-[#2563EB]"
                          >
                            <option value="full_singing">Full Singing Lip-Sync</option>
                            <option value="gentle_hum">Gentle Singing / Sway</option>
                            <option value="reaction_only">Instrumental / Reaction Only</option>
                          </select>
                        </div>
                      </div>

                      {/* Chorus Clip Reuse Cost Saver */}
                      {earlierScenes.length > 0 && (
                        <div className="pt-1">
                          <label className="flex items-center gap-1.5 text-[11px] font-medium text-slate-500 mb-1">
                            <Copy className="w-3 h-3 text-slate-400" />
                            Cost Saver: Reuse Repeated Chorus Clip
                          </label>
                          <select
                            value={sc.reuseSourceSceneId || ''}
                            onChange={(e) =>
                              onUpdateScene(sc.id, {
                                reuseSourceSceneId: e.target.value || null,
                              })
                            }
                            className="w-full px-2.5 py-1.5 text-xs bg-white border border-slate-200 rounded-lg focus:outline-none focus:border-[#2563EB]"
                          >
                            <option value="">Generate fresh AI clip for Scene {sc.index}</option>
                            {earlierScenes.map((prev) => (
                              <option key={prev.id} value={prev.id}>
                                Reuse Scene {prev.index} clip ({prev.title}) — 0 credits
                              </option>
                            ))}
                          </select>
                        </div>
                      )}
                    </div>
                  </div>
                </div>
              );
            })}
          </div>
        </div>

        {/* Right: Deliverables Picker, Pre-Generation Credit Estimate & Approval Gate */}
        <div className="xl:col-span-4 space-y-4 xl:sticky xl:top-6">
          {/* Output Formats (16:9 + 9:16 Shorts) */}
          <div className="bg-white border border-slate-200 rounded-xl p-5 space-y-4">
            <div>
              <h3 className="text-sm font-semibold text-slate-900">
                YouTube Output Formats
              </h3>
              <p className="text-xs text-slate-500 mt-0.5">
                Choose formats before generation, or add 9:16 Shorts highlights afterward.
              </p>
            </div>

            <div className="space-y-2.5">
              <label className="flex items-start gap-3 p-3 rounded-lg border border-slate-200 hover:bg-slate-50/70 cursor-pointer">
                <input
                  type="checkbox"
                  checked={deliverables.generate16x9}
                  onChange={(e) => onUpdateDeliverables({ generate16x9: e.target.checked })}
                  className="mt-0.5 h-4 w-4 rounded border-slate-300 text-[#2563EB]"
                />
                <div className="min-w-0 flex-1">
                  <div className="flex items-center gap-1.5 text-xs font-semibold text-slate-900">
                    <Tv className="w-3.5 h-3.5 text-slate-500" />
                    16:9 YouTube Long Video
                  </div>
                  <p className="text-[11px] text-slate-500 mt-0.5">
                    Full {formatTimecode(estimate.longDurationSec)} nursery rhyme synced to master audio.
                  </p>
                </div>
              </label>

              <label className="flex items-start gap-3 p-3 rounded-lg border border-slate-200 hover:bg-slate-50/70 cursor-pointer">
                <input
                  type="checkbox"
                  checked={deliverables.generate9x16}
                  onChange={(e) => onUpdateDeliverables({ generate9x16: e.target.checked })}
                  className="mt-0.5 h-4 w-4 rounded border-slate-300 text-[#2563EB]"
                />
                <div className="min-w-0 flex-1">
                  <div className="flex items-center gap-1.5 text-xs font-semibold text-slate-900">
                    <Smartphone className="w-3.5 h-3.5 text-slate-500" />
                    9:16 YouTube Shorts
                  </div>
                  <p className="text-[11px] text-slate-500 mt-0.5">
                    {estimate.shortHighlightScenes} highlight segment
                    {estimate.shortHighlightScenes === 1 ? '' : 's'} ({estimate.shortDurationSec}s) ·{' '}
                    {recommendedCount} AI recommended.
                  </p>
                </div>
              </label>
            </div>

            {deliverables.generate9x16 && (
              <div className="pt-1 space-y-2">
                <label className="block text-xs font-medium text-slate-700">
                  9:16 Shorts Strategy (Cost Control)
                </label>
                {(
                  [
                    {
                      id: 'reframe_highlights',
                      title: 'Highlight Smart Reframe (Recommended)',
                      desc: 'Auto-crops your 16:9 highlight scenes to 9:16 via FFmpeg · 0 extra video credits',
                    },
                    {
                      id: 'native_highlights',
                      title: 'Native 9:16 AI — Highlights Only',
                      desc: `Dedicated vertical AI clips for ${estimate.shortHighlightScenes} highlight scene(s) only`,
                    },
                    {
                      id: 'native_full',
                      title: 'Native 9:16 AI — Full Song',
                      desc: 'Regenerates every scene vertically (highest credit cost)',
                    },
                  ] as Array<{ id: ShortsMode; title: string; desc: string }>
                ).map((opt) => (
                  <button
                    key={opt.id}
                    type="button"
                    onClick={() => onUpdateDeliverables({ shortsMode: opt.id })}
                    className={`w-full text-left p-2.5 rounded-lg border transition-colors ${
                      deliverables.shortsMode === opt.id
                        ? 'border-[#2563EB] bg-blue-50/60'
                        : 'border-slate-200 hover:bg-slate-50'
                    }`}
                  >
                    <div className="text-xs font-semibold text-slate-900">{opt.title}</div>
                    <div className="text-[11px] text-slate-500 mt-0.5">{opt.desc}</div>
                  </button>
                ))}
              </div>
            )}

            {/* Resolution & Simplicity Toggles */}
            <div className="pt-3 border-t border-slate-100 space-y-2.5">
              <div className="flex items-center justify-between gap-2">
                <span className="text-xs font-medium text-slate-700">AI Render Quality</span>
                <div className="flex items-center gap-1 p-0.5 bg-slate-100 rounded-md">
                  <button
                    type="button"
                    onClick={() => onUpdateDeliverables({ resolution: '720p' })}
                    className={`px-2.5 py-1 text-xs font-medium rounded transition-colors ${
                      deliverables.resolution === '720p'
                        ? 'bg-white text-slate-900 shadow-xs'
                        : 'text-slate-600'
                    }`}
                  >
                    720p (Save 43%)
                  </button>
                  <button
                    type="button"
                    onClick={() => onUpdateDeliverables({ resolution: '1080p' })}
                    className={`px-2.5 py-1 text-xs font-medium rounded transition-colors ${
                      deliverables.resolution === '1080p'
                        ? 'bg-white text-slate-900 shadow-xs'
                        : 'text-slate-600'
                    }`}
                  >
                    Native 1080p
                  </button>
                </div>
              </div>

              <label className="flex items-center justify-between gap-2 text-xs text-slate-700 cursor-pointer">
                <span>Upscale 720p to 1080p YouTube HD in FFmpeg (0 credits)</span>
                <input
                  type="checkbox"
                  checked={deliverables.upscaleTo1080pWithFfmpeg}
                  onChange={(e) =>
                    onUpdateDeliverables({ upscaleTo1080pWithFfmpeg: e.target.checked })
                  }
                  className="h-4 w-4 rounded border-slate-300 text-[#2563EB]"
                />
              </label>

              <label className="flex items-center justify-between gap-2 text-xs text-slate-700 cursor-pointer">
                <span>Reuse repeated chorus clips automatically</span>
                <input
                  type="checkbox"
                  checked={deliverables.enableChorusReuse}
                  onChange={(e) =>
                    onUpdateDeliverables({ enableChorusReuse: e.target.checked })
                  }
                  className="h-4 w-4 rounded border-slate-300 text-[#2563EB]"
                />
              </label>

              <label className="flex items-center justify-between gap-2 text-xs text-slate-700 cursor-pointer">
                <span>Burn synced nursery rhyme lyrics onto video</span>
                <input
                  type="checkbox"
                  checked={deliverables.burnSubtitles}
                  onChange={(e) =>
                    onUpdateDeliverables({ burnSubtitles: e.target.checked })
                  }
                  className="h-4 w-4 rounded border-slate-300 text-[#2563EB]"
                />
              </label>
            </div>
          </div>

          {/* Pre-Generation Credits & Approval Gate */}
          <div className="bg-white border border-slate-200 rounded-xl p-5 space-y-4">
            <div className="flex items-center justify-between gap-2">
              <h3 className="text-sm font-semibold text-slate-900">
                Pre-Generation Credit Summary
              </h3>
              <span className="text-xs font-mono tabular-nums text-emerald-700 font-medium whitespace-nowrap">
                {estimate.savedCredits > 0 ? `Saving ${estimate.savedCredits} credits` : 'Baseline'}
              </span>
            </div>

            <div className="divide-y divide-slate-100 text-xs">
              {estimate.lines.map((line) => (
                <div key={line.label} className="py-2 flex items-start justify-between gap-3">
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

            <div className="pt-3 border-t border-slate-200 space-y-2">
              <div className="flex items-baseline justify-between gap-3">
                <div>
                  <div className="text-xs font-medium text-slate-500">Total Estimated Spend</div>
                  {estimate.savedCredits > 0 && (
                    <div className="text-[11px] text-emerald-700 mt-0.5">
                      Saved {estimate.savedCredits} credits vs unoptimized 1080p + full 9:16
                    </div>
                  )}
                </div>
                <div className="text-right font-mono tabular-nums text-xl font-bold text-slate-900 whitespace-nowrap">
                  {estimate.totalCredits} credits
                </div>
              </div>

              {/* Editable Per-Project Credit Budget Limit */}
              <div className="pt-2.5 border-t border-slate-100 space-y-2">
                <div className="flex items-center justify-between gap-2 text-xs">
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
            </div>

            {/* Hard Stop Alert when Estimated Spend Exceeds Project Credit Budget */}
            {!withinProjectBudget && (
              <div className="p-3 rounded-lg bg-red-50 border border-red-200 text-xs text-red-900 space-y-2">
                <div className="flex items-start gap-2">
                  <AlertTriangle className="w-4 h-4 text-red-600 shrink-0 mt-0.5" />
                  <div>
                    <div className="font-semibold">
                      Generation Stopped — Exceeds Project Budget
                    </div>
                    <p className="text-[11px] text-red-800 mt-0.5 leading-relaxed">
                      Estimated spend ({estimate.totalCredits} credits) exceeds this project&apos;s
                      remaining credit limit ({projectBudgetRemaining} credits) by {budgetShortfall}{' '}
                      credits. Increase the project budget above, or reduce spend with 720p, Chorus
                      Reuse, and Smart Reframe.
                    </p>
                  </div>
                </div>
                <button
                  type="button"
                  onClick={onOpenCreditsTab}
                  className="w-full px-3 py-1.5 text-xs font-semibold text-red-900 bg-white border border-red-300 hover:bg-red-100/60 rounded-md transition-colors"
                >
                  Open Project Budget &amp; Cost Controls
                </button>
              </div>
            )}

            {/* Mandatory Approval Checkbox */}
            <div className="pt-3 border-t border-slate-100 space-y-3">
              <label className="flex items-start gap-2.5 text-xs text-slate-700 cursor-pointer select-none">
                <input
                  type="checkbox"
                  checked={approved}
                  onChange={(e) => onSetApproved(e.target.checked)}
                  className="mt-0.5 h-4 w-4 rounded border-slate-300 text-[#2563EB]"
                />
                <span>
                  I have reviewed the audio timeline, scene names, characters involved, 9:16 Shorts
                  highlights, and project credit estimate. Approve generation.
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
                className="w-full px-4 py-2.5 text-sm font-semibold text-white bg-[#2563EB] hover:bg-blue-700 disabled:bg-slate-300 disabled:cursor-not-allowed rounded-lg transition-colors flex items-center justify-center gap-2"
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
                  API key not attached yet — live AI scene generation will activate as soon as you add{' '}
                  <code className="font-mono text-slate-700">GEMINI_API_KEY</code> in Settings &gt; Secrets. Meanwhile, you can test real FFmpeg audio-synced assembly right now:
                </p>
              )}

              <div className="grid grid-cols-2 gap-2">
                <button
                  type="button"
                  disabled={isAssembling}
                  onClick={() => onRenderAnimaticPreview('16:9')}
                  className="px-3 py-2 text-xs font-medium text-slate-700 bg-slate-100 hover:bg-slate-200 disabled:opacity-50 rounded-lg transition-colors flex items-center justify-center gap-1.5 whitespace-nowrap"
                >
                  <Film className="w-3.5 h-3.5" />
                  16:9 Animatic (0 credits)
                </button>
                <button
                  type="button"
                  disabled={isAssembling || estimate.shortHighlightScenes === 0}
                  onClick={() => onRenderAnimaticPreview('9:16')}
                  className="px-3 py-2 text-xs font-medium text-slate-700 bg-slate-100 hover:bg-slate-200 disabled:opacity-50 rounded-lg transition-colors flex items-center justify-center gap-1.5 whitespace-nowrap"
                >
                  <Sparkles className="w-3.5 h-3.5" />
                  9:16 Short (0 credits)
                </button>
              </div>
            </div>
          </div>
        </div>
      </div>
    </div>
  );
};
