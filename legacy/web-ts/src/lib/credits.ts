import type { CostEstimate, CreditBreakdownLine, OutputDeliverables, ScenePlan } from '../types.ts';
import {
  getAgentModelCredits,
  getDraftFrameCredits,
  getImageModelCredits,
  getVideoCreditsPerSec,
  getVideoModelProfile,
} from './models.ts';

export const CREDIT_RATES = {
  // Transparent studio credit unit: 1 credit ~= $0.015 estimated API spend
  usdPerCredit: 0.015,
  audioAnalysisAndPlan: 2, // Legacy reference
  agentDirectBatchLite: 1, // gemini-3.5-flash-lite + Project Memory File
  draftFrameFast: 2, // Low-res draft starting frame (gemini-3.1-flash-lite-image)
  characterGenFast: 3, // gemini-3.1-flash-lite-image (1K)
  characterGenPro: 5, // gemini-3-pro-image (1K)
  characterGenFlagship: 6, // gemini-nano-banana-3 (1K)
  videoPerSec360p: 2, // gemini-omni-1.2-flash 360p
  videoPerSec720p: 4, // gemini-omni-1.2-flash 720p
  videoPerSec1080p: 7, // gemini-omni-1.2-flash 1080p
  videoPerSec4k: 12, // gemini-omni-1.2-flash 4k
  ffmpegAssembly: 0, // Local server FFmpeg sync + stitch + smart 9:16 reframe
} as const;

export function calculateProjectEstimate(
  scenes: ScenePlan[],
  deliverables: OutputDeliverables,
  newCharactersToGenerate = 0
): CostEstimate {
  const lines: CreditBreakdownLine[] = [];

  const totalSongSec = scenes.reduce((sum, s) => sum + Math.max(3, Math.round(s.durationSec)), 0);

  // Deduplicate reused chorus scenes if chorus reuse optimization is active
  const unique16x9ScenesList = deliverables.enableChorusReuse
    ? scenes.filter((s) => !s.reuseSourceSceneId)
    : scenes;
  const reusedChorusScenes = deliverables.enableChorusReuse
    ? scenes.filter((s) => Boolean(s.reuseSourceSceneId)).length
    : 0;

  // Scenes that need their own starting frame (not reused chorus and not seamlessly extending previous scene)
  const scenesNeedingFrames = unique16x9ScenesList.filter((s) => !s.extendPreviousScene);
  const continuousExtendedScenes = unique16x9ScenesList.filter((s) => Boolean(s.extendPreviousScene));
  const pendingFinalFrames = scenesNeedingFrames.filter((s) => !s.finalFrameUrl).length;

  const unique16x9Sec = unique16x9ScenesList.reduce(
    (sum, s) => sum + Math.max(3, Math.round(s.durationSec)),
    0
  );

  const highlightScenes = scenes.filter((s) => s.includeInShort);
  const shortDurationSec = highlightScenes.reduce(
    (sum, s) => sum + Math.max(3, Math.round(s.durationSec)),
    0
  );

  const perSecRate = getVideoCreditsPerSec(deliverables.resolution);
  const activeVideoProfile = getVideoModelProfile(deliverables.resolution, deliverables.videoModel);
  const imageRate = getImageModelCredits(deliverables.imageModel, deliverables.imageSize);
  const draftFrameRate = getDraftFrameCredits(deliverables.draftImageModel);
  const agentRate = getAgentModelCredits(deliverables.agentModel, 'all');

  // 1. Local Beat-Grid & Project Director Agent
  lines.push({
    label: 'Beat-Grid & Project Director Agent',
    detail: `Local timeline (0 cr) · AI director pass (${deliverables.agentModel || 'gemini-3.5-flash-lite'})`,
    credits: agentRate,
    estimatedUsd: agentRate * CREDIT_RATES.usdPerCredit,
    category: 'analysis',
  });

  // 2. Starting Frames (remaining final frames for non-extended unique scenes)
  const finalFrameCredits = pendingFinalFrames * imageRate;
  lines.push({
    label: `Final Starting Frames (${deliverables.imageSize || '1K'})`,
    detail:
      pendingFinalFrames > 0
        ? `${pendingFinalFrames} scene frame(s) to render (${draftFrameRate} cr/scene for low-res drafts)${
            continuousExtendedScenes.length > 0
              ? ` · ${continuousExtendedScenes.length} extended scene(s) continue directly`
              : ''
          }`
        : scenesNeedingFrames.length > 0
          ? `All ${scenesNeedingFrames.length} starting frame(s) ready (0 extra credits)`
          : 'No starting frames needed',
    credits: finalFrameCredits,
    estimatedUsd: finalFrameCredits * CREDIT_RATES.usdPerCredit,
    category: 'frames',
  });

  // 3. Character references
  const charCredits = newCharactersToGenerate * imageRate;
  if (newCharactersToGenerate > 0) {
    lines.push({
      label: 'Character Consistency Sheets',
      detail: `${newCharactersToGenerate} new AI character(s) generated`,
      credits: charCredits,
      estimatedUsd: charCredits * CREDIT_RATES.usdPerCredit,
      category: 'characters',
    });
  }

  // 4. 16:9 YouTube Long Video
  if (deliverables.generate16x9) {
    const credits16x9 = unique16x9Sec * perSecRate;
    lines.push({
      label: `16:9 YouTube Long (${activeVideoProfile.resolution.toUpperCase()}${
        deliverables.resolution === '720p' && deliverables.upscaleTo1080pWithFfmpeg
          ? ' -> 1080p FFmpeg'
          : ''
      })`,
      detail: `${activeVideoProfile.modelId} · ${unique16x9ScenesList.length} unique scene${
        unique16x9ScenesList.length === 1 ? '' : 's'
      } (${unique16x9Sec}s)${
        continuousExtendedScenes.length > 0
          ? ` · ${continuousExtendedScenes.length} continuous ext`
          : ''
      }${reusedChorusScenes > 0 ? ` · ${reusedChorusScenes} reused free` : ''}`,
      credits: credits16x9,
      estimatedUsd: credits16x9 * CREDIT_RATES.usdPerCredit,
      category: 'video_16x9',
    });
  }

  // 5. 9:16 YouTube Shorts
  if (deliverables.generate9x16) {
    if (deliverables.shortsMode === 'reframe_highlights') {
      lines.push({
        label: '9:16 YouTube Shorts (Smart Highlight Reframe)',
        detail: `${highlightScenes.length} highlight scene${
          highlightScenes.length === 1 ? '' : 's'
        } (${shortDurationSec}s) reframed from 16:9 via FFmpeg`,
        credits: 0,
        estimatedUsd: 0,
        category: 'video_9x16',
      });
    } else if (deliverables.shortsMode === 'native_highlights') {
      const uniqueShortScenes = deliverables.enableChorusReuse
        ? highlightScenes.filter((s) => !s.reuseSourceSceneId)
        : highlightScenes;
      const uniqueShortSec = uniqueShortScenes.reduce(
        (sum, s) => sum + Math.max(3, Math.round(s.durationSec)),
        0
      );
      const credits9x16 = uniqueShortSec * perSecRate;
      lines.push({
        label: `9:16 YouTube Shorts (Native AI Highlights · ${deliverables.resolution})`,
        detail: `${uniqueShortScenes.length} highlight scene${
          uniqueShortScenes.length === 1 ? '' : 's'
        } (${uniqueShortSec}s of ${totalSongSec}s song)`,
        credits: credits9x16,
        estimatedUsd: credits9x16 * CREDIT_RATES.usdPerCredit,
        category: 'video_9x16',
      });
    } else {
      const creditsFull9x16 = unique16x9Sec * perSecRate;
      lines.push({
        label: `9:16 YouTube Shorts (Full Song Native · ${deliverables.resolution})`,
        detail: `All ${unique16x9ScenesList.length} scenes (${unique16x9Sec}s) rendered vertically`,
        credits: creditsFull9x16,
        estimatedUsd: creditsFull9x16 * CREDIT_RATES.usdPerCredit,
        category: 'video_9x16',
      });
    }
  }

  // 6. Master Audio Sync & Stitching
  lines.push({
    label: 'Master Audio Lock & Final MP4 Stitch',
    detail: `Frame-accurate FFmpeg sync${deliverables.burnSubtitles ? ' + karaoke lyrics' : ''}`,
    credits: 0,
    estimatedUsd: 0,
    category: 'assembly',
  });

  const totalCredits = lines.reduce((sum, l) => sum + l.credits, 0);
  const totalUsd = Number((totalCredits * CREDIT_RATES.usdPerCredit).toFixed(2));

  // Unoptimized baseline: 1080p full 16:9 + 1080p full 9:16 + no chorus reuse
  const baselineCredits =
    CREDIT_RATES.audioAnalysisAndPlan +
    scenes.length * CREDIT_RATES.characterGenPro +
    totalSongSec * CREDIT_RATES.videoPerSec1080p * (deliverables.generate9x16 ? 2 : 1);
  const savedCredits = Math.max(0, baselineCredits - totalCredits);
  const savedUsd = Number((savedCredits * CREDIT_RATES.usdPerCredit).toFixed(2));

  return {
    lines,
    totalCredits,
    totalUsd,
    baselineCredits,
    savedCredits,
    savedUsd,
    longDurationSec: totalSongSec,
    shortDurationSec,
    unique16x9Scenes: unique16x9ScenesList.length,
    reusedChorusScenes,
    shortHighlightScenes: highlightScenes.length,
  };
}

export function formatTimecode(seconds: number): string {
  const safe = Math.max(0, Number.isFinite(seconds) ? seconds : 0);
  const mins = Math.floor(safe / 60);
  const secs = Math.floor(safe % 60);
  return `${String(mins).padStart(2, '0')}:${String(secs).padStart(2, '0')}`;
}
