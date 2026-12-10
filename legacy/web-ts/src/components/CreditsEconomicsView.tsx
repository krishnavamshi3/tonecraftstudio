import React, { useEffect, useMemo, useState } from 'react';
import {
  Calculator,
  Check,
  Coins,
  Layers,
  SlidersHorizontal,
  TrendingDown,
  Wallet,
} from 'lucide-react';
import type { CreditLedgerEntry, OutputDeliverables, ShortsMode, VideoResolution } from '../types';
import { CREDIT_RATES } from '../lib/credits';
import { getVideoCreditsPerSec, getVideoModelProfile } from '../lib/models';

interface CreditsEconomicsViewProps {
  ledger: CreditLedgerEntry[];
  activeProjectTitle: string;
  projectCreditBudget: number | null;
  projectSpentCredits: number;
  estimatedProjectCredits: number;
  activeDeliverables: OutputDeliverables;
  onUpdateProjectCreditBudget: (nextBudget: number | null) => void;
  onApplyLowCostPreset: () => void;
}

export const CreditsEconomicsView: React.FC<CreditsEconomicsViewProps> = ({
  ledger,
  activeProjectTitle,
  projectCreditBudget,
  projectSpentCredits,
  estimatedProjectCredits,
  activeDeliverables,
  onUpdateProjectCreditBudget,
  onApplyLowCostPreset,
}) => {
  // Interactive pre-planning calculator
  const [songLengthSec, setSongLengthSec] = useState(60);
  const [chorusRepeatPct, setChorusRepeatPct] = useState(30);
  const [resolution, setResolution] = useState<VideoResolution>('720p');
  const [shortsMode, setShortsMode] = useState<ShortsMode>('reframe_highlights');
  const [shortHighlightSec, setShortHighlightSec] = useState(20);
  const [newChars, setNewChars] = useState(0);
  const [budgetInput, setBudgetInput] = useState(String(projectCreditBudget ?? 0));

  useEffect(() => {
    setBudgetInput(String(projectCreditBudget ?? 0));
  }, [projectCreditBudget]);

  const calc = useMemo(() => {
    const uniqueSec = Math.max(8, Math.round(songLengthSec * (1 - chorusRepeatPct / 100)));
    const rate = getVideoCreditsPerSec(resolution);
    const analysis = CREDIT_RATES.audioAnalysisAndPlan;
    const chars = newChars * CREDIT_RATES.characterGenFast;
    const video16 = uniqueSec * rate;
    const video9 =
      shortsMode === 'reframe_highlights'
        ? 0
        : shortsMode === 'native_highlights'
          ? Math.min(shortHighlightSec, songLengthSec) * rate
          : uniqueSec * rate;

    const total = analysis + chars + video16 + video9;
    const naive =
      analysis +
      songLengthSec * CREDIT_RATES.videoPerSec1080p * 2 +
      newChars * CREDIT_RATES.characterGenPro;
    const saved = Math.max(0, naive - total);

    return {
      uniqueSec,
      analysis,
      chars,
      video16,
      video9,
      total,
      naive,
      saved,
      savedPct: naive > 0 ? Math.round((saved / naive) * 100) : 0,
    };
  }, [songLengthSec, chorusRepeatPct, resolution, shortsMode, shortHighlightSec, newChars]);

  const totalSpentCredits = ledger.reduce((sum, item) => sum + item.credits, 0);
  const hasBudgetCap = projectCreditBudget !== null && projectCreditBudget > 0;
  const projectBudgetRemaining = hasBudgetCap
    ? Math.max(0, projectCreditBudget - projectSpentCredits)
    : null;
  const exceedsProjectBudget =
    projectBudgetRemaining !== null && estimatedProjectCredits > projectBudgetRemaining;

  const isAlreadyOptimized =
    activeDeliverables.resolution === '720p' &&
    activeDeliverables.upscaleTo1080pWithFfmpeg &&
    activeDeliverables.enableChorusReuse &&
    activeDeliverables.shortsMode === 'reframe_highlights';

  const handleApplyBudget = (e: React.FormEvent) => {
    e.preventDefault();
    const parsed = Math.max(0, Math.round(Number(budgetInput) || 0));
    onUpdateProjectCreditBudget(parsed === 0 ? null : parsed);
    setBudgetInput(String(parsed));
  };

  return (
    <div className="space-y-8">
      <div className="flex flex-wrap items-end justify-between gap-4 border-b border-slate-200 pb-5">
        <div>
          <h1 className="text-2xl font-semibold text-slate-900 tracking-tight">
            Project Budget &amp; Credit Cost Control
          </h1>
          <p className="text-sm text-slate-600 mt-1 max-w-2xl">
            Set a per-project credit cap for <span className="font-medium text-slate-800">{activeProjectTitle}</span>,
            estimate production spend before generating, and review your logged AI usage history.
          </p>
        </div>

        <button
          type="button"
          onClick={onApplyLowCostPreset}
          className="min-h-[44px] px-4 py-2 text-xs font-semibold text-white bg-[#2563EB] hover:bg-blue-700 rounded-xl transition-colors flex items-center gap-1.5 whitespace-nowrap shrink-0"
        >
          {isAlreadyOptimized ? (
            <Check className="w-4 h-4" />
          ) : (
            <TrendingDown className="w-4 h-4" />
          )}
          {isAlreadyOptimized ? 'Lowest-Cost Preset Active' : 'Apply Lowest-Cost Preset to Project'}
        </button>
      </div>

      {/* Top KPI Row: 2x2 on 11"/13" portrait & 11" landscape, 4-across on 13" landscape & desktop */}
      <div className="grid grid-cols-1 sm:grid-cols-2 xl:grid-cols-4 gap-4">
        <div
          className={`bg-white border rounded-xl p-4 ${
            exceedsProjectBudget ? 'border-red-300 bg-red-50/30' : 'border-slate-200'
          }`}
        >
          <div className="text-xs text-slate-500">Project Credit Budget</div>
          <div
            className={`text-2xl font-semibold font-mono tabular-nums mt-1 ${
              exceedsProjectBudget ? 'text-red-600' : 'text-emerald-700'
            }`}
          >
            {hasBudgetCap ? `${projectCreditBudget} credits` : 'No Cap'}
          </div>
          <div className="text-xs text-slate-500 mt-0.5 font-mono tabular-nums">
            {exceedsProjectBudget
              ? `Est. ${estimatedProjectCredits} credits exceeds remaining (${projectBudgetRemaining})`
              : hasBudgetCap
                ? `${projectBudgetRemaining} credits remaining in project`
                : 'Set a limit below to guard spend'}
          </div>
        </div>
        <div className="bg-white border border-slate-200 rounded-xl p-4">
          <div className="text-xs text-slate-500">Active Project Estimate</div>
          <div className="text-2xl font-semibold text-slate-900 font-mono tabular-nums mt-1">
            {estimatedProjectCredits} credits
          </div>
          <div className="text-xs text-slate-500 mt-0.5 font-mono tabular-nums">
            {projectSpentCredits} credits already logged on project
          </div>
        </div>
        <div className="bg-white border border-slate-200 rounded-xl p-4">
          <div className="text-xs text-slate-500">
            Active Video Model ({activeDeliverables.resolution.toUpperCase()})
          </div>
          <div className="text-2xl font-semibold text-slate-900 font-mono tabular-nums mt-1">
            {getVideoCreditsPerSec(activeDeliverables.resolution)} credits/sec
          </div>
          <div className="text-xs text-slate-500 mt-0.5 truncate">
            {getVideoModelProfile(activeDeliverables.resolution, activeDeliverables.videoModel).modelId} ·{' '}
            {getVideoModelProfile(activeDeliverables.resolution, activeDeliverables.videoModel).tierLabel}
          </div>
        </div>
        <div className="bg-white border border-slate-200 rounded-xl p-4">
          <div className="text-xs text-slate-500">Total Logged Across Studio</div>
          <div className="text-2xl font-semibold text-slate-900 font-mono tabular-nums mt-1">
            {totalSpentCredits} credits
          </div>
          <div className="text-xs text-slate-500 mt-0.5">
            Across {ledger.length} completed job{ledger.length === 1 ? '' : 's'}
          </div>
        </div>
      </div>

      {/* Per-Project Credit Budget Limit Control */}
      <div className="bg-white border border-slate-200 rounded-xl p-5 flex flex-wrap items-center justify-between gap-4">
        <div className="space-y-1.5 max-w-xl">
          <div className="flex items-center gap-2 text-sm font-semibold text-slate-900">
            <Wallet className="w-4 h-4 text-[#2563EB]" />
            Per-Project Credit Budget Limit ({activeProjectTitle})
          </div>
          <p className="text-xs text-slate-600 leading-relaxed">
            Set the maximum credits this project is allowed to spend (saved directly on this
            project in Firestore). ToneCraft automatically stops AI generation if estimated spend
            exceeds the project limit. Set to <span className="font-mono">0</span> for no cap.
          </p>
        </div>

        <form onSubmit={handleApplyBudget} className="flex flex-wrap items-center gap-2.5">
          <input
            type="number"
            min={0}
            max={1000000}
            value={budgetInput}
            onChange={(e) => setBudgetInput(e.target.value)}
            className="w-28 min-h-[44px] px-3 py-2 text-base lg:text-xs font-mono tabular-nums bg-white border border-slate-300 rounded-xl focus:outline-none focus:border-[#2563EB]"
            aria-label="Project credit budget limit"
          />
          <button
            type="submit"
            className="min-h-[44px] px-4 py-2 text-xs font-semibold text-white bg-[#0F172A] hover:bg-slate-800 rounded-xl transition-colors whitespace-nowrap"
          >
            Save Project Limit
          </button>
          <button
            type="button"
            onClick={() => {
              onUpdateProjectCreditBudget(null);
              setBudgetInput('0');
            }}
            className="min-h-[44px] px-3.5 py-2 text-xs font-medium text-slate-700 bg-slate-100 hover:bg-slate-200 rounded-xl transition-colors whitespace-nowrap"
          >
            Remove Cap
          </button>
        </form>
      </div>

      {/* Interactive Pre-Project Calculator + Cost Simplicity Playbook */}
      <div className="grid grid-cols-1 lg:grid-cols-12 gap-6 items-start">
        {/* Interactive Calculator */}
        <div className="lg:col-span-6 bg-white border border-slate-200 rounded-xl p-5 space-y-5">
          <div className="flex items-center gap-2">
            <Calculator className="w-4 h-4 text-[#2563EB]" />
            <h2 className="text-base font-semibold text-slate-900">
              Pre-Production Video Cost Simulator
            </h2>
          </div>

          <div className="space-y-4">
            <div>
              <div className="flex justify-between text-xs mb-1">
                <span className="font-medium text-slate-700">Nursery Rhyme Duration</span>
                <span className="font-mono tabular-nums font-semibold text-slate-900">
                  {songLengthSec}s ({Math.floor(songLengthSec / 60)}m {songLengthSec % 60}s)
                </span>
              </div>
              <input
                type="range"
                min={20}
                max={180}
                step={5}
                value={songLengthSec}
                onChange={(e) => setSongLengthSec(Number(e.target.value))}
                className="w-full accent-[#2563EB]"
              />
            </div>

            <div>
              <div className="flex justify-between text-xs mb-1">
                <span className="font-medium text-slate-700">Repeated Chorus Clip Reuse</span>
                <span className="font-mono tabular-nums font-semibold text-slate-900">
                  {chorusRepeatPct}% reused ({calc.uniqueSec}s unique rendered)
                </span>
              </div>
              <input
                type="range"
                min={0}
                max={50}
                step={5}
                value={chorusRepeatPct}
                onChange={(e) => setChorusRepeatPct(Number(e.target.value))}
                className="w-full accent-[#2563EB]"
              />
            </div>

            <div className="grid grid-cols-1 sm:grid-cols-2 gap-3.5">
              <div>
                <label className="block text-xs font-medium text-slate-700 mb-1">
                  AI Video Resolution
                </label>
                <select
                  value={resolution}
                  onChange={(e) => setResolution(e.target.value as VideoResolution)}
                  className="w-full min-h-[44px] px-3 py-2 text-base lg:text-xs bg-white border border-slate-300 rounded-xl"
                >
                  <option value="360p">Draft 360p Preview (2 credits/sec)</option>
                  <option value="720p">720p + FFmpeg 1080p Upscale (4 credits/sec)</option>
                  <option value="1080p">Native 1080p AI Render (7 credits/sec)</option>
                  <option value="4k">Cinema 4K Ultra-HD (12 credits/sec)</option>
                </select>
              </div>
              <div>
                <label className="block text-xs font-medium text-slate-700 mb-1">
                  9:16 Shorts Strategy
                </label>
                <select
                  value={shortsMode}
                  onChange={(e) => setShortsMode(e.target.value as ShortsMode)}
                  className="w-full min-h-[44px] px-3 py-2 text-base lg:text-xs bg-white border border-slate-300 rounded-xl"
                >
                  <option value="reframe_highlights">Smart Highlight Reframe (0 credits)</option>
                  <option value="native_highlights">
                    Native 9:16 Highlights ({shortHighlightSec}s)
                  </option>
                  <option value="native_full">Native 9:16 Full Song</option>
                </select>
              </div>
            </div>

            {shortsMode === 'native_highlights' && (
              <div>
                <div className="flex justify-between text-xs mb-1">
                  <span className="font-medium text-slate-700">Shorts Highlight Length</span>
                  <span className="font-mono tabular-nums font-semibold text-slate-900">
                    {shortHighlightSec}s
                  </span>
                </div>
                <input
                  type="range"
                  min={10}
                  max={45}
                  step={5}
                  value={shortHighlightSec}
                  onChange={(e) => setShortHighlightSec(Number(e.target.value))}
                  className="w-full accent-[#D97706]"
                />
              </div>
            )}

            <div>
              <div className="flex justify-between text-xs mb-1">
                <span className="font-medium text-slate-700">
                  New AI Characters to Design (0 if reusing Uploaded / Vault)
                </span>
                <span className="font-mono tabular-nums font-semibold text-slate-900">
                  {newChars} new
                </span>
              </div>
              <input
                type="range"
                min={0}
                max={5}
                step={1}
                value={newChars}
                onChange={(e) => setNewChars(Number(e.target.value))}
                className="w-full accent-[#2563EB]"
              />
            </div>
          </div>

          {/* Result Box */}
          <div className="p-4 rounded-xl bg-slate-50 border border-slate-200 flex items-center justify-between gap-4">
            <div>
              <div className="text-xs font-medium text-slate-500">Estimated Credits Per Video</div>
              <div className="text-2xl font-bold text-slate-900 font-mono tabular-nums mt-0.5">
                {calc.total} credits
              </div>
              <div className="text-xs text-emerald-700 mt-1">
                Saving {calc.savedPct}% ({calc.saved} credits) vs unoptimized workflow
              </div>
            </div>
            <Coins className="w-8 h-8 text-slate-300 shrink-0" />
          </div>
        </div>

        {/* 5 Simple Ways to Keep Costs Low */}
        <div className="lg:col-span-6 bg-white border border-slate-200 rounded-xl p-5 space-y-4">
          <div className="flex items-center gap-2">
            <SlidersHorizontal className="w-4 h-4 text-emerald-600" />
            <h2 className="text-base font-semibold text-slate-900">
              Best Way to Keep Studio Costs Simple &amp; Predictable
            </h2>
          </div>

          <ol className="space-y-3.5 text-xs text-slate-600 leading-relaxed">
            <li className="pb-3 border-b border-slate-100">
              <div className="font-semibold text-slate-900">
                01. Lock Your Cast Once in the Global Character Vault (0 Credits Forever)
              </div>
              <p className="mt-0.5">
                Upload recurring characters once in the Global Vault, or create project-only
                characters for one-off stories without paying to regenerate sheets.
              </p>
            </li>
            <li className="pb-3 border-b border-slate-100">
              <div className="font-semibold text-slate-900">
                02. Generate at 720p &amp; Upscale to 1080p HD via FFmpeg (Saves 43%)
              </div>
              <p className="mt-0.5">
                AI video generation costs 4 credits/sec at 720p vs 7 credits/sec at 1080p. Stylized
                animation upscales crisply to 1920x1080 in FFmpeg for 0 credits.
              </p>
            </li>
            <li className="pb-3 border-b border-slate-100">
              <div className="font-semibold text-slate-900">
                03. Smart-Reframe Only 15–25s Highlight Segments for 9:16 Shorts (Saves 50%+)
              </div>
              <p className="mt-0.5">
                Extract the catchiest chorus hook and crop it to 9:16 in FFmpeg for 0 extra credits,
                or use Native 9:16 strictly on those highlight scenes.
              </p>
            </li>
            <li className="pb-3 border-b border-slate-100">
              <div className="font-semibold text-slate-900">
                04. Enable Repeated Chorus Clip Reuse (Saves 25%–40% on Nursery Rhymes)
              </div>
              <p className="mt-0.5">
                Link identical chorus timestamps in the Review Gate to reuse the first generated
                chorus clip automatically at 0 credits.
              </p>
            </li>
            <li>
              <div className="font-semibold text-slate-900">
                05. Set a Project Credit Cap &amp; Preview with 0-Credit Animatics First
              </div>
              <p className="mt-0.5">
                Always verify the timeline, lyrics, and cast with the 0-credit Synced Animatic
                preview before approving AI generation.
              </p>
            </li>
          </ol>
        </div>
      </div>

      {/* Actual Usage Ledger */}
      <div className="bg-white border border-slate-200 rounded-xl overflow-hidden">
        <div className="px-5 py-3.5 border-b border-slate-200 flex items-center justify-between">
          <div className="flex items-center gap-2">
            <Layers className="w-4 h-4 text-slate-500" />
            <h2 className="text-sm font-semibold text-slate-900">Credit Usage History</h2>
          </div>
          <span className="text-xs font-mono tabular-nums text-slate-500">
            {totalSpentCredits} credits logged
          </span>
        </div>

        {ledger.length === 0 ? (
          <div className="p-8 text-center text-xs text-slate-500">
            No live AI credits spent yet. Audio uploads, character saves, local timeline planning,
            and FFmpeg animatic previews cost 0 credits.
          </div>
        ) : (
          <div className="overflow-x-auto">
            <table className="w-full text-left border-collapse text-xs">
              <thead>
                <tr className="border-b border-slate-200 bg-slate-50/70 text-[11px] font-semibold text-slate-500">
                  <th className="py-2.5 px-4">Project</th>
                  <th className="py-2.5 px-4">Action</th>
                  <th className="py-2.5 px-4">Model</th>
                  <th className="py-2.5 px-4 text-right">Credits Used</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100">
                {ledger.map((item) => (
                  <tr key={item.id}>
                    <td className="py-2.5 px-4 font-medium text-slate-900">{item.projectTitle}</td>
                    <td className="py-2.5 px-4 text-slate-700">{item.action}</td>
                    <td className="py-2.5 px-4 font-mono text-[11px] text-slate-500">
                      {item.model}
                    </td>
                    <td className="py-2.5 px-4 text-right font-mono tabular-nums font-semibold text-slate-900">
                      {item.credits} credits
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>
    </div>
  );
};
