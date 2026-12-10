import React, { useState } from 'react';
import {
  CheckCircle2,
  Download,
  Film,
  Loader2,
  Play,
  RefreshCw,
  Scissors,
  Smartphone,
  Tv,
  AlertCircle,
} from 'lucide-react';
import type {
  AspectRatioTarget,
  CharacterProfile,
  ScenePlan,
  ShortsMode,
  StudioProject,
} from '../types';
import { formatTimecode } from '../lib/credits';
import { getVideoCreditsPerSec } from '../lib/models';

interface ExportsShortsViewProps {
  project: StudioProject;
  characters: CharacterProfile[];
  projectBudgetRemaining: number | null;
  isGenerating: boolean;
  isAssembling: boolean;
  generatingSceneId: string | null;
  onRegenerateScene: (scene: ScenePlan, ratio: AspectRatioTarget) => Promise<void>;
  onResumeRemainingClips?: () => Promise<void>;
  onAssemble: (
    format: AspectRatioTarget,
    options?: { allowAnimaticFallback?: boolean; shortsModeOverride?: ShortsMode }
  ) => Promise<void>;
  onToggleShortScene: (sceneId: string, include: boolean) => void;
  onGenerateNativeShortsHighlights: () => Promise<void>;
}

export const ExportsShortsView: React.FC<ExportsShortsViewProps> = ({
  project,
  characters,
  projectBudgetRemaining,
  isGenerating,
  isAssembling,
  generatingSceneId,
  onRegenerateScene,
  onResumeRemainingClips,
  onAssemble,
  onToggleShortScene,
  onGenerateNativeShortsHighlights,
}) => {
  const [postShortsStrategy, setPostShortsStrategy] = useState<'reframe_highlights' | 'native_highlights'>(
    'reframe_highlights'
  );
  const [previewSceneId, setPreviewSceneId] = useState<string | null>(null);

  const charMap = new Map(characters.map((c) => [c.id, c]));
  const longOut = project.outputs.long16x9;
  const shortOut = project.outputs.short9x16;
  const shortScenes = project.scenes.filter((s) => s.includeInShort);
  const shortDuration = shortScenes.reduce((sum, s) => sum + s.durationSec, 0);
  const ready16x9Count = project.scenes.filter(
    (s) => s.status16x9 === 'ready' || s.status16x9 === 'reused' || Boolean(s.clip16x9Url)
  ).length;
  const perSecRate = getVideoCreditsPerSec(project.deliverables.resolution);
  const pendingUnique16x9Scenes = project.scenes.filter(
    (s) =>
      !(project.deliverables.enableChorusReuse && s.reuseSourceSceneId) &&
      !(s.status16x9 === 'ready' && s.clip16x9Url)
  );
  const remaining16x9Credits = pendingUnique16x9Scenes.reduce(
    (sum, s) => sum + Math.max(3, Math.round(s.durationSec || 8)) * perSecRate,
    0
  );
  const nativeShortRequiredCredits = shortScenes
    .filter((s) => !(project.deliverables.enableChorusReuse && s.reuseSourceSceneId))
    .reduce((sum, s) => sum + Math.max(3, Math.round(s.durationSec)) * perSecRate, 0);
  const canAffordNativeShorts =
    projectBudgetRemaining === null || projectBudgetRemaining >= nativeShortRequiredCredits;

  return (
    <div className="space-y-8">
      <div className="flex flex-wrap items-end justify-between gap-4 border-b border-slate-200 pb-5">
        <div>
          <h1 className="text-2xl font-semibold text-slate-900 tracking-tight">
            Exports &amp; Post-Generation Shorts
          </h1>
          <p className="text-sm text-slate-600 mt-1 max-w-2xl">
            Download frame-accurate, audio-locked YouTube MP4 masters, re-roll individual character action or lip-sync takes, or spin up 9:16 YouTube Shorts highlights anytime after 16:9 generation.
          </p>
        </div>
        <div className="text-xs text-slate-500 font-mono tabular-nums">
          {ready16x9Count}/{project.scenes.length} AI clips ready · {shortScenes.length} Shorts highlight scenes
        </div>
      </div>

      {/* Master Video Deliverables: 16:9 Long + 9:16 Shorts side-by-side on 11" & 13" tablets */}
      <div className="grid grid-cols-1 md:grid-cols-12 gap-5 sm:gap-6 items-stretch">
        {/* 16:9 YouTube Long Master */}
        <div className="md:col-span-7 bg-white border border-slate-200 rounded-xl overflow-hidden flex flex-col">
          <div className="px-5 py-3.5 border-b border-slate-200 flex items-center justify-between gap-3">
            <div className="flex items-center gap-2">
              <Tv className="w-4 h-4 text-slate-500" />
              <h2 className="text-sm font-semibold text-slate-900">
                16:9 YouTube Long Master
              </h2>
            </div>
            {longOut && (
              <span className="text-xs font-mono tabular-nums text-slate-500">
                {formatTimecode(longOut.durationSec)} · {longOut.sceneCount} scenes
              </span>
            )}
          </div>

          <div className="p-5 flex-1 flex flex-col justify-between gap-4">
            {longOut ? (
              <div className="space-y-3">
                <div className="aspect-video w-full bg-slate-950 rounded-xl overflow-hidden border border-slate-200">
                  <video
                    key={longOut.url}
                    src={longOut.url}
                    controls
                    className="w-full h-full object-contain"
                  />
                </div>
                <div className="flex flex-wrap items-center justify-between gap-3 text-xs text-slate-600">
                  <span>{longOut.mode}</span>
                  <div className="flex flex-wrap items-center gap-2">
                    <button
                      type="button"
                      disabled={isAssembling}
                      onClick={() => onAssemble('16:9', { allowAnimaticFallback: ready16x9Count < project.scenes.length })}
                      className="min-h-[42px] px-3.5 py-2 text-xs font-medium text-slate-700 bg-white border border-slate-300 hover:bg-slate-50 rounded-xl transition-colors whitespace-nowrap"
                    >
                      Re-Stitch Master
                    </button>
                    <a
                      href={longOut.url}
                      download={longOut.filename}
                      className="min-h-[42px] px-4 py-2 text-xs font-semibold text-white bg-[#2563EB] hover:bg-blue-700 rounded-xl transition-colors flex items-center gap-1.5 whitespace-nowrap"
                    >
                      <Download className="w-4 h-4" />
                      Download 16:9 MP4
                    </a>
                  </div>
                </div>
              </div>
            ) : (
              <div className="aspect-video w-full rounded-xl border border-dashed border-slate-300 bg-slate-50/70 flex flex-col items-center justify-center p-6 text-center">
                <Film className="w-8 h-8 text-slate-400 mb-2" />
                <p className="text-sm font-semibold text-slate-900">
                  No 16:9 YouTube master assembled yet
                </p>
                <p className="text-xs text-slate-500 mt-1 max-w-sm">
                  Approve your timeline to generate AI clips, or test the real FFmpeg audio-synced stitcher with a 0-credit storyboard animatic preview.
                </p>
                <div className="mt-4 flex flex-wrap justify-center gap-2">
                  <button
                    type="button"
                    disabled={isAssembling || !project.audio || project.scenes.length === 0}
                    onClick={() => onAssemble('16:9', { allowAnimaticFallback: true })}
                    className="min-h-[44px] px-4 py-2.5 text-xs font-medium text-white bg-[#0F172A] hover:bg-slate-800 disabled:opacity-50 rounded-xl transition-colors"
                  >
                    {isAssembling ? 'Rendering via FFmpeg...' : 'Render 16:9 Synced Animatic (0 Credits)'}
                  </button>
                </div>
              </div>
            )}
          </div>
        </div>

        {/* 9:16 YouTube Shorts Highlight Master (Post-Generation Capable) */}
        <div className="md:col-span-5 bg-white border border-slate-200 rounded-xl overflow-hidden flex flex-col">
          <div className="px-5 py-3.5 border-b border-slate-200 flex items-center justify-between gap-3">
            <div className="flex items-center gap-2">
              <Smartphone className="w-4 h-4 text-[#D97706]" />
              <h2 className="text-sm font-semibold text-slate-900">
                9:16 YouTube Shorts Highlights
              </h2>
            </div>
            <span className="text-xs font-mono tabular-nums text-slate-500">
              {shortDuration}s selected
            </span>
          </div>

          <div className="p-5 flex-1 flex flex-col justify-between gap-4">
            {shortOut ? (
              <div className="space-y-3">
                <div className="w-full max-w-[230px] mx-auto aspect-[9/16] bg-slate-950 rounded-lg overflow-hidden border border-slate-200">
                  <video
                    key={shortOut.url}
                    src={shortOut.url}
                    controls
                    className="w-full h-full object-contain"
                  />
                </div>
                <div className="flex flex-wrap items-center justify-between gap-2 text-xs text-slate-600">
                  <span className="truncate">{shortOut.mode}</span>
                  <a
                    href={shortOut.url}
                    download={shortOut.filename}
                    className="px-3.5 py-2 text-xs font-semibold text-white bg-[#2563EB] hover:bg-blue-700 rounded-lg transition-colors flex items-center gap-1.5 whitespace-nowrap"
                  >
                    <Download className="w-3.5 h-3.5" />
                    Download 9:16 Short
                  </a>
                </div>
              </div>
            ) : (
              <div className="rounded-lg border border-dashed border-slate-300 bg-slate-50/70 p-5 text-center">
                <Scissors className="w-7 h-7 text-[#D97706] mx-auto mb-2" />
                <p className="text-sm font-semibold text-slate-900">
                  Create 9:16 Shorts from Highlights Only
                </p>
                <p className="text-xs text-slate-500 mt-1">
                  You don&apos;t need to render the full song vertically. Pick only the highest-energy chorus scenes below and export a crisp 15–30s YouTube Short.
                </p>
              </div>
            )}

            {/* Post-Generation Shorts Highlight Picker & Action */}
            <div className="pt-3 border-t border-slate-100 space-y-3">
              <div className="flex flex-wrap gap-2">
                {project.scenes.map((sc) => (
                  <button
                    key={sc.id}
                    type="button"
                    onClick={() => onToggleShortScene(sc.id, !sc.includeInShort)}
                    className={`min-h-[38px] px-3 py-1.5 text-xs rounded-xl border transition-colors whitespace-nowrap ${
                      sc.includeInShort
                        ? 'border-[#D97706] bg-amber-50 text-amber-900 font-medium'
                        : 'border-slate-200 bg-white text-slate-600 hover:bg-slate-50'
                    }`}
                  >
                    S{sc.index} ({sc.durationSec}s){sc.isRecommendedShort ? ' ★' : ''}
                  </button>
                ))}
              </div>

              <div className="grid grid-cols-2 gap-1 p-1 bg-slate-100 rounded-xl">
                <button
                  type="button"
                  onClick={() => setPostShortsStrategy('reframe_highlights')}
                  className={`min-h-[38px] px-2.5 py-1.5 text-xs font-medium rounded-lg transition-colors truncate ${
                    postShortsStrategy === 'reframe_highlights'
                      ? 'bg-white text-slate-900 shadow-xs'
                      : 'text-slate-600'
                  }`}
                >
                  Smart Reframe (0 cr)
                </button>
                <button
                  type="button"
                  onClick={() => setPostShortsStrategy('native_highlights')}
                  className={`min-h-[38px] px-2.5 py-1.5 text-xs font-medium rounded-lg transition-colors truncate ${
                    postShortsStrategy === 'native_highlights'
                      ? 'bg-white text-slate-900 shadow-xs'
                      : 'text-slate-600'
                  }`}
                >
                  Native 9:16 ({nativeShortRequiredCredits} cr)
                </button>
              </div>

              {postShortsStrategy === 'reframe_highlights' ? (
                <button
                  type="button"
                  disabled={isAssembling || shortScenes.length === 0 || !project.audio}
                  onClick={() =>
                    onAssemble('9:16', {
                      allowAnimaticFallback: true,
                      shortsModeOverride: 'reframe_highlights',
                    })
                  }
                  className="w-full min-h-[44px] px-4 py-2.5 text-xs font-semibold text-white bg-[#0F172A] hover:bg-slate-800 disabled:opacity-50 rounded-xl transition-colors"
                >
                  {isAssembling
                    ? 'Exporting 9:16 Highlight Short...'
                    : `Export 9:16 Highlight Short (${shortDuration}s · 0 Extra Credits)`}
                </button>
              ) : (
                <div className="space-y-2">
                  {!canAffordNativeShorts && (
                    <div className="p-2.5 rounded-xl bg-red-50 border border-red-200 text-xs text-red-800">
                      Project remaining budget ({projectBudgetRemaining} credits) is less than needed ({nativeShortRequiredCredits} credits). Use Smart Reframe (0 credits) or raise this project&apos;s credit budget.
                    </div>
                  )}
                  <button
                    type="button"
                    disabled={
                      isGenerating ||
                      !canAffordNativeShorts ||
                      shortScenes.length === 0 ||
                      !project.audio
                    }
                    onClick={onGenerateNativeShortsHighlights}
                    className="w-full min-h-[44px] px-4 py-2.5 text-xs font-semibold text-white bg-[#2563EB] hover:bg-blue-700 disabled:opacity-50 rounded-xl transition-colors"
                  >
                    {isGenerating
                      ? 'Generating Native 9:16 Highlight Clips...'
                      : !canAffordNativeShorts
                        ? `Over Project Budget (${projectBudgetRemaining}/${nativeShortRequiredCredits} credits)`
                        : `Generate Native 9:16 AI Highlights (${nativeShortRequiredCredits} credits)`}
                  </button>
                </div>
              )}
            </div>
          </div>
        </div>
      </div>

      {/* Per-Scene Clip Status & One-Click Lip-Sync Re-Roll Table */}
      <div className="bg-white border border-slate-200 rounded-xl overflow-hidden">
        <div className="px-5 py-3.5 border-b border-slate-200 flex flex-wrap items-center justify-between gap-3">
          <div>
            <h2 className="text-sm font-semibold text-slate-900">
              Scene Clips &amp; Performance Take Control
            </h2>
            <p className="text-xs text-slate-500 mt-0.5">
              Watch or download any generated clip, resume remaining pending scenes without re-generating finished ones, or re-roll individual takes.
            </p>
          </div>
          {onResumeRemainingClips && pendingUnique16x9Scenes.length > 0 && project.audio && (
            <button
              type="button"
              disabled={isGenerating || isAssembling}
              onClick={onResumeRemainingClips}
              className="min-h-[40px] px-4 py-2 text-xs font-semibold text-white bg-[#2563EB] hover:bg-blue-700 disabled:opacity-50 rounded-xl inline-flex items-center gap-1.5 transition-colors whitespace-nowrap"
            >
              {isGenerating ? (
                <Loader2 className="w-3.5 h-3.5 animate-spin" />
              ) : (
                <Play className="w-3.5 h-3.5" />
              )}
              {isGenerating
                ? 'Generating Remaining Clips...'
                : `Resume ${pendingUnique16x9Scenes.length} Remaining Clip${pendingUnique16x9Scenes.length === 1 ? '' : 's'} (${remaining16x9Credits} cr)`}
            </button>
          )}
        </div>

        {/* Tablet Portrait / Mobile Stacked Touch Cards (< lg) */}
        <div className="lg:hidden divide-y divide-slate-100">
          {project.scenes.map((sc) => {
            const singer = sc.singingCharacterId ? charMap.get(sc.singingCharacterId) : null;
            const isBusy = generatingSceneId === sc.id;
            const sceneCost = Math.max(3, Math.round(sc.durationSec)) * perSecRate;
            const canAffordScene =
              projectBudgetRemaining === null || projectBudgetRemaining >= sceneCost;
            return (
              <div key={`card_${sc.id}`} className="p-4 space-y-2.5">
                <div className="flex items-start justify-between gap-3">
                  <div className="min-w-0">
                    <div className="text-sm font-semibold text-slate-900">
                      S{sc.index} · {sc.title}
                      {sc.extendPreviousScene && sc.index > 1 && (
                        <span className="ml-2 text-xs font-normal text-[#2563EB]">
                          · Extends S{sc.index - 1}
                        </span>
                      )}
                    </div>
                    <div className="text-xs font-mono tabular-nums text-slate-500 mt-0.5">
                      {formatTimecode(sc.startSec)}–{formatTimecode(sc.endSec)} ({sc.durationSec}s) ·{' '}
                      {sc.includeInShort
                        ? sc.clip9x16Url
                          ? 'Native 9:16 Ready'
                          : '9:16 Smart Reframe'
                        : '16:9 Only'}
                    </div>
                  </div>
                  <div className="text-xs shrink-0">
                    {isBusy ? (
                      <span className="inline-flex items-center gap-1.5 text-[#2563EB] font-medium">
                        <Loader2 className="w-3.5 h-3.5 animate-spin" />
                        Generating
                      </span>
                    ) : sc.reuseSourceSceneId ? (
                      <span className="text-emerald-700 font-medium">Reused (0 cr)</span>
                    ) : sc.status16x9 === 'ready' ? (
                      <span className="inline-flex items-center gap-1 text-emerald-700 font-medium">
                        <CheckCircle2 className="w-3.5 h-3.5" />
                        Ready
                      </span>
                    ) : sc.status16x9 === 'error' ? (
                      <span className="inline-flex items-center gap-1 text-red-600 font-medium">
                        <AlertCircle className="w-3.5 h-3.5" />
                        Failed
                      </span>
                    ) : (
                      <span className="text-slate-500">Pending</span>
                    )}
                  </div>
                </div>

                {sc.lyrics && (
                  <p className="text-xs text-slate-700 line-clamp-2">{sc.lyrics}</p>
                )}

                {sc.status16x9 === 'error' && sc.errorMessage && (
                  <p className="text-[11px] text-red-700 bg-red-50 border border-red-200 rounded-lg px-2.5 py-1.5 leading-snug">
                    {sc.errorMessage}
                  </p>
                )}

                {sc.clip16x9Url && previewSceneId === sc.id && (
                  <div className="aspect-video w-full bg-slate-950 rounded-lg overflow-hidden border border-slate-200">
                    <video
                      key={sc.clip16x9Url}
                      src={sc.clip16x9Url}
                      controls
                      playsInline
                      className="w-full h-full object-contain"
                    />
                  </div>
                )}

                <div className="flex flex-wrap items-center justify-between gap-2 pt-1">
                  <span className="text-xs text-slate-500">
                    {singer
                      ? `On-screen singer: ${singer.name}`
                      : sc.lipSyncIntensity === 'reaction_only'
                        ? 'Instrumental'
                        : 'Off-screen singer · Characters act & respond'}{' '}
                    · {sc.characterIds.length} character(s)
                  </span>
                  <div className="flex flex-wrap items-center gap-2">
                    {sc.clip16x9Url && (
                      <>
                        <button
                          type="button"
                          onClick={() =>
                            setPreviewSceneId((prev) => (prev === sc.id ? null : sc.id))
                          }
                          className="min-h-[40px] px-3 py-2 text-xs font-medium text-[#2563EB] bg-blue-50 border border-blue-200 hover:bg-blue-100 rounded-xl inline-flex items-center gap-1.5 transition-colors"
                        >
                          <Play className="w-3.5 h-3.5" />
                          {previewSceneId === sc.id ? 'Hide Clip' : 'Watch Clip'}
                        </button>
                        <a
                          href={sc.clip16x9Url}
                          download={`scene_${sc.index}_16x9.mp4`}
                          className="min-h-[40px] px-3 py-2 text-xs font-medium text-slate-700 bg-white border border-slate-300 hover:bg-slate-50 rounded-xl inline-flex items-center gap-1.5 transition-colors"
                        >
                          <Download className="w-3.5 h-3.5" />
                          MP4
                        </a>
                      </>
                    )}
                    {!sc.reuseSourceSceneId && (
                      <button
                        type="button"
                        disabled={isGenerating || isBusy || !canAffordScene}
                        onClick={() => onRegenerateScene(sc, '16:9')}
                        className="min-h-[40px] px-3.5 py-2 text-xs font-medium text-slate-700 bg-white border border-slate-300 hover:bg-slate-50 disabled:opacity-50 rounded-xl inline-flex items-center gap-1.5 transition-colors"
                      >
                        <RefreshCw className="w-3.5 h-3.5" />
                        {sc.clip16x9Url
                          ? `Re-Roll (${sceneCost} credits)`
                          : `Generate (${sceneCost} credits)`}
                      </button>
                    )}
                  </div>
                </div>
              </div>
            );
          })}
        </div>

        {/* Tablet Landscape & Desktop Full Table (>= lg) */}
        <div className="hidden lg:block overflow-x-auto">
          <table className="w-full text-left border-collapse">
            <thead>
              <tr className="border-b border-slate-200 bg-slate-50/70 text-[11px] font-semibold text-slate-500">
                <th className="py-2.5 px-4">Scene</th>
                <th className="py-2.5 px-4">Timecode</th>
                <th className="py-2.5 px-4">Lyrics &amp; Performance</th>
                <th className="py-2.5 px-4">16:9 Status</th>
                <th className="py-2.5 px-4">9:16 Short</th>
                <th className="py-2.5 px-4 text-right">Take Control</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-100 text-xs">
              {project.scenes.map((sc) => {
                const singer = sc.singingCharacterId ? charMap.get(sc.singingCharacterId) : null;
                const isBusy = generatingSceneId === sc.id;
                const sceneCost = Math.max(3, Math.round(sc.durationSec)) * perSecRate;
                const canAffordScene =
                  projectBudgetRemaining === null || projectBudgetRemaining >= sceneCost;
                const showPreview = Boolean(sc.clip16x9Url && previewSceneId === sc.id);
                return (
                  <React.Fragment key={sc.id}>
                    <tr className="hover:bg-slate-50/60">
                      <td className="py-3 px-4 font-medium text-slate-900 whitespace-nowrap">
                        <span>S{sc.index} · {sc.title}</span>
                        {sc.extendPreviousScene && sc.index > 1 && (
                          <span className="ml-2 text-[11px] font-normal text-[#2563EB]">
                            · Extends S{sc.index - 1}
                          </span>
                        )}
                      </td>
                      <td className="py-3 px-4 font-mono tabular-nums text-slate-500 whitespace-nowrap">
                        {formatTimecode(sc.startSec)}–{formatTimecode(sc.endSec)} ({sc.durationSec}s)
                      </td>
                      <td className="py-3 px-4 max-w-sm">
                        <div className="text-slate-800 truncate">{sc.lyrics}</div>
                        <div className="text-[11px] text-slate-500 mt-0.5">
                          {singer
                            ? `On-screen singer: ${singer.name}`
                            : sc.lipSyncIntensity === 'reaction_only'
                              ? 'Instrumental'
                              : 'Off-screen singer · Characters act & respond'}{' '}
                          · {sc.characterIds.length} character(s)
                        </div>
                      </td>
                      <td className="py-3 px-4 whitespace-nowrap">
                        {isBusy ? (
                          <span className="inline-flex items-center gap-1.5 text-[#2563EB] font-medium">
                            <Loader2 className="w-3.5 h-3.5 animate-spin" />
                            Generating
                          </span>
                        ) : sc.reuseSourceSceneId ? (
                          <span className="text-emerald-700 font-medium">
                            Reuses {sc.reuseSourceSceneId.replace('scene_', 'Scene ')} (0 credits)
                          </span>
                        ) : sc.status16x9 === 'ready' || sc.clip16x9Url ? (
                          <span className="inline-flex items-center gap-1 text-emerald-700 font-medium">
                            <CheckCircle2 className="w-3.5 h-3.5" />
                            Ready
                          </span>
                        ) : sc.status16x9 === 'error' ? (
                          <div className="space-y-0.5 max-w-[220px]">
                            <span className="inline-flex items-center gap-1 text-red-600 font-medium">
                              <AlertCircle className="w-3.5 h-3.5 shrink-0" />
                              Failed
                            </span>
                            {sc.errorMessage && (
                              <p
                                className="text-[10px] text-red-600/90 whitespace-normal leading-tight line-clamp-2"
                                title={sc.errorMessage}
                              >
                                {sc.errorMessage}
                              </p>
                            )}
                          </div>
                        ) : (
                          <span className="text-slate-500">Pending</span>
                        )}
                      </td>
                      <td className="py-3 px-4 whitespace-nowrap text-slate-600">
                        {sc.includeInShort
                          ? sc.clip9x16Url
                            ? 'Native 9:16 Ready'
                            : 'Included (Smart Reframe)'
                          : 'Skipped'}
                      </td>
                      <td className="py-3 px-4 text-right whitespace-nowrap">
                        <div className="inline-flex items-center justify-end gap-1.5">
                          {sc.clip16x9Url && (
                            <>
                              <button
                                type="button"
                                onClick={() =>
                                  setPreviewSceneId((prev) => (prev === sc.id ? null : sc.id))
                                }
                                className="min-h-[38px] px-2.5 py-1.5 text-xs font-medium text-[#2563EB] bg-blue-50 border border-blue-200 hover:bg-blue-100 rounded-lg inline-flex items-center gap-1 transition-colors"
                              >
                                <Play className="w-3.5 h-3.5" />
                                {showPreview ? 'Hide' : 'Watch'}
                              </button>
                              <a
                                href={sc.clip16x9Url}
                                download={`scene_${sc.index}_16x9.mp4`}
                                className="min-h-[38px] px-2.5 py-1.5 text-xs font-medium text-slate-700 bg-white border border-slate-300 hover:bg-slate-50 rounded-lg inline-flex items-center gap-1 transition-colors"
                              >
                                <Download className="w-3.5 h-3.5" />
                                MP4
                              </a>
                            </>
                          )}
                          {!sc.reuseSourceSceneId && (
                            <button
                              type="button"
                              disabled={isGenerating || isBusy || !canAffordScene}
                              onClick={() => onRegenerateScene(sc, '16:9')}
                              title={
                                canAffordScene
                                  ? `Generate clip (${sceneCost} credits)`
                                  : `Exceeds project credit budget: requires ${sceneCost} credits, remaining ${projectBudgetRemaining} credits`
                              }
                              className="min-h-[38px] px-3 py-1.5 text-xs font-medium text-slate-700 bg-white border border-slate-300 hover:bg-slate-50 disabled:opacity-50 rounded-lg inline-flex items-center gap-1.5 transition-colors"
                            >
                              <RefreshCw className="w-3.5 h-3.5" />
                              {sc.clip16x9Url
                                ? `Re-Roll (${sceneCost} credits)`
                                : `Generate (${sceneCost} credits)`}
                            </button>
                          )}
                        </div>
                      </td>
                    </tr>
                    {showPreview && sc.clip16x9Url && (
                      <tr className="bg-slate-50/70">
                        <td colSpan={6} className="px-4 py-3">
                          <div className="max-w-lg aspect-video bg-slate-950 rounded-lg overflow-hidden border border-slate-200">
                            <video
                              key={sc.clip16x9Url}
                              src={sc.clip16x9Url}
                              controls
                              playsInline
                              className="w-full h-full object-contain"
                            />
                          </div>
                        </td>
                      </tr>
                    )}
                  </React.Fragment>
                );
              })}
            </tbody>
          </table>
        </div>
      </div>
    </div>
  );
};
