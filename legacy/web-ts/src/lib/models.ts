import type {
  AgentModelId,
  ImageModelId,
  ImageResolution,
  VideoModelId,
  VideoResolution,
} from '../types.ts';

export interface AgentModelOption {
  id: AgentModelId;
  name: string;
  alias: string;
  tierLabel: string;
  summary: string;
  bestFor: string;
  creditsPerBatch: number;
  creditsPerScene: number;
  speedLabel: 'Fastest' | 'Balanced' | 'Deep Direction';
  capabilities: string[];
  recommended?: boolean;
  requiresPaidKey: boolean;
}

export interface ImageModelOption {
  id: ImageModelId;
  name: string;
  alias: string;
  tierLabel: string;
  summary: string;
  bestFor: string;
  resolutions: ImageResolution[];
  defaultResolution: ImageResolution;
  aspectRatios: string;
  supportsExtendedRatios: boolean;
  supportsTransparentCutouts: boolean;
  supportsWebSearch: boolean;
  supportsImageSearch: boolean;
  creditsBySize: Record<ImageResolution, number>;
  draftCredits: number;
  capabilities: string[];
  speedLabel: 'Fastest' | 'Balanced' | 'High Detail';
  requiresPaidKey: boolean;
}

export interface VideoModelProfile {
  profileId: string;
  modelId: VideoModelId;
  resolution: VideoResolution;
  name: string;
  tierLabel: string;
  summary: string;
  bestFor: string;
  creditsPerSec: number;
  durationRange: string;
  aspectRatios: string[];
  maxReferenceImages: number;
  supportsLipSync: boolean;
  supportsVideoEditing: boolean;
  supportsVideoExtension: boolean;
  capabilities: string[];
  speedLabel: 'Fastest' | 'Balanced' | 'High Detail' | 'Ultra HD';
  recommended?: boolean;
  requiresPaidKey: boolean;
}

export const DEFAULT_AGENT_MODEL: AgentModelId = 'gemini-3.5-flash-lite';
export const DEFAULT_DRAFT_IMAGE_MODEL: ImageModelId = 'gemini-3.1-flash-lite-image';
export const DEFAULT_IMAGE_MODEL: ImageModelId = 'gemini-3.1-flash-lite-image';
export const DEFAULT_IMAGE_SIZE: ImageResolution = '1K';
export const DEFAULT_VIDEO_MODEL: VideoModelId = 'gemini-omni-1.2-flash';
export const DEFAULT_VIDEO_RESOLUTION: VideoResolution = '720p';

export const AGENT_MODELS: AgentModelOption[] = [
  {
    id: 'gemini-3.5-flash-lite',
    name: 'Gemini 3.5 Flash Lite',
    alias: 'Low-Cost Project Agent',
    tierLabel: 'Lowest Cost · Default',
    summary:
      'Ultra-efficient director agent optimized for repetitive scene ideation, character involvement updates, and Project Memory File syncing at minimal token cost.',
    bestFor: 'Iterative scene prompt engineering, single-scene tweaks, and lowest cost',
    creditsPerBatch: 1,
    creditsPerScene: 1,
    speedLabel: 'Fastest',
    capabilities: [
      'Reads & updates the compact Project Memory File to avoid re-sending full history',
      'Maps optional user ideation into character involvement, singer roles & visual prompts',
      'Ultra-low latency for rapid single-scene or full-timeline reprompting',
      'Tracks continuous shot handoffs when Extend Previous Scene is enabled',
    ],
    recommended: true,
    requiresPaidKey: false,
  },
  {
    id: 'gemini-4-hydrogen',
    name: 'Gemini 4 Hydrogen',
    alias: 'Balanced Creative Director',
    tierLabel: 'Balanced Flash',
    summary:
      'Creative Gemini 4 Flash director agent with richer cinematic staging, camera choreography, and multi-character continuity awareness.',
    bestFor: 'Richer visual prompts, expressive character blocking, and medium-length songs',
    creditsPerBatch: 2,
    creditsPerScene: 1,
    speedLabel: 'Balanced',
    capabilities: [
      'Higher creative fidelity for visual staging and camera motion direction',
      'Maintains strict character & world bible continuity via Project Memory File',
      'Balances strong scene storytelling with fast turnaround',
      'Smart continuity handoffs across extended continuous scenes',
    ],
    requiresPaidKey: false,
  },
  {
    id: 'gemini-4-neon',
    name: 'Gemini 4 Neon',
    alias: 'Pro Storyboard Director',
    tierLabel: 'Flagship Pro',
    summary:
      'High-reasoning Gemini 4 Pro director for complex multi-character story arcs, intricate continuity chains, and flagship productions.',
    bestFor: 'Complex multi-character choreography and flagship episode planning',
    creditsPerBatch: 4,
    creditsPerScene: 2,
    speedLabel: 'Deep Direction',
    capabilities: [
      'Deep narrative arc & continuity reasoning across the entire timeline',
      'Detailed lighting, lens, and action choreography prompts for starting frames',
      'Comprehensive Project Memory File synthesis and continuity auditing',
      'Requires billing-enabled Gemini API key',
    ],
    requiresPaidKey: true,
  },
];

export const IMAGE_MODELS: ImageModelOption[] = [
  {
    id: 'gemini-3.1-flash-lite-image',
    name: 'Nano Banana 2 Lite',
    alias: 'Gemini 3.1 Flash Lite Image',
    tierLabel: 'Fast · Default Drafts',
    summary:
      'Low-latency image generator built for rapid low-res starting frame drafts, reprompting iterations, and budget-conscious production.',
    bestFor: 'Low-res draft starting frames, quick reprompting, and lowest credit spend',
    resolutions: ['1K'],
    defaultResolution: '1K',
    aspectRatios: '10 standard ratios (1:1, 16:9, 9:16, 4:3, 3:4, 3:2, 2:3, 4:5, 5:4, 21:9)',
    supportsExtendedRatios: false,
    supportsTransparentCutouts: false,
    supportsWebSearch: false,
    supportsImageSearch: false,
    creditsBySize: { '1K': 3, '2K': 3, '4K': 3 },
    draftCredits: 2,
    capabilities: [
      'Fast low-res draft & 1K starting frame generation',
      'Supports direct image-to-image reprompting edits on draft frames',
      'Locks uploaded Character Vault references into scene compositions',
      'Fastest turnaround at the lowest studio credit cost',
    ],
    speedLabel: 'Fastest',
    requiresPaidKey: true,
  },
  {
    id: 'gemini-3-pro-image',
    name: 'Nano Banana Pro',
    alias: 'Gemini 3 Pro Image',
    tierLabel: 'Studio Pro',
    summary:
      'High-detail production image model with configurable 1K/2K/4K output and stronger facial, lighting, and wardrobe consistency for final starting frames.',
    bestFor: 'Final high-res starting frames, recurring cast consistency, and crisp textures',
    resolutions: ['1K', '2K', '4K'],
    defaultResolution: '1K',
    aspectRatios: '10 standard ratios (1:1, 16:9, 9:16, 4:3, 3:4, 3:2, 2:3, 4:5, 5:4, 21:9)',
    supportsExtendedRatios: false,
    supportsTransparentCutouts: false,
    supportsWebSearch: true,
    supportsImageSearch: false,
    creditsBySize: { '1K': 5, '2K': 7, '4K': 10 },
    draftCredits: 3,
    capabilities: [
      'Configurable 1K, 2K, and 4K studio resolution output',
      'Enhanced facial, outfit, and material detail fidelity',
      'Multi-character reference locking & image-to-image refinement',
      'Supports Google Web Search visual grounding',
    ],
    speedLabel: 'Balanced',
    requiresPaidKey: true,
  },
  {
    id: 'gemini-nano-banana-3',
    name: 'Nano Banana 3',
    alias: 'Gemini Nano Banana 3',
    tierLabel: 'Flagship',
    summary:
      'Flagship image generation and editing model with up to 4K resolution, transparent cutouts, and maximum starting-frame character consistency.',
    bestFor: 'Hero final starting frames, flagship scenes, and maximum visual consistency',
    resolutions: ['1K', '2K', '4K'],
    defaultResolution: '1K',
    aspectRatios: 'All standard ratios + extended panoramic strips (1:4, 4:1, 1:8, 8:1)',
    supportsExtendedRatios: true,
    supportsTransparentCutouts: true,
    supportsWebSearch: true,
    supportsImageSearch: true,
    creditsBySize: { '1K': 6, '2K': 9, '4K': 12 },
    draftCredits: 4,
    capabilities: [
      'Flagship 1K, 2K, and 4K visual fidelity & character consistency',
      'Transparent PNGs, cutouts, and layered character assets',
      'Extended panoramic & strip aspect ratios (1:4, 4:1, 1:8, 8:1)',
      'Google Web Search + Image Search grounding & adaptive reasoning',
    ],
    speedLabel: 'High Detail',
    requiresPaidKey: true,
  },
];

export const VIDEO_MODEL_PROFILES: VideoModelProfile[] = [
  {
    profileId: 'omni-360p',
    modelId: 'gemini-omni-1.2-flash',
    resolution: '360p',
    name: 'Gemini Omni 1.2 Flash · Draft 360p',
    tierLabel: 'Fast Preview',
    summary:
      'Lowest-cost AI motion preview on Gemini Omni 1.2 Flash (Veo engine) for validating choreography, staging, and continuous scene extension before HD renders.',
    bestFor: 'Low-cost motion previews and quick continuity tests',
    creditsPerSec: 2,
    durationRange: '3s–15s clips (3s–10s extensions)',
    aspectRatios: ['16:9', '9:16'],
    maxReferenceImages: 6,
    supportsLipSync: true,
    supportsVideoEditing: true,
    supportsVideoExtension: true,
    capabilities: [
      'Native 360p fast motion preview (50% fewer credits than 720p)',
      'Animates directly from your approved starting frame + character refs',
      'Supports seamless Extend Previous Scene continuation up to 30s',
      'Supports 3s–15s scene clips in 16:9 or 9:16',
    ],
    speedLabel: 'Fastest',
    requiresPaidKey: true,
  },
  {
    profileId: 'omni-720p',
    modelId: 'gemini-omni-1.2-flash',
    resolution: '720p',
    name: 'Gemini Omni 1.2 Flash · Balanced 720p',
    tierLabel: 'Recommended',
    summary:
      'Sweet-spot HD production profile pairing crisp 720p AI animation from your approved starting frames with free local FFmpeg 1080p upscaling.',
    bestFor: 'Full YouTube 16:9 & 9:16 production with 43% credit savings',
    creditsPerSec: 4,
    durationRange: '3s–15s clips (3s–10s extensions)',
    aspectRatios: ['16:9', '9:16'],
    maxReferenceImages: 6,
    supportsLipSync: true,
    supportsVideoEditing: true,
    supportsVideoExtension: true,
    capabilities: [
      'Smooth 720p HD animation + free FFmpeg 1080p YouTube upscale',
      'Anchors to your scene starting frame + up to 5 character refs',
      'Seamless Extend Previous Scene continuous shot chaining',
      'Saves 43% vs native 1080p with lip-sync & action control',
    ],
    speedLabel: 'Balanced',
    recommended: true,
    requiresPaidKey: true,
  },
  {
    profileId: 'omni-1080p',
    modelId: 'gemini-omni-1.2-flash',
    resolution: '1080p',
    name: 'Gemini Omni 1.2 Flash · Studio 1080p',
    tierLabel: 'Native Full HD',
    summary:
      'Native 1080p Full HD rendering on Gemini Omni 1.2 Flash for sharper felt/clay textures, fine facial details, and big-screen TV playback.',
    bestFor: 'High-detail TV & YouTube Long masters without upscaling',
    creditsPerSec: 7,
    durationRange: '3s–15s clips (3s–10s extensions)',
    aspectRatios: ['16:9', '9:16'],
    maxReferenceImages: 6,
    supportsLipSync: true,
    supportsVideoEditing: true,
    supportsVideoExtension: true,
    capabilities: [
      'Native 1920x1080 (16:9) & 1080x1920 (9:16) Full HD synthesis',
      'Anchors to your final starting frame + character reference sheets',
      'Crisp facial lip-sync & micro-textures across 3s–15s clips',
      'Supports multi-turn editing & seamless scene extension up to 30s',
    ],
    speedLabel: 'High Detail',
    requiresPaidKey: true,
  },
  {
    profileId: 'omni-4k',
    modelId: 'gemini-omni-1.2-flash',
    resolution: '4k',
    name: 'Gemini Omni 1.2 Flash · Cinema 4K',
    tierLabel: 'Ultra HD 4K',
    summary:
      'Flagship native 4K Ultra-HD video generation on Gemini Omni 1.2 Flash for maximum storybook detail on 4K smart TVs and flagship releases.',
    bestFor: 'Hero flagship episodes, close-up showcases, and 4K YouTube masters',
    creditsPerSec: 12,
    durationRange: '3s–15s clips (3s–10s extensions)',
    aspectRatios: ['16:9', '9:16'],
    maxReferenceImages: 6,
    supportsLipSync: true,
    supportsVideoEditing: true,
    supportsVideoExtension: true,
    capabilities: [
      'Native 4K Ultra-HD animation synthesis for smart TV playback',
      'Anchors to your 4K starting frame + character sheets',
      'Full 3s–15s scene clip length in native 16:9 or 9:16',
      'Supports multi-turn editing & seamless scene extension up to 30s',
    ],
    speedLabel: 'Ultra HD',
    requiresPaidKey: true,
  },
];

export function isValidAgentModel(id: unknown): id is AgentModelId {
  return (
    id === 'gemini-3.5-flash-lite' ||
    id === 'gemini-4-hydrogen' ||
    id === 'gemini-4-neon'
  );
}

export function isValidImageModel(id: unknown): id is ImageModelId {
  return (
    id === 'gemini-3.1-flash-lite-image' ||
    id === 'gemini-3-pro-image' ||
    id === 'gemini-nano-banana-3'
  );
}

export function isValidImageResolution(size: unknown): size is ImageResolution {
  return size === '1K' || size === '2K' || size === '4K';
}

export function isValidVideoModel(id: unknown): id is VideoModelId {
  return id === 'gemini-omni-1.2-flash';
}

export function isValidVideoResolution(res: unknown): res is VideoResolution {
  return res === '360p' || res === '720p' || res === '1080p' || res === '4k';
}

export function getAgentModelOption(id?: string | null): AgentModelOption {
  return AGENT_MODELS.find((m) => m.id === id) || AGENT_MODELS[0];
}

export function getAgentModelCredits(
  modelId?: AgentModelId | string | null,
  scope: 'all' | 'single' = 'all'
): number {
  const opt = getAgentModelOption(modelId);
  return scope === 'single' ? opt.creditsPerScene : opt.creditsPerBatch;
}

export function getImageModelOption(id?: string | null): ImageModelOption {
  return IMAGE_MODELS.find((m) => m.id === id) || IMAGE_MODELS[0];
}

export function getDraftFrameCredits(modelId?: ImageModelId | string | null): number {
  return getImageModelOption(modelId).draftCredits;
}

export function getImageModelCredits(
  modelId?: ImageModelId | string | null,
  size?: ImageResolution | string | null
): number {
  const model = getImageModelOption(modelId);
  const effectiveSize: ImageResolution =
    isValidImageResolution(size) && model.resolutions.includes(size)
      ? size
      : model.defaultResolution;
  return model.creditsBySize[effectiveSize] ?? model.creditsBySize['1K'];
}

export function getVideoModelProfile(
  resolution?: VideoResolution | string | null,
  modelId?: VideoModelId | string | null
): VideoModelProfile {
  const validRes = isValidVideoResolution(resolution) ? resolution : DEFAULT_VIDEO_RESOLUTION;
  const validModel = isValidVideoModel(modelId) ? modelId : DEFAULT_VIDEO_MODEL;
  return (
    VIDEO_MODEL_PROFILES.find(
      (p) => p.modelId === validModel && p.resolution === validRes
    ) || VIDEO_MODEL_PROFILES[1]
  );
}

export function getVideoCreditsPerSec(resolution?: VideoResolution | string | null): number {
  return getVideoModelProfile(resolution).creditsPerSec;
}
