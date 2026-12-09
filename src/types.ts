export type AspectRatioTarget = '16:9' | '9:16';

export type ShortsMode =
  | 'reframe_highlights' // 0 extra AI video credits: FFmpeg smart 9:16 crop on recommended 16:9 highlight scenes
  | 'native_highlights'  // Native 9:16 AI video generation ONLY for recommended highlight scenes
  | 'native_full';       // Native 9:16 AI video generation for the entire song

export type VideoResolution = '720p' | '1080p';

export type CharacterSource = 'uploaded' | 'ai_generated' | 'starter_vault' | 'google_flow';

export interface CharacterProfile {
  id: string;
  projectId?: string | null; // null/undefined = Global Character Vault; string = Project-specific character
  name: string;
  role: 'Lead Singer' | 'Co-Star' | 'Narrator' | 'Sidekick';
  source: CharacterSource;
  styleDna: string;
  lipSyncStyle: string;
  accentColor: string;
  referenceImages: string[]; // URLs served by Vite or /studio-files/
  usedInProjects: number;
  createdAt: string;
}

export interface AllowedUserEntry {
  email: string;
  displayName: string;
  role: 'creator' | 'viewer';
  active: boolean;
  addedBy: string;
  createdAt: string;
  updatedAt: string;
}

export interface AudioAsset {
  id: string;
  filename: string;
  originalName: string;
  url: string;
  durationSec: number;
  sampleRate?: number;
  channels?: number;
  mimeType: string;
  isSample?: boolean;
}

export type SceneClipStatus = 'pending' | 'generating' | 'ready' | 'reused' | 'error';

export interface ScenePlan {
  id: string;
  index: number;
  title: string;
  startSec: number;
  endSec: number;
  durationSec: number; // Clamped integer 3..15s for Omni Flash
  lyrics: string;
  sectionType: 'Opening Music' | 'Hook' | 'Intro' | 'Verse' | 'Chorus' | 'Bridge' | 'Outro';
  characterIds: string[];
  singingCharacterId: string | null;
  lipSyncIntensity: 'full_singing' | 'gentle_hum' | 'reaction_only';
  visualPrompt: string;
  cameraMotion: string;
  isRecommendedShort: boolean;
  shortReason: string;
  includeInShort: boolean;
  reuseSourceSceneId: string | null; // Optional: reuse clip from an identical earlier chorus to cut cost
  clip16x9Url?: string | null;
  clip9x16Url?: string | null;
  status16x9: SceneClipStatus;
  status9x16: SceneClipStatus;
  errorMessage?: string;
}

export interface OutputDeliverables {
  generate16x9: boolean;
  generate9x16: boolean;
  shortsMode: ShortsMode;
  resolution: VideoResolution;
  upscaleTo1080pWithFfmpeg: boolean;
  burnSubtitles: boolean;
  enableChorusReuse: boolean;
}

export interface RenderedOutput {
  format: AspectRatioTarget;
  mode: string;
  url: string;
  filename: string;
  durationSec: number;
  sceneCount: number;
  renderedAt: string;
  isAnimaticPreview?: boolean;
}

export interface StudioProject {
  id: string;
  title: string;
  concept: string;
  visualStyle: string;
  targetAge: string;
  audio: AudioAsset | null;
  castCharacterIds: string[];
  creditBudget?: number | null; // Per-project credit budget limit (null or 0 = unlimited)
  scenes: ScenePlan[];
  sceneCount?: number;
  deliverables: OutputDeliverables;
  approvedForGeneration: boolean;
  approvedAt: string | null;
  outputs: {
    long16x9?: RenderedOutput | null;
    short9x16?: RenderedOutput | null;
  };
  updatedAt: string;
  createdAt: string;
}

export interface CreditBreakdownLine {
  label: string;
  detail: string;
  credits: number;
  estimatedUsd: number;
  category: 'analysis' | 'video_16x9' | 'video_9x16' | 'characters' | 'assembly';
}

export interface CostEstimate {
  lines: CreditBreakdownLine[];
  totalCredits: number;
  totalUsd: number;
  baselineCredits: number; // Unoptimized (1080p + full 9:16 + no chorus reuse)
  savedCredits: number;
  savedUsd: number;
  longDurationSec: number;
  shortDurationSec: number;
  unique16x9Scenes: number;
  reusedChorusScenes: number;
  shortHighlightScenes: number;
}

export interface CreditLedgerEntry {
  id: string;
  projectId: string;
  projectTitle: string;
  action: string;
  model: string;
  credits: number;
  estimatedUsd: number;
  createdAt: string;
}

export interface StudioStatus {
  geminiConfigured: boolean;
  ffmpegAvailable: boolean;
  models: {
    transcription: string;
    planner: string;
    image: string;
    video: string;
  };
}
