import React from 'react';
import {
  Bot,
  Check,
  Cpu,
  Film,
  Image as ImageIcon,
  Layers,
  Search,
  Sparkles,
} from 'lucide-react';
import type {
  AgentModelId,
  ImageModelId,
  ImageResolution,
  VideoModelId,
  VideoResolution,
} from '../types';
import {
  AGENT_MODELS,
  DEFAULT_AGENT_MODEL,
  DEFAULT_DRAFT_IMAGE_MODEL,
  getAgentModelOption,
  getImageModelCredits,
  getImageModelOption,
  getVideoModelProfile,
  IMAGE_MODELS,
  VIDEO_MODEL_PROFILES,
} from '../lib/models';

interface ModelSelectionViewProps {
  selectedAgentModel?: AgentModelId;
  selectedDraftImageModel?: ImageModelId;
  selectedImageModel: ImageModelId;
  selectedImageSize: ImageResolution;
  selectedVideoModel: VideoModelId;
  selectedVideoResolution: VideoResolution;
  scopeLabel?: string;
  onSelectAgentModel?: (model: AgentModelId) => void;
  onSelectDraftImageModel?: (model: ImageModelId) => void;
  onSelectImageModel: (model: ImageModelId, size?: ImageResolution) => void;
  onSelectImageSize: (size: ImageResolution) => void;
  onSelectVideoProfile: (model: VideoModelId, resolution: VideoResolution) => void;
}

export const ModelSelectionView: React.FC<ModelSelectionViewProps> = ({
  selectedAgentModel = DEFAULT_AGENT_MODEL,
  selectedDraftImageModel = DEFAULT_DRAFT_IMAGE_MODEL,
  selectedImageModel,
  selectedImageSize,
  selectedVideoModel,
  selectedVideoResolution,
  scopeLabel,
  onSelectAgentModel,
  onSelectDraftImageModel,
  onSelectImageModel,
  onSelectImageSize,
  onSelectVideoProfile,
}) => {
  const activeAgentModel = getAgentModelOption(selectedAgentModel);
  const activeDraftImageModel = getImageModelOption(selectedDraftImageModel);
  const activeImageModel = getImageModelOption(selectedImageModel);
  const activeImageSize: ImageResolution = activeImageModel.resolutions.includes(selectedImageSize)
    ? selectedImageSize
    : activeImageModel.defaultResolution;
  const activeImageCredits = getImageModelCredits(activeImageModel.id, activeImageSize);
  const activeVideoProfile = getVideoModelProfile(selectedVideoResolution, selectedVideoModel);

  return (
    <div className="space-y-8">
      {/* Header */}
      <div className="flex flex-wrap items-end justify-between gap-4 border-b border-slate-200 pb-5">
        <div>
          <h1 className="text-2xl font-semibold text-slate-900 tracking-tight">
            AI Generation Models &amp; Capabilities
          </h1>
          <p className="text-sm text-slate-600 mt-1 max-w-2xl">
            Compare supported Gemini image and video generation models, inspect their resolutions,
            reference limits, and creative capabilities, and choose which models power{' '}
            {scopeLabel ? (
              <span className="font-medium text-slate-800">{scopeLabel}</span>
            ) : (
              'your ToneCraft productions'
            )}
            .
          </p>
        </div>

        <div className="text-xs text-slate-500 font-mono tabular-nums">
          {AGENT_MODELS.length} agent LLMs · {IMAGE_MODELS.length} image models ·{' '}
          {VIDEO_MODEL_PROFILES.length} video profiles
        </div>
      </div>

      {/* Active Selection Summary Strip */}
      <div className="grid grid-cols-1 md:grid-cols-3 gap-4">
        <div className="bg-white border border-slate-200 rounded-xl p-4 flex items-start justify-between gap-4">
          <div className="flex items-start gap-3 min-w-0">
            <div className="w-10 h-10 rounded-xl bg-slate-900 text-white flex items-center justify-center shrink-0">
              <Bot className="w-5 h-5" />
            </div>
            <div className="min-w-0">
              <div className="text-[11px] font-semibold uppercase tracking-wider text-slate-500">
                Director Agent LLM
              </div>
              <div className="text-sm font-semibold text-slate-900 mt-0.5 truncate">
                {activeAgentModel.name}
              </div>
              <div className="text-xs font-mono text-slate-500 mt-0.5 truncate">
                {activeAgentModel.id}
              </div>
            </div>
          </div>
          <div className="text-right font-mono tabular-nums shrink-0">
            <div className="text-sm font-bold text-slate-900">
              {activeAgentModel.creditsPerBatch} cr
            </div>
            <div className="text-[11px] text-slate-500">
              {activeAgentModel.creditsPerScene} cr / scene
            </div>
          </div>
        </div>

        <div className="bg-white border border-slate-200 rounded-xl p-4 flex items-start justify-between gap-4">
          <div className="flex items-start gap-3 min-w-0">
            <div className="w-10 h-10 rounded-xl bg-blue-50 border border-blue-200/80 text-[#2563EB] flex items-center justify-center shrink-0">
              <ImageIcon className="w-5 h-5" />
            </div>
            <div className="min-w-0">
              <div className="text-[11px] font-semibold uppercase tracking-wider text-slate-500">
                Starting Frames (Draft / Final)
              </div>
              <div className="text-sm font-semibold text-slate-900 mt-0.5 truncate">
                {activeImageModel.name} · {activeImageSize}
              </div>
              <div className="text-xs font-mono text-slate-500 mt-0.5 truncate">
                Draft: {activeDraftImageModel.name} ({activeDraftImageModel.draftCredits} cr)
              </div>
            </div>
          </div>
          <div className="text-right font-mono tabular-nums shrink-0">
            <div className="text-sm font-bold text-slate-900">{activeImageCredits} cr</div>
            <div className="text-[11px] text-slate-500">final frame</div>
          </div>
        </div>

        <div className="bg-white border border-slate-200 rounded-xl p-4 flex items-start justify-between gap-4">
          <div className="flex items-start gap-3 min-w-0">
            <div className="w-10 h-10 rounded-xl bg-slate-900 text-white flex items-center justify-center shrink-0">
              <Film className="w-5 h-5" />
            </div>
            <div className="min-w-0">
              <div className="text-[11px] font-semibold uppercase tracking-wider text-slate-500">
                Active Video Engine
              </div>
              <div className="text-sm font-semibold text-slate-900 mt-0.5 truncate">
                {activeVideoProfile.name}
              </div>
              <div className="text-xs font-mono text-slate-500 mt-0.5 truncate">
                {activeVideoProfile.modelId} · {activeVideoProfile.resolution}
              </div>
            </div>
          </div>
          <div className="text-right font-mono tabular-nums shrink-0">
            <div className="text-sm font-bold text-slate-900">
              {activeVideoProfile.creditsPerSec} cr/sec
            </div>
            <div className="text-[11px] text-slate-500">extension ready</div>
          </div>
        </div>
      </div>

      {/* SECTION 0: PROJECT DIRECTOR AGENT LLM */}
      {onSelectAgentModel && (
        <section className="space-y-4">
          <div>
            <h2 className="text-base font-semibold text-slate-900 flex items-center gap-2">
              <Bot className="w-4 h-4 text-[#2563EB]" />
              Project Director Agent LLMs (Scene Ideation, Casting &amp; Project Memory File)
            </h2>
            <p className="text-xs text-slate-500 mt-0.5">
              Used for repetitive scene direction, character involvement, continuity tracking, and visual prompt writing powered by your project-level memory file.
            </p>
          </div>

          <div className="grid grid-cols-1 md:grid-cols-3 gap-4">
            {AGENT_MODELS.map((agent) => {
              const isSelected = selectedAgentModel === agent.id;
              return (
                <div
                  key={agent.id}
                  onClick={() => onSelectAgentModel(agent.id)}
                  role="button"
                  tabIndex={0}
                  onKeyDown={(e) => {
                    if (e.key === 'Enter' || e.key === ' ') {
                      e.preventDefault();
                      onSelectAgentModel(agent.id);
                    }
                  }}
                  className={`bg-white border rounded-xl p-5 flex flex-col justify-between gap-4 cursor-pointer transition-colors ${
                    isSelected
                      ? 'border-[#2563EB] ring-2 ring-[#2563EB]/15 bg-blue-50/20'
                      : 'border-slate-200 hover:border-slate-300 hover:bg-slate-50/40'
                  }`}
                >
                  <div className="space-y-3">
                    <div className="flex items-start justify-between gap-3">
                      <div className="min-w-0">
                        <div className="text-[11px] font-semibold uppercase tracking-wider text-[#2563EB]">
                          {agent.tierLabel} · {agent.speedLabel}
                        </div>
                        <h3 className="text-base font-semibold text-slate-900 mt-0.5">
                          {agent.name}
                        </h3>
                        <div className="text-[11px] font-mono text-slate-500 mt-0.5">
                          {agent.id}
                        </div>
                      </div>
                      <div
                        className={`w-7 h-7 rounded-lg border flex items-center justify-center shrink-0 transition-colors ${
                          isSelected
                            ? 'bg-[#2563EB] border-[#2563EB] text-white'
                            : 'border-slate-300 bg-white text-transparent'
                        }`}
                        aria-hidden="true"
                      >
                        <Check className="w-4 h-4" />
                      </div>
                    </div>

                    <p className="text-xs text-slate-600 leading-relaxed">{agent.summary}</p>

                    <div className="grid grid-cols-2 gap-2 p-2.5 rounded-lg bg-slate-50 border border-slate-200/80 text-[11px] font-mono tabular-nums">
                      <div>
                        <div className="font-sans text-slate-400">All Scenes Pass</div>
                        <div className="font-semibold text-slate-800 mt-0.5">
                          {agent.creditsPerBatch} credits
                        </div>
                      </div>
                      <div>
                        <div className="font-sans text-slate-400">Single Scene</div>
                        <div className="font-semibold text-slate-800 mt-0.5">
                          {agent.creditsPerScene} credit{agent.creditsPerScene === 1 ? '' : 's'}
                        </div>
                      </div>
                    </div>

                    <ul className="space-y-1.5 text-xs text-slate-700">
                      {agent.capabilities.map((cap) => (
                        <li key={cap} className="flex items-start gap-2">
                          <Sparkles className="w-3.5 h-3.5 text-[#2563EB] shrink-0 mt-0.5" />
                          <span className="leading-snug">{cap}</span>
                        </li>
                      ))}
                    </ul>
                  </div>

                  <button
                    type="button"
                    onClick={(e) => {
                      e.stopPropagation();
                      onSelectAgentModel(agent.id);
                    }}
                    className={`w-full min-h-[42px] px-4 py-2 text-xs font-semibold rounded-xl transition-colors ${
                      isSelected
                        ? 'bg-[#2563EB] text-white'
                        : 'bg-slate-100 hover:bg-slate-200 text-slate-800'
                    }`}
                  >
                    {isSelected
                      ? `Selected (${agent.creditsPerBatch} cr all / ${agent.creditsPerScene} cr scene)`
                      : `Use ${agent.name}`}
                  </button>
                </div>
              );
            })}
          </div>
        </section>
      )}

      {/* SECTION 1: IMAGE GENERATION MODELS */}
      <section className="space-y-4">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div>
            <h2 className="text-base font-semibold text-slate-900 flex items-center gap-2">
              <ImageIcon className="w-4 h-4 text-[#2563EB]" />
              Image Generation Models (Starting Frames &amp; Character Reference Sheets)
            </h2>
            <p className="text-xs text-slate-500 mt-0.5">
              Choose your final starting frame &amp; character portrait model below, and optionally set a lightweight low-res draft model for fast reprompting.
            </p>
          </div>
          {onSelectDraftImageModel && (
            <div className="flex items-center gap-2">
              <span className="text-xs font-medium text-slate-600 whitespace-nowrap">
                Low-Res Draft Frame Model:
              </span>
              <select
                value={selectedDraftImageModel}
                onChange={(e) => onSelectDraftImageModel(e.target.value as ImageModelId)}
                className="min-h-[38px] px-3 py-1.5 text-xs bg-white border border-slate-300 rounded-lg focus:outline-none focus:border-[#2563EB]"
              >
                {IMAGE_MODELS.map((m) => (
                  <option key={m.id} value={m.id}>
                    {m.name} ({m.draftCredits} cr / draft)
                  </option>
                ))}
              </select>
            </div>
          )}
        </div>

        <div className="grid grid-cols-1 md:grid-cols-2 xl:grid-cols-3 gap-4">
          {IMAGE_MODELS.map((model) => {
            const isSelected = selectedImageModel === model.id;
            const currentSize: ImageResolution =
              isSelected && model.resolutions.includes(selectedImageSize)
                ? selectedImageSize
                : model.defaultResolution;
            const currentCredits = getImageModelCredits(model.id, currentSize);

            return (
              <div
                key={model.id}
                onClick={() => {
                  const nextSize = model.resolutions.includes(selectedImageSize)
                    ? selectedImageSize
                    : model.defaultResolution;
                  onSelectImageModel(model.id, nextSize);
                }}
                role="button"
                tabIndex={0}
                onKeyDown={(e) => {
                  if (e.key === 'Enter' || e.key === ' ') {
                    e.preventDefault();
                    const nextSize = model.resolutions.includes(selectedImageSize)
                      ? selectedImageSize
                      : model.defaultResolution;
                    onSelectImageModel(model.id, nextSize);
                  }
                }}
                className={`bg-white border rounded-xl p-5 flex flex-col justify-between gap-4 cursor-pointer transition-colors ${
                  isSelected
                    ? 'border-[#2563EB] ring-2 ring-[#2563EB]/15 bg-blue-50/20'
                    : 'border-slate-200 hover:border-slate-300 hover:bg-slate-50/40'
                }`}
              >
                <div className="space-y-3.5">
                  {/* Top Row: Name + Selection Indicator */}
                  <div className="flex items-start justify-between gap-3">
                    <div className="min-w-0">
                      <div className="text-[11px] font-semibold uppercase tracking-wider text-[#2563EB]">
                        {model.tierLabel} · {model.speedLabel}
                      </div>
                      <h3 className="text-base font-semibold text-slate-900 mt-0.5">
                        {model.name}
                      </h3>
                      <div className="text-[11px] font-mono text-slate-500 mt-0.5">{model.id}</div>
                    </div>

                    <div
                      className={`w-7 h-7 rounded-lg border flex items-center justify-center shrink-0 transition-colors ${
                        isSelected
                          ? 'bg-[#2563EB] border-[#2563EB] text-white'
                          : 'border-slate-300 bg-white text-transparent'
                      }`}
                      aria-hidden="true"
                    >
                      <Check className="w-4 h-4" />
                    </div>
                  </div>

                  <p className="text-xs text-slate-600 leading-relaxed">{model.summary}</p>

                  {/* Resolution Picker (interactive for 1K/2K/4K models) */}
                  <div
                    className="pt-2 border-t border-slate-100 space-y-2"
                    onClick={(e) => e.stopPropagation()}
                  >
                    <div className="flex items-center justify-between text-[11px]">
                      <span className="font-medium text-slate-600">Output Resolution</span>
                      <span className="font-mono tabular-nums font-semibold text-slate-900">
                        {currentCredits} credits / image
                      </span>
                    </div>
                    <div className="flex items-center gap-1.5">
                      {model.resolutions.map((resOpt) => {
                        const resActive = isSelected && activeImageSize === resOpt;
                        return (
                          <button
                            key={resOpt}
                            type="button"
                            onClick={() => {
                              onSelectImageModel(model.id, resOpt);
                              onSelectImageSize(resOpt);
                            }}
                            className={`flex-1 min-h-[38px] px-2.5 py-1.5 text-xs font-mono font-semibold rounded-lg border transition-colors ${
                              resActive
                                ? 'bg-[#0F172A] text-white border-[#0F172A]'
                                : 'bg-white text-slate-700 border-slate-200 hover:bg-slate-50'
                            }`}
                          >
                            {resOpt} ({model.creditsBySize[resOpt]} cr)
                          </button>
                        );
                      })}
                    </div>
                  </div>

                  {/* Capabilities List */}
                  <div className="pt-2 border-t border-slate-100 space-y-1.5">
                    <div className="text-[11px] font-semibold uppercase tracking-wider text-slate-400">
                      Capabilities
                    </div>
                    <ul className="space-y-1.5 text-xs text-slate-700">
                      {model.capabilities.map((cap) => (
                        <li key={cap} className="flex items-start gap-2">
                          <Sparkles className="w-3.5 h-3.5 text-[#2563EB] shrink-0 mt-0.5" />
                          <span className="leading-snug">{cap}</span>
                        </li>
                      ))}
                    </ul>
                  </div>

                  {/* Structured Feature Specs */}
                  <div className="grid grid-cols-2 gap-2 pt-2 border-t border-slate-100 text-[11px]">
                    <div className="flex items-center gap-1.5 text-slate-600">
                      <Layers className="w-3.5 h-3.5 text-slate-400 shrink-0" />
                      <span>
                        Cutouts: {model.supportsTransparentCutouts ? 'Yes (PNG)' : 'Standard'}
                      </span>
                    </div>
                    <div className="flex items-center gap-1.5 text-slate-600">
                      <Search className="w-3.5 h-3.5 text-slate-400 shrink-0" />
                      <span>
                        Search:{' '}
                        {model.supportsImageSearch
                          ? 'Web + Image'
                          : model.supportsWebSearch
                            ? 'Web'
                            : 'None'}
                      </span>
                    </div>
                  </div>
                </div>

                {/* Footer Action */}
                <button
                  type="button"
                  onClick={(e) => {
                    e.stopPropagation();
                    const nextSize = model.resolutions.includes(selectedImageSize)
                      ? selectedImageSize
                      : model.defaultResolution;
                    onSelectImageModel(model.id, nextSize);
                  }}
                  className={`w-full min-h-[42px] px-4 py-2 text-xs font-semibold rounded-xl transition-colors ${
                    isSelected
                      ? 'bg-[#2563EB] text-white'
                      : 'bg-slate-100 hover:bg-slate-200 text-slate-800'
                  }`}
                >
                  {isSelected
                    ? `Selected (${currentSize} · ${currentCredits} cr)`
                    : `Select ${model.name}`}
                </button>
              </div>
            );
          })}
        </div>
      </section>

      {/* SECTION 2: VIDEO GENERATION MODELS & QUALITY TIERS */}
      <section className="space-y-4">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div>
            <h2 className="text-base font-semibold text-slate-900 flex items-center gap-2">
              <Film className="w-4 h-4 text-[#2563EB]" />
              Video Generation Models &amp; Quality Profiles (Scene Animation &amp; Lip-Sync)
            </h2>
            <p className="text-xs text-slate-500 mt-0.5">
              Powered by <span className="font-mono text-slate-700">gemini-omni-1.2-flash</span>{' '}
              (Veo video engine) with multi-character reference locking (up to 6 images) and 3s–15s
              audio-aligned clips.
            </p>
          </div>
        </div>

        <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
          {VIDEO_MODEL_PROFILES.map((profile) => {
            const isSelected =
              selectedVideoModel === profile.modelId &&
              selectedVideoResolution === profile.resolution;

            return (
              <div
                key={profile.profileId}
                onClick={() => onSelectVideoProfile(profile.modelId, profile.resolution)}
                role="button"
                tabIndex={0}
                onKeyDown={(e) => {
                  if (e.key === 'Enter' || e.key === ' ') {
                    e.preventDefault();
                    onSelectVideoProfile(profile.modelId, profile.resolution);
                  }
                }}
                className={`bg-white border rounded-xl p-5 flex flex-col justify-between gap-4 cursor-pointer transition-colors ${
                  isSelected
                    ? 'border-[#2563EB] ring-2 ring-[#2563EB]/15 bg-blue-50/20'
                    : 'border-slate-200 hover:border-slate-300 hover:bg-slate-50/40'
                }`}
              >
                <div className="space-y-3.5">
                  <div className="flex items-start justify-between gap-3">
                    <div className="min-w-0">
                      <div className="text-[11px] font-semibold uppercase tracking-wider text-slate-500">
                        <span
                          className={
                            profile.recommended ? 'text-emerald-700' : 'text-[#2563EB]'
                          }
                        >
                          {profile.tierLabel}
                        </span>{' '}
                        · {profile.speedLabel}
                      </div>
                      <h3 className="text-base font-semibold text-slate-900 mt-0.5">
                        {profile.name}
                      </h3>
                      <div className="text-[11px] font-mono text-slate-500 mt-0.5">
                        {profile.modelId} · {profile.resolution.toUpperCase()}
                      </div>
                    </div>

                    <div className="flex items-center gap-3 shrink-0">
                      <div className="text-right font-mono tabular-nums">
                        <div className="text-sm font-bold text-slate-900">
                          {profile.creditsPerSec} cr/sec
                        </div>
                        <div className="text-[11px] text-slate-500">
                          {profile.creditsPerSec * 8} cr / 8s
                        </div>
                      </div>
                      <div
                        className={`w-7 h-7 rounded-lg border flex items-center justify-center shrink-0 transition-colors ${
                          isSelected
                            ? 'bg-[#2563EB] border-[#2563EB] text-white'
                            : 'border-slate-300 bg-white text-transparent'
                        }`}
                        aria-hidden="true"
                      >
                        <Check className="w-4 h-4" />
                      </div>
                    </div>
                  </div>

                  <p className="text-xs text-slate-600 leading-relaxed">{profile.summary}</p>

                  {/* Key Technical Specs Strip */}
                  <div className="grid grid-cols-3 gap-2 p-2.5 rounded-lg bg-slate-50 border border-slate-200/80 text-[11px]">
                    <div>
                      <div className="text-slate-400">Clip Length</div>
                      <div className="font-mono font-semibold text-slate-800 mt-0.5">3s – 15s</div>
                    </div>
                    <div>
                      <div className="text-slate-400">Char Refs</div>
                      <div className="font-mono font-semibold text-slate-800 mt-0.5">
                        Up to {profile.maxReferenceImages}
                      </div>
                    </div>
                    <div>
                      <div className="text-slate-400">Ratios</div>
                      <div className="font-mono font-semibold text-slate-800 mt-0.5">
                        {profile.aspectRatios.join(' · ')}
                      </div>
                    </div>
                  </div>

                  {/* Capabilities List */}
                  <div className="space-y-1.5">
                    <div className="text-[11px] font-semibold uppercase tracking-wider text-slate-400">
                      Capabilities
                    </div>
                    <ul className="space-y-1.5 text-xs text-slate-700">
                      {profile.capabilities.map((cap) => (
                        <li key={cap} className="flex items-start gap-2">
                          <Cpu className="w-3.5 h-3.5 text-[#2563EB] shrink-0 mt-0.5" />
                          <span className="leading-snug">{cap}</span>
                        </li>
                      ))}
                    </ul>
                  </div>
                </div>

                <button
                  type="button"
                  onClick={(e) => {
                    e.stopPropagation();
                    onSelectVideoProfile(profile.modelId, profile.resolution);
                  }}
                  className={`w-full min-h-[42px] px-4 py-2 text-xs font-semibold rounded-xl transition-colors ${
                    isSelected
                      ? 'bg-[#2563EB] text-white'
                      : 'bg-slate-100 hover:bg-slate-200 text-slate-800'
                  }`}
                >
                  {isSelected
                    ? `Selected (${profile.resolution.toUpperCase()} · ${profile.creditsPerSec} cr/sec)`
                    : `Use ${profile.resolution.toUpperCase()} Profile`}
                </button>
              </div>
            );
          })}
        </div>
      </section>
    </div>
  );
};
