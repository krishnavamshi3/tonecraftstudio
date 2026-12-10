import 'dotenv/config';
import express from 'express';
import multer from 'multer';
import os from 'os';
import path from 'path';
import fs from 'fs';
import crypto from 'crypto';
import { execFile } from 'child_process';
import { promisify } from 'util';
import { fileURLToPath } from 'url';
import { GoogleGenAI, ThinkingLevel, Type } from '@google/genai';
import type {
  AgentModelId,
  AspectRatioTarget,
  AudioAsset,
  CharacterProfile,
  CreditLedgerEntry,
  ImageModelId,
  ImageResolution,
  ProductionFlow,
  ProjectMemory,
  ScenePlan,
  ScriptDocType,
  StudioProject,
  TranscriptSegment,
  VideoModelId,
  VideoResolution,
  VocalMode,
} from './src/types.ts';
import {
  extractLyriaLyricsFromScript,
  extractStoryTurnsFromScript,
  parseDurationFreeScript,
} from './src/lib/scriptParser.ts';
import { CREDIT_RATES } from './src/lib/credits.ts';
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
  getVideoCreditsPerSec,
  isValidAgentModel,
  isValidImageModel,
  isValidImageResolution,
  isValidVideoModel,
  isValidVideoResolution,
} from './src/lib/models.ts';

const execFileAsync = promisify(execFile);
const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const ROOT_DIR = __dirname;

function resolveWritableDataDir(): string {
  const preferred = path.join(ROOT_DIR, 'studio-data');
  try {
    fs.mkdirSync(preferred, { recursive: true });
    fs.accessSync(preferred, fs.constants.W_OK);
    return preferred;
  } catch {
    const fallback = path.join(os.tmpdir(), 'tonecraft-studio-data');
    fs.mkdirSync(fallback, { recursive: true });
    return fallback;
  }
}

const DATA_DIR = resolveWritableDataDir();
const UPLOADS_DIR = path.join(DATA_DIR, 'uploads');
const OUTPUTS_DIR = path.join(DATA_DIR, 'outputs');
const MEMORIES_DIR = path.join(DATA_DIR, 'memories');
const CHARACTERS_FILE = path.join(DATA_DIR, 'characters.json');
const PROJECTS_FILE = path.join(DATA_DIR, 'projects.json');
const LEDGER_FILE = path.join(DATA_DIR, 'ledger.json');

const PLACEHOLDER_API_KEY = 'MY_GEMINI_API_KEY';

const STARTER_ASSET_URLS = {
  milo: '/src/assets/images/char_milo_bear_1796838946866.jpg',
  pip: '/src/assets/images/char_pip_owl_1796838945823.jpg',
  luna: '/src/assets/images/char_luna_girl_1796838948415.jpg',
  meadow: '/src/assets/images/scene_starry_meadow_1796838947662.jpg',
};

function ensureStorageDirs() {
  for (const dir of [DATA_DIR, UPLOADS_DIR, OUTPUTS_DIR, MEMORIES_DIR]) {
    if (!fs.existsSync(dir)) {
      fs.mkdirSync(dir, { recursive: true });
    }
  }
}

function saveProjectMemoryFile(
  projectId: string,
  projectTitle: string,
  memory: ProjectMemory
): string {
  const safePid = sanitizeId(projectId) || 'project';
  const filename = `${safePid}.md`;
  const filePath = path.join(MEMORIES_DIR, filename);
  const content = [
    `# Project Director Memory: ${projectTitle || safePid}`,
    `- Version: v${memory.version}`,
    `- Updated: ${memory.updatedAt}`,
    '',
    '## World Bible & Visual Rules',
    memory.worldBible || '(Not established yet)',
    '',
    '## Character Continuity & Casting Rules',
    memory.characterContinuity || '(Not established yet)',
    '',
    '## Story Arc Summary',
    memory.storyArcSummary || '(Not established yet)',
    '',
    '## User Directives',
    memory.userDirectives || '(None)',
    '',
    '## Scene-by-Scene Continuity Log',
    memory.sceneContinuityLog || '(No scenes logged yet)',
    '',
  ].join('\n');
  fs.writeFileSync(filePath, content, 'utf-8');
  return `/studio-files/memories/${filename}`;
}

function getThinkingLevelForAgent(model: AgentModelId): ThinkingLevel {
  if (model === 'gemini-3.5-flash-lite') return ThinkingLevel.MINIMAL;
  if (model === 'gemini-4-neon') return ThinkingLevel.MEDIUM;
  return ThinkingLevel.LOW;
}

function readJsonFile<T>(filePath: string, fallback: T): T {
  try {
    if (!fs.existsSync(filePath)) return fallback;
    return JSON.parse(fs.readFileSync(filePath, 'utf-8')) as T;
  } catch {
    return fallback;
  }
}

function writeJsonFile<T>(filePath: string, data: T): void {
  fs.writeFileSync(filePath, JSON.stringify(data, null, 2), 'utf-8');
}

function loadStoredCharacters(): CharacterProfile[] {
  // Never auto-seed starter characters so deleted characters never reappear across reloads or Cloud Run restarts.
  return readJsonFile<CharacterProfile[]>(CHARACTERS_FILE, []);
}

function isGeminiConfigured(): boolean {
  const key = process.env.GEMINI_API_KEY?.trim() || '';
  return key.length > 10 && key !== PLACEHOLDER_API_KEY && !key.startsWith('DUMMY_');
}

let cachedAiKey = '';
let cachedV1Client: GoogleGenAI | null = null;
let cachedBetaClient: GoogleGenAI | null = null;

function requireGeminiApiKey(): string {
  if (!isGeminiConfigured()) {
    const err = new Error(
      'Gemini API key is not configured yet. Add your paid GEMINI_API_KEY in Settings > Secrets to run live AI transcription, character generation, and video generation.'
    ) as Error & { statusCode?: number; code?: string };
    err.statusCode = 503;
    err.code = 'API_KEY_NOT_CONFIGURED';
    throw err;
  }
  const key = process.env.GEMINI_API_KEY!.trim();
  if (key !== cachedAiKey) {
    cachedAiKey = key;
    cachedV1Client = null;
    cachedBetaClient = null;
  }
  return key;
}

function getGeminiClient(): GoogleGenAI {
  const apiKey = requireGeminiApiKey();
  if (!cachedV1Client) {
    cachedV1Client = new GoogleGenAI({
      apiKey,
      httpOptions: {
        headers: {
          'User-Agent': 'aistudio-build',
        },
      },
    });
  }
  return cachedV1Client;
}

// Dedicated v1beta client for models served on v1beta (gemini-omni-1.2-flash, gemini-3.5-transcribe)
// because @google/genai >= 3.0.0 defaults to v1.
function getGeminiBetaClient(): GoogleGenAI {
  const apiKey = requireGeminiApiKey();
  if (!cachedBetaClient) {
    cachedBetaClient = new GoogleGenAI({
      apiKey,
      apiVersion: 'v1beta',
      httpOptions: {
        headers: {
          'User-Agent': 'aistudio-build',
        },
      },
    });
  }
  return cachedBetaClient;
}

async function withRetryOnRateLimit<T>(fn: () => Promise<T>, maxRetries = 2): Promise<T> {
  let lastErr: unknown;
  for (let attempt = 0; attempt <= maxRetries; attempt++) {
    try {
      return await fn();
    } catch (err) {
      lastErr = err;
      const e = err as { status?: number; message?: string };
      const msg = e?.message || String(err);
      const isRateLimit = e?.status === 429 || msg.includes('RESOURCE_EXHAUSTED');
      if (!isRateLimit || attempt === maxRetries) {
        throw err;
      }
      const delayMs = 3000 * Math.pow(2, attempt);
      await new Promise((resolve) => setTimeout(resolve, delayMs));
    }
  }
  throw lastErr;
}

function appendLedger(entry: Omit<CreditLedgerEntry, 'id' | 'createdAt'>): CreditLedgerEntry {
  const ledger = readJsonFile<CreditLedgerEntry[]>(LEDGER_FILE, []);
  const item: CreditLedgerEntry = {
    ...entry,
    id: `led_${crypto.randomBytes(5).toString('hex')}`,
    createdAt: new Date().toISOString(),
  };
  ledger.unshift(item);
  writeJsonFile(LEDGER_FILE, ledger.slice(0, 200));
  return item;
}

function resolveLocalAssetPath(assetUrl: string): string | null {
  if (!assetUrl) return null;
  if (assetUrl.startsWith('/studio-files/')) {
    const rel = assetUrl.replace(/^\/studio-files\//, '');
    const resolved = path.resolve(DATA_DIR, rel);
    if (resolved.startsWith(DATA_DIR) && fs.existsSync(resolved)) return resolved;
  }
  if (assetUrl.startsWith('/src/assets/')) {
    const rel = assetUrl.replace(/^\//, '');
    const resolved = path.resolve(ROOT_DIR, rel);
    if (resolved.startsWith(path.join(ROOT_DIR, 'src', 'assets')) && fs.existsSync(resolved)) {
      return resolved;
    }
  }
  return null;
}

function guessImageMime(filePath: string): string {
  const ext = path.extname(filePath).toLowerCase();
  if (ext === '.png') return 'image/png';
  if (ext === '.webp') return 'image/webp';
  return 'image/jpeg';
}

async function checkFfmpeg(): Promise<boolean> {
  try {
    await execFileAsync('ffmpeg', ['-version']);
    return true;
  } catch {
    return false;
  }
}

async function probeAudio(filePath: string): Promise<{
  durationSec: number;
  sampleRate: number;
  channels: number;
}> {
  try {
    const { stdout } = await execFileAsync('ffprobe', [
      '-v',
      'error',
      '-show_entries',
      'format=duration:stream=sample_rate,channels',
      '-of',
      'json',
      filePath,
    ]);
    const parsed = JSON.parse(stdout);
    const duration = Number(parsed?.format?.duration) || 30;
    const audioStream = (parsed?.streams || [])[0] || {};
    return {
      durationSec: Math.max(3, Math.round(duration * 10) / 10),
      sampleRate: Number(audioStream.sample_rate) || 44100,
      channels: Number(audioStream.channels) || 2,
    };
  } catch {
    return { durationSec: 32, sampleRate: 44100, channels: 2 };
  }
}

/**
 * Generates a warm, pleasant 32-second music-box WAV melody of Twinkle, Twinkle Little Star
 * so users can test real audio scrubbing, timeline sync, and FFmpeg assembly immediately.
 */
function synthesizeSampleLullabyWav(targetPath: string): number {
  const sampleRate = 22050;
  const totalSeconds = 32;
  const totalSamples = sampleRate * totalSeconds;
  const buffer = Buffer.alloc(44 + totalSamples * 2);

  // WAV Header (16-bit mono PCM)
  buffer.write('RIFF', 0);
  buffer.writeUInt32LE(36 + totalSamples * 2, 4);
  buffer.write('WAVE', 8);
  buffer.write('fmt ', 12);
  buffer.writeUInt32LE(16, 16);
  buffer.writeUInt16LE(1, 20); // PCM
  buffer.writeUInt16LE(1, 22); // Mono
  buffer.writeUInt32LE(sampleRate, 24);
  buffer.writeUInt32LE(sampleRate * 2, 28);
  buffer.writeUInt16LE(2, 32);
  buffer.writeUInt16LE(16, 34);
  buffer.write('data', 36);
  buffer.writeUInt32LE(totalSamples * 2, 40);

  // Notes in Hz (C4 major lullaby)
  const C4 = 261.63;
  const D4 = 293.66;
  const E4 = 329.63;
  const F4 = 349.23;
  const G4 = 392.0;
  const A4 = 440.0;

  // 4 phrases x 8 seconds = 32 seconds
  const phraseA: Array<[number, number]> = [
    [C4, 0.5], [C4, 0.5], [G4, 0.5], [G4, 0.5], [A4, 0.5], [A4, 0.5], [G4, 1.0],
    [F4, 0.5], [F4, 0.5], [E4, 0.5], [E4, 0.5], [D4, 0.5], [D4, 0.5], [C4, 1.0],
  ];
  const phraseB: Array<[number, number]> = [
    [G4, 0.5], [G4, 0.5], [F4, 0.5], [F4, 0.5], [E4, 0.5], [E4, 0.5], [D4, 1.0],
    [G4, 0.5], [G4, 0.5], [F4, 0.5], [F4, 0.5], [E4, 0.5], [E4, 0.5], [D4, 1.0],
  ];
  const score = [...phraseA, ...phraseB, ...phraseA, ...phraseA]; // 32s total

  const pcm = new Float32Array(totalSamples);
  let cursor = 0;
  for (const [freq, dur] of score) {
    const startIdx = Math.floor(cursor * sampleRate);
    const len = Math.floor(dur * sampleRate);
    for (let i = 0; i < len && startIdx + i < totalSamples; i++) {
      const t = i / sampleRate;
      const env = Math.min(1, t / 0.025) * Math.exp(-t * 3.1);
      // Warm celesta/music-box timbre (fundamental + soft octave harmonic)
      const val =
        (Math.sin(2 * Math.PI * freq * t) * 0.65 +
          Math.sin(2 * Math.PI * freq * 2 * t) * 0.22 +
          Math.sin(2 * Math.PI * (freq * 0.5) * t) * 0.13) *
        env *
        0.55;
      pcm[startIdx + i] += val;
    }
    cursor += dur;
  }

  for (let i = 0; i < totalSamples; i++) {
    const clamped = Math.max(-1, Math.min(1, pcm[i]));
    buffer.writeInt16LE(Math.round(clamped * 32767), 44 + i * 2);
  }

  fs.writeFileSync(targetPath, buffer);
  return totalSeconds;
}

function buildSampleTwinkleScenes(castIds: string[]): ScenePlan[] {
  const lead = castIds[0] || 'char_luna';
  const coStar = castIds[1] || 'char_milo';
  const sidekick = castIds[2] || 'char_pip';

  return [
    {
      id: 'scene_1',
      index: 1,
      title: 'Opening Starry Hilltop Chorus',
      startSec: 0,
      endSec: 8,
      durationSec: 8,
      lyrics: 'Twinkle, twinkle, little star, how I wonder what you are.',
      sectionType: 'Chorus',
      characterIds: [lead, coStar],
      singingCharacterId: lead,
      lipSyncIntensity: 'full_singing',
      visualPrompt:
        'Luna stands on the glowing twilight hilltop meadow looking up at the crescent moon, happily singing toward camera while Milo the Bear sways gently beside the wooden lantern fence.',
      cameraMotion: 'Slow warm push-in medium shot to singing close-up',
      isRecommendedShort: true,
      shortReason: 'Primary melodic hook with hero singing close-up (ideal 0-8s Shorts opener)',
      includeInShort: true,
      reuseSourceSceneId: null,
      clip16x9Url: null,
      clip9x16Url: null,
      status16x9: 'pending',
      status9x16: 'pending',
    },
    {
      id: 'scene_2',
      index: 2,
      title: 'Diamond in the Night Sky',
      startSec: 8,
      endSec: 16,
      durationSec: 8,
      lyrics: 'Up above the world so high, like a diamond in the sky.',
      sectionType: 'Verse',
      characterIds: [lead, sidekick],
      singingCharacterId: lead,
      lipSyncIntensity: 'full_singing',
      visualPrompt:
        'Pip the Owl flutters down onto a lantern post as golden fireflies form a sparkling diamond above them; Luna points upward while singing clearly in sync.',
      cameraMotion: 'Gentle crane tilt upward following Pip and the glowing starlight',
      isRecommendedShort: true,
      shortReason: 'High-retention visual payoff with sparkling motion for YouTube Shorts',
      includeInShort: true,
      reuseSourceSceneId: null,
      clip16x9Url: null,
      clip9x16Url: null,
      status16x9: 'pending',
      status9x16: 'pending',
    },
    {
      id: 'scene_3',
      index: 3,
      title: 'Chorus Reprise — Friends Together',
      startSec: 16,
      endSec: 24,
      durationSec: 8,
      lyrics: 'Twinkle, twinkle, little star, how I wonder what you are.',
      sectionType: 'Chorus',
      characterIds: [lead, coStar],
      singingCharacterId: lead,
      lipSyncIntensity: 'full_singing',
      visualPrompt:
        'Identical chorus section — marked to reuse Scene 1 clip automatically to save generation credits while staying lip-sync locked.',
      cameraMotion: 'Matches Scene 1 chorus framing',
      isRecommendedShort: false,
      shortReason: 'Repeated chorus already covered by Scene 1 in Shorts highlight',
      includeInShort: false,
      reuseSourceSceneId: 'scene_1',
      clip16x9Url: null,
      clip9x16Url: null,
      status16x9: 'pending',
      status9x16: 'pending',
    },
    {
      id: 'scene_4',
      index: 4,
      title: 'Cozy Goodnight Finale',
      startSec: 24,
      endSec: 32,
      durationSec: 8,
      lyrics: 'Shine so bright throughout the night, little star of golden light.',
      sectionType: 'Outro',
      characterIds: [lead, coStar, sidekick],
      singingCharacterId: coStar,
      lipSyncIntensity: 'gentle_hum',
      visualPrompt:
        'Luna, Milo the Bear, and Pip the Owl wave warmly under the glowing moonlit meadow as golden lanterns shimmer and stars softly twinkle.',
      cameraMotion: 'Slow gentle pullback revealing the cozy village lights below',
      isRecommendedShort: false,
      shortReason: 'Calm outro better suited for full 16:9 long video',
      includeInShort: false,
      reuseSourceSceneId: null,
      clip16x9Url: null,
      clip9x16Url: null,
      status16x9: 'pending',
      status9x16: 'pending',
    },
  ];
}

function buildLocalBeatGridScenes(
  durationSec: number,
  concept: string,
  castCharacters: CharacterProfile[],
  vocalMode: VocalMode = 'mixed'
): ScenePlan[] {
  const safeDuration = Math.max(6, Math.round(durationSec));
  // Aim for optimal 8s-12s clips to minimize Gemini Omni Flash calls & maximize visual flow
  const targetChunk = safeDuration <= 24 ? 8 : safeDuration <= 60 ? 10 : 12;
  const count = Math.max(1, Math.round(safeDuration / targetChunk));
  const castIds = castCharacters.map((c) => c.id);
  const lead = castIds[0] || '';
  const coStar = castIds[1] || lead;
  const leadSinger = castCharacters.find((c) => c.role === 'Lead Singer');
  const useOffscreenAction =
    vocalMode === 'offscreen_singer' || (vocalMode === 'mixed' && !leadSinger);
  const activeSingerId = useOffscreenAction ? null : leadSinger?.id || lead || null;

  const scenes: ScenePlan[] = [];
  let cursor = 0;

  for (let i = 0; i < count; i++) {
    const remaining = safeDuration - cursor;
    const scenesLeft = count - i;
    const rawDur = Math.round(remaining / scenesLeft);
    const dur = Math.max(3, Math.min(15, rawDur));
    const end = i === count - 1 ? Math.min(cursor + 15, safeDuration) : cursor + dur;
    const actualDur = Math.max(3, Math.min(15, Math.round(end - cursor)));
    const isHook = i === 0 || i === 1;
    const sectionType: ScenePlan['sectionType'] =
      i === 0 ? 'Chorus' : i === count - 1 ? 'Outro' : i % 2 === 1 ? 'Verse' : 'Chorus';

    const sceneCharIds =
      castIds.length === 0
        ? []
        : i % 2 === 0
          ? [lead, ...(coStar && coStar !== lead ? [coStar] : [])]
          : castIds.slice(0, 3);

    scenes.push({
      id: `scene_${i + 1}`,
      index: i + 1,
      title:
        i === 0
          ? 'Opening Hook & Main Cast Intro'
          : i === count - 1
            ? 'Closing Chorus & Goodnight Wave'
            : `${sectionType} Beat ${i + 1}`,
      startSec: cursor,
      endSec: cursor + actualDur,
      durationSec: actualDur,
      lyrics: `[Enter or adjust nursery rhyme lyrics for ${cursor}s–${cursor + actualDur}s]`,
      ideationNotes: '',
      sectionType,
      characterIds: sceneCharIds,
      singingCharacterId: activeSingerId,
      lipSyncIntensity: useOffscreenAction
        ? 'action_response'
        : i === count - 1
          ? 'gentle_hum'
          : 'full_singing',
      visualPrompt: useOffscreenAction
        ? `${concept || 'Warm storybook nursery rhyme scene'} — Scene ${i + 1} with characters performing playful physical actions and reacting expressively to the off-screen rhyme.`
        : `${concept || 'Warm storybook nursery rhyme scene'} — Scene ${i + 1} featuring expressive performance and playful movement synced to the beat.`,
      cameraMotion: i % 2 === 0 ? 'Gentle push-in medium close-up' : 'Smooth storybook pan',
      extendPreviousScene: false,
      draftFrameUrl: null,
      draftFrameStatus: 'idle',
      draftFrameModel: null,
      finalFrameUrl: null,
      finalFrameStatus: 'idle',
      finalFrameModel: null,
      finalFrameSize: null,
      repromptHistoryCount: 0,
      videoInteractionId16x9: null,
      videoInteractionId9x16: null,
      isRecommendedShort: isHook,
      shortReason: isHook
        ? 'High-energy opening hook ideal for 9:16 YouTube Shorts retention'
        : 'Best kept for full 16:9 YouTube Long video',
      includeInShort: isHook,
      reuseSourceSceneId: null,
      clip16x9Url: null,
      clip9x16Url: null,
      status16x9: 'pending',
      status9x16: 'pending',
    });
    cursor += actualDur;
  }

  return scenes;
}

function formatSrtTime(sec: number): string {
  const safe = Math.max(0, sec);
  const h = Math.floor(safe / 3600);
  const m = Math.floor((safe % 3600) / 60);
  const s = Math.floor(safe % 60);
  const ms = Math.round((safe - Math.floor(safe)) * 1000);
  return `${String(h).padStart(2, '0')}:${String(m).padStart(2, '0')}:${String(s).padStart(
    2,
    '0'
  )},${String(ms).padStart(3, '0')}`;
}

function sanitizeId(raw: string): string {
  return raw.replace(/[^a-zA-Z0-9_-]/g, '');
}

function formatApiError(err: unknown): { status: number; message: string; code?: string } {
  const e = err as { statusCode?: number; status?: number; code?: string; message?: string };
  if (e?.code === 'API_KEY_NOT_CONFIGURED') {
    return { status: 503, message: e.message || 'API key not configured.', code: e.code };
  }
  const msg = e?.message || 'Unexpected studio server error.';
  if (msg.includes('API_KEY_INVALID') || msg.includes('PERMISSION_DENIED') || e?.status === 403) {
    return {
      status: 403,
      message:
        'Gemini API key was rejected (403/invalid). Please check your billing-enabled GEMINI_API_KEY in Settings > Secrets.',
      code: 'API_KEY_INVALID',
    };
  }
  if (msg.includes('RESOURCE_EXHAUSTED') || e?.status === 429) {
    return {
      status: 429,
      message:
        'Gemini API quota limit reached (429). Upgrade to a paid tier key in Settings > Secrets or lower clip resolution.',
      code: 'RESOURCE_EXHAUSTED',
    };
  }
  return { status: e?.statusCode || 500, message: msg };
}

async function startServer() {
  ensureStorageDirs();

  const app = express();
  app.use(express.json({ limit: '25mb' }));
  app.use('/studio-files', express.static(DATA_DIR));
  app.use('/src/assets/images', express.static(path.join(ROOT_DIR, 'src', 'assets', 'images')));

  const storage = multer.diskStorage({
    destination: (_req, _file, cb) => cb(null, UPLOADS_DIR),
    filename: (_req, file, cb) => {
      const ext = path.extname(file.originalname || '').toLowerCase() || '.bin';
      const safeExt = ext.replace(/[^a-z0-9.]/g, '') || '.bin';
      cb(null, `${Date.now()}_${crypto.randomBytes(4).toString('hex')}${safeExt}`);
    },
  });

  const uploadImage = multer({
    storage,
    limits: { fileSize: 25 * 1024 * 1024 },
    fileFilter: (_req, file, cb) => {
      if (
        file.mimetype.startsWith('image/') ||
        /\.(png|jpe?g|webp|gif|bmp|avif|heic|heif)$/i.test(file.originalname || '')
      ) {
        cb(null, true);
      } else {
        cb(new Error('Only image files (PNG, JPG, WebP, GIF, AVIF) are allowed for character references.'));
      }
    },
  });

  const handleImageUpload = (
    req: express.Request,
    res: express.Response,
    next: express.NextFunction
  ) => {
    const contentType = req.headers['content-type'] || '';
    if (!contentType.includes('multipart/form-data')) {
      return next();
    }
    uploadImage.array('images', 4)(req, res, (err) => {
      if (err) {
        const message =
          err instanceof multer.MulterError && err.code === 'LIMIT_FILE_SIZE'
            ? 'Character image exceeds the 25 MB limit. Please upload a smaller image.'
            : err instanceof Error
              ? err.message
              : 'Image upload failed.';
        return res.status(400).json({ error: message });
      }
      next();
    });
  };

  const uploadAudio = multer({
    storage,
    limits: { fileSize: 60 * 1024 * 1024 },
    fileFilter: (_req, file, cb) => {
      if (
        file.mimetype.startsWith('audio/') ||
        /\.(mp3|wav|m4a|ogg|aac|flac|webm)$/i.test(file.originalname || '')
      ) {
        cb(null, true);
      } else {
        cb(new Error('Only audio files (MP3, WAV, M4A, OGG, WebM) are allowed.'));
      }
    },
  });

  // 1. Studio status
  app.get('/api/status', async (_req, res) => {
    const ffmpegAvailable = await checkFfmpeg();
    res.json({
      geminiConfigured: isGeminiConfigured(),
      ffmpegAvailable,
      models: {
        agent: DEFAULT_AGENT_MODEL,
        transcription: 'gemini-3.5-transcribe',
        planner: DEFAULT_AGENT_MODEL,
        draftImage: DEFAULT_DRAFT_IMAGE_MODEL,
        image: DEFAULT_IMAGE_MODEL,
        video: DEFAULT_VIDEO_MODEL,
      },
    });
  });

  // 2. Reusable Character Vault CRUD
  app.get('/api/characters', (_req, res) => {
    const chars = loadStoredCharacters();
    res.json({ characters: chars });
  });

  app.post('/api/characters', handleImageUpload, (req, res) => {
    try {
      const files = (req.files as Express.Multer.File[]) || [];
      const name = String(req.body.name || '').trim();
      const role = String(req.body.role || 'Action Performer') as CharacterProfile['role'];
      const styleDna = String(req.body.styleDna || '').trim();
      const lipSyncStyle = String(
        req.body.lipSyncStyle ||
          'Expressive actions, playful gestures, and clear reactions responding to the rhyme.'
      ).trim();
      const accentColor = String(req.body.accentColor || '#2563EB').trim();
      const source = (String(req.body.source || 'uploaded') as CharacterProfile['source']);
      const rawProjectId =
        req.body.projectId !== undefined && req.body.projectId !== null
          ? String(req.body.projectId).trim()
          : '';
      const projectId = rawProjectId ? sanitizeId(rawProjectId) : null;

      if (!name) {
        return res.status(400).json({ error: 'Character name is required.' });
      }

      const imageUrls = files.map((f) => `/studio-files/uploads/${f.filename}`);
      if (imageUrls.length === 0 && req.body.existingImageUrl) {
        imageUrls.push(String(req.body.existingImageUrl));
      }

      if (imageUrls.length === 0 && !styleDna) {
        return res
          .status(400)
          .json({ error: 'Provide either a character reference image or a written description.' });
      }

      const characters = loadStoredCharacters();
      const newChar: CharacterProfile = {
        id: `char_${crypto.randomBytes(5).toString('hex')}`,
        projectId,
        name,
        role,
        source,
        styleDna:
          styleDna ||
          `Consistent storybook character ${name}, matching the uploaded reference image outfit, face proportions, and textures across all scenes.`,
        lipSyncStyle,
        accentColor,
        referenceImages: imageUrls,
        usedInProjects: 0,
        createdAt: new Date().toISOString(),
      };
      characters.unshift(newChar);
      writeJsonFile(CHARACTERS_FILE, characters);
      res.status(201).json({ character: newChar });
    } catch (err) {
      const formatted = formatApiError(err);
      res.status(formatted.status).json({ error: formatted.message });
    }
  });

  app.patch('/api/characters/:id', handleImageUpload, (req, res) => {
    try {
      const id = sanitizeId(req.params.id);
      if (!id) return res.status(400).json({ error: 'Invalid character id.' });

      const characters = loadStoredCharacters();
      const idx = characters.findIndex((c) => c.id === id);
      const current = idx >= 0 ? characters[idx] : null;

      const files = (req.files as Express.Multer.File[]) || [];
      const addedImages = files.map((f) => `/studio-files/uploads/${f.filename}`);

      const nextProjectId =
        req.body.projectId !== undefined
          ? req.body.projectId && String(req.body.projectId).trim() !== '' && String(req.body.projectId) !== 'null'
            ? sanitizeId(String(req.body.projectId))
            : null
          : current?.projectId ?? null;

      let baseImages: string[] = current?.referenceImages || [];
      if (req.body.referenceImages !== undefined) {
        if (Array.isArray(req.body.referenceImages)) {
          baseImages = req.body.referenceImages.filter((u: unknown): u is string => typeof u === 'string' && u.length > 0);
        } else if (typeof req.body.referenceImages === 'string') {
          try {
            const parsed = JSON.parse(req.body.referenceImages);
            if (Array.isArray(parsed)) {
              baseImages = parsed.filter((u: unknown): u is string => typeof u === 'string' && u.length > 0);
            }
          } catch {
            // Ignore malformed JSON and fall back to existing images
          }
        }
      }

      const mergedImages = [...baseImages, ...addedImages].slice(0, 4);
      const nextName =
        req.body.name !== undefined ? String(req.body.name).trim() : current?.name || '';
      if (!nextName) {
        return res.status(400).json({ error: 'Character name is required.' });
      }

      const nextStyleDna =
        req.body.styleDna !== undefined ? String(req.body.styleDna).trim() : current?.styleDna || '';
      if (mergedImages.length === 0 && !nextStyleDna) {
        return res
          .status(400)
          .json({ error: 'Provide either a character reference image or a visual description.' });
      }

      const updated: CharacterProfile = {
        id,
        projectId: nextProjectId,
        name: nextName,
        role: req.body.role
          ? (String(req.body.role) as CharacterProfile['role'])
          : current?.role || 'Action Performer',
        source:
          current?.source ||
          ((req.body.source ? String(req.body.source) : 'uploaded') as CharacterProfile['source']),
        styleDna:
          nextStyleDna ||
          `Consistent storybook character ${nextName}, matching the reference image outfit, face proportions, and textures across all scenes.`,
        lipSyncStyle:
          req.body.lipSyncStyle !== undefined
            ? String(req.body.lipSyncStyle).trim()
            : current?.lipSyncStyle ||
              'Expressive actions, playful gestures, and clear reactions responding to the rhyme.',
        accentColor: req.body.accentColor
          ? String(req.body.accentColor)
          : current?.accentColor || '#2563EB',
        referenceImages: mergedImages,
        usedInProjects:
          current?.usedInProjects ??
          (Number.isFinite(Number(req.body.usedInProjects))
            ? Number(req.body.usedInProjects)
            : 0),
        createdAt: current?.createdAt || (req.body.createdAt ? String(req.body.createdAt) : new Date().toISOString()),
      };

      if (idx >= 0) {
        characters[idx] = updated;
      } else {
        characters.unshift(updated);
      }
      writeJsonFile(CHARACTERS_FILE, characters);
      res.json({ character: updated });
    } catch (err) {
      const formatted = formatApiError(err);
      res.status(formatted.status).json({ error: formatted.message });
    }
  });

  app.delete('/api/characters/:id', (req, res) => {
    const id = sanitizeId(req.params.id);
    const characters = loadStoredCharacters();
    const filtered = characters.filter((c) => c.id !== id && c.id !== req.params.id);
    writeJsonFile(CHARACTERS_FILE, filtered);
    res.json({ ok: true });
  });

  // 3. AI Custom Character Generator (Selectable Gemini Image Models)
  app.post('/api/characters/generate', async (req, res) => {
    try {
      const ai = getGeminiClient();
      const {
        name,
        role,
        prompt,
        lipSyncStyle,
        quality,
        imageModel,
        imageSize,
        projectId,
        projectTitle,
      } = req.body as {
        name?: string;
        role?: CharacterProfile['role'];
        prompt?: string;
        lipSyncStyle?: string;
        quality?: 'fast' | 'pro';
        imageModel?: ImageModelId;
        imageSize?: ImageResolution;
        projectId?: string | null;
        projectTitle?: string;
      };

      if (!name?.trim() || !prompt?.trim()) {
        return res.status(400).json({ error: 'Character name and visual description are required.' });
      }

      const selectedModel: ImageModelId = isValidImageModel(imageModel)
        ? imageModel
        : quality === 'pro'
          ? 'gemini-nano-banana-3'
          : DEFAULT_IMAGE_MODEL;

      const supportsResolution =
        selectedModel === 'gemini-3-pro-image' || selectedModel === 'gemini-nano-banana-3';
      const selectedSize: ImageResolution =
        supportsResolution && isValidImageResolution(imageSize) ? imageSize : DEFAULT_IMAGE_SIZE;

      const fullPrompt = `Children's animation production character reference portrait, front-facing character sheet pose on a clean neutral light-gray studio backdrop, crisp consistent details for multi-scene video continuity, no text, no watermark: ${prompt.trim()}`;

      const imageConfig: { aspectRatio: string; imageSize?: ImageResolution } = {
        aspectRatio: '1:1',
      };
      if (supportsResolution) {
        imageConfig.imageSize = selectedSize;
      }

      const response = await withRetryOnRateLimit(() =>
        ai.models.generateContent({
          model: selectedModel,
          contents: {
            parts: [{ text: fullPrompt }],
          },
          config: {
            imageConfig,
          },
        })
      );

      let outData: string | null = null;
      let outMime = 'image/png';
      for (const part of response.candidates?.[0]?.content?.parts ?? []) {
        if ((part as { thought?: boolean }).thought) continue;
        if (part.inlineData?.data) {
          outData = part.inlineData.data;
          outMime = part.inlineData.mimeType || 'image/png';
          break;
        }
      }

      if (!outData) {
        return res.status(502).json({ error: 'Image model did not return an image asset.' });
      }

      const ext = outMime.includes('png') ? '.png' : outMime.includes('webp') ? '.webp' : '.jpg';
      const filename = `char_ai_${Date.now()}_${crypto.randomBytes(3).toString('hex')}${ext}`;
      fs.writeFileSync(path.join(UPLOADS_DIR, filename), Buffer.from(outData, 'base64'));

      const scopedProjectId = projectId ? sanitizeId(String(projectId)) : null;
      const characters = loadStoredCharacters();
      const created: CharacterProfile = {
        id: `char_${crypto.randomBytes(5).toString('hex')}`,
        projectId: scopedProjectId,
        name: name.trim(),
        role: role || 'Action Performer',
        source: 'ai_generated',
        styleDna: prompt.trim(),
        lipSyncStyle:
          lipSyncStyle?.trim() ||
          'Expressive actions, playful gestures, and clear reactions responding to the rhyme.',
        accentColor: '#2563EB',
        referenceImages: [`/studio-files/uploads/${filename}`],
        usedInProjects: 0,
        createdAt: new Date().toISOString(),
      };

      characters.unshift(created);
      writeJsonFile(CHARACTERS_FILE, characters);

      const credits = getImageModelCredits(selectedModel, selectedSize);
      appendLedger({
        projectId: scopedProjectId || 'vault',
        projectTitle: scopedProjectId ? projectTitle || 'Project Character' : 'Global Character Vault',
        action: `Generated ${scopedProjectId ? 'project' : 'global'} character "${created.name}" (${selectedSize})`,
        model: selectedModel,
        credits,
        estimatedUsd: Number((credits * CREDIT_RATES.usdPerCredit).toFixed(2)),
      });

      res.status(201).json({ character: created, modelUsed: selectedModel, imageSize: selectedSize });
    } catch (err) {
      const formatted = formatApiError(err);
      res.status(formatted.status).json({ error: formatted.message, code: formatted.code });
    }
  });

  // 4. Audio upload & sample audio creation
  app.post(
    '/api/audio/upload',
    (req, res, next) => {
      uploadAudio.single('audio')(req, res, (err) => {
        if (err) {
          const message =
            err instanceof multer.MulterError && err.code === 'LIMIT_FILE_SIZE'
              ? 'Audio file exceeds the 60 MB limit.'
              : err instanceof Error
                ? err.message
                : 'Audio upload failed.';
          return res.status(400).json({ error: message });
        }
        next();
      });
    },
    async (req, res) => {
    try {
      const file = req.file;
      if (!file) return res.status(400).json({ error: 'Audio file is required.' });

      const meta = await probeAudio(file.path);
      const asset: AudioAsset = {
        id: `aud_${crypto.randomBytes(5).toString('hex')}`,
        filename: file.filename,
        originalName: file.originalname || file.filename,
        url: `/studio-files/uploads/${file.filename}`,
        durationSec: meta.durationSec,
        sampleRate: meta.sampleRate,
        channels: meta.channels,
        mimeType: file.mimetype || 'audio/mpeg',
      };
      res.status(201).json({ audio: asset });
    } catch (err) {
      const formatted = formatApiError(err);
      res.status(formatted.status).json({ error: formatted.message });
    }
  });

  app.post('/api/audio/sample', (_req, res) => {
    try {
      const filename = 'sample_twinkle_lullaby.wav';
      const targetPath = path.join(UPLOADS_DIR, filename);
      const durationSec = synthesizeSampleLullabyWav(targetPath);

      const asset: AudioAsset = {
        id: 'aud_sample_twinkle',
        filename,
        originalName: 'Twinkle_Twinkle_Little_Star_Master.wav',
        url: `/studio-files/uploads/${filename}`,
        durationSec,
        sampleRate: 22050,
        channels: 1,
        mimeType: 'audio/wav',
        isSample: true,
      };
      res.status(201).json({ audio: asset });
    } catch (err) {
      const formatted = formatApiError(err);
      res.status(formatted.status).json({ error: formatted.message });
    }
  });

  // 5. Projects CRUD
  app.get('/api/projects', (_req, res) => {
    const projects = readJsonFile<StudioProject[]>(PROJECTS_FILE, []);
    res.json({ projects });
  });

  app.post('/api/projects', (req, res) => {
    const projects = readJsonFile<StudioProject[]>(PROJECTS_FILE, []);
    const payload = req.body as Partial<StudioProject>;
    const now = new Date().toISOString();
    const project: StudioProject = {
      id: payload.id ? sanitizeId(payload.id) : `proj_${crypto.randomBytes(5).toString('hex')}`,
      title: payload.title?.trim() || 'Untitled Nursery Rhyme',
      concept: payload.concept || '',
      visualStyle: payload.visualStyle || '3D Stop-Motion Felt Storybook',
      targetAge: payload.targetAge || 'Toddlers 2–5 yrs',
      audio: payload.audio || null,
      castCharacterIds: payload.castCharacterIds || [],
      scenes: payload.scenes || [],
      deliverables: payload.deliverables || {
        generate16x9: true,
        generate9x16: true,
        shortsMode: 'reframe_highlights',
        resolution: DEFAULT_VIDEO_RESOLUTION,
        upscaleTo1080pWithFfmpeg: true,
        burnSubtitles: true,
        enableChorusReuse: true,
        imageModel: DEFAULT_IMAGE_MODEL,
        imageSize: DEFAULT_IMAGE_SIZE,
        videoModel: DEFAULT_VIDEO_MODEL,
      },
      approvedForGeneration: Boolean(payload.approvedForGeneration),
      approvedAt: payload.approvedAt || null,
      outputs: payload.outputs || {},
      createdAt: payload.createdAt || now,
      updatedAt: now,
    };

    const existingIdx = projects.findIndex((p) => p.id === project.id);
    if (existingIdx >= 0) {
      projects[existingIdx] = project;
    } else {
      projects.unshift(project);
    }
    writeJsonFile(PROJECTS_FILE, projects);
    res.status(201).json({ project });
  });

  app.put('/api/projects/:id', (req, res) => {
    const id = sanitizeId(req.params.id);
    const projects = readJsonFile<StudioProject[]>(PROJECTS_FILE, []);
    const idx = projects.findIndex((p) => p.id === id);
    const existing = idx >= 0 ? projects[idx] : null;
    const now = new Date().toISOString();
    const incomingBody = req.body || {};

    // Safety guard: never wipe non-empty scenes/clips on disk with an empty array from a stale client load
    const incomingScenes = Array.isArray(incomingBody.scenes) ? incomingBody.scenes : null;
    const shouldPreserveExistingScenes =
      existing &&
      Array.isArray(existing.scenes) &&
      existing.scenes.length > 0 &&
      (!incomingScenes || incomingScenes.length === 0) &&
      !incomingBody.allowClearScenes;

    const updated: StudioProject = {
      ...(existing || {}),
      ...incomingBody,
      id,
      scenes: shouldPreserveExistingScenes ? existing.scenes : (incomingScenes ?? existing?.scenes ?? []),
      agentMemory: incomingBody.agentMemory || existing?.agentMemory || null,
      approvedForGeneration: shouldPreserveExistingScenes
        ? Boolean(existing.approvedForGeneration || incomingBody.approvedForGeneration)
        : Boolean(incomingBody.approvedForGeneration),
      updatedAt: now,
    };
    if (idx >= 0) projects[idx] = updated;
    else projects.unshift(updated);

    writeJsonFile(PROJECTS_FILE, projects);
    res.json({ project: updated });
  });

  app.delete('/api/projects/:id', (req, res) => {
    const rawId = String(req.params.id || '');
    const id = sanitizeId(rawId);
    const projects = readJsonFile<StudioProject[]>(PROJECTS_FILE, []);
    const filtered = projects.filter((p) => p.id !== id && p.id !== rawId);
    writeJsonFile(PROJECTS_FILE, filtered);
    res.json({ ok: true, deletedId: id, remaining: filtered.length });
  });

  // 5B. Local Media Recovery — scans studio-data/projects.json + studio-data/outputs for existing scenes, clips & frames
  app.get('/api/projects/:id/local-media', (req, res) => {
    try {
      const id = sanitizeId(req.params.id);
      const localProjects = readJsonFile<StudioProject[]>(PROJECTS_FILE, []);
      const localProj = localProjects.find((p) => p.id === id) || null;

      type SceneMediaRecovery = {
        clip16x9Url?: string;
        clip9x16Url?: string;
        finalFrameUrl?: string;
        draftFrameUrl?: string;
        videoInteractionId16x9?: string;
        videoInteractionId9x16?: string;
      };

      const scenesById: Record<string, SceneMediaRecovery> = {};
      const ensureEntry = (sceneId: string) => {
        if (!scenesById[sceneId]) scenesById[sceneId] = {};
        return scenesById[sceneId];
      };

      // 1. Pull verified URLs + videoInteractionIds from local projects.json
      if (localProj && Array.isArray(localProj.scenes)) {
        const localById = new Map(localProj.scenes.map((s) => [s.id, s]));
        for (const sc of localProj.scenes) {
          const entry = ensureEntry(sc.id);
          const sourceSc = sc.reuseSourceSceneId ? localById.get(sc.reuseSourceSceneId) || null : null;
          const effClip16x9 = sc.clip16x9Url || sourceSc?.clip16x9Url || null;
          const effClip9x16 = sc.clip9x16Url || sourceSc?.clip9x16Url || null;
          const effVidId16x9 = sc.videoInteractionId16x9 || sourceSc?.videoInteractionId16x9 || null;
          const effVidId9x16 = sc.videoInteractionId9x16 || sourceSc?.videoInteractionId9x16 || null;

          if (effClip16x9 && resolveLocalAssetPath(effClip16x9)) {
            entry.clip16x9Url = effClip16x9;
          }
          if (effClip9x16 && resolveLocalAssetPath(effClip9x16)) {
            entry.clip9x16Url = effClip9x16;
          }
          if (sc.finalFrameUrl && resolveLocalAssetPath(sc.finalFrameUrl)) {
            entry.finalFrameUrl = sc.finalFrameUrl;
          }
          if (sc.draftFrameUrl && resolveLocalAssetPath(sc.draftFrameUrl)) {
            entry.draftFrameUrl = sc.draftFrameUrl;
          }
          if (effVidId16x9) {
            entry.videoInteractionId16x9 = effVidId16x9;
          }
          if (effVidId9x16) {
            entry.videoInteractionId9x16 = effVidId9x16;
          }
        }
      }

      // 2. Also scan studio-data/outputs/ directly for any clip/frame files matching `${id}_${sceneId}_...`
      if (fs.existsSync(OUTPUTS_DIR)) {
        const prefix = `${id}_`;
        const files = fs
          .readdirSync(OUTPUTS_DIR)
          .filter((f) => f.startsWith(prefix))
          .map((f) => {
            const full = path.join(OUTPUTS_DIR, f);
            const stat = fs.statSync(full);
            return { name: f, mtimeMs: stat.mtimeMs, size: stat.size };
          })
          .filter((f) => f.size > 0)
          .sort((a, b) => a.mtimeMs - b.mtimeMs); // oldest -> newest so latest wins

        const clipRe = new RegExp(`^${id}_(scene_\\d+)_(16x9|9x16)_.*\\.mp4$`);
        const frameRe = new RegExp(`^${id}_(scene_\\d+)_(draft|final)_.*\\.(jpg|jpeg|png|webp)$`);

        for (const f of files) {
          const url = `/studio-files/outputs/${f.name}`;
          const clipMatch = f.name.match(clipRe);
          if (clipMatch) {
            const [, sceneId, ratio] = clipMatch;
            const entry = ensureEntry(sceneId);
            if (ratio === '16x9') entry.clip16x9Url = url;
            else entry.clip9x16Url = url;
            continue;
          }
          const frameMatch = f.name.match(frameRe);
          if (frameMatch) {
            const [, sceneId, tier] = frameMatch;
            const entry = ensureEntry(sceneId);
            if (tier === 'final') entry.finalFrameUrl = url;
            else entry.draftFrameUrl = url;
          }
        }
      }

      // 3. Merge verified disk media into fullScenes so even a project with 0 scenes in Firestore can restore completely
      const fullScenes: ScenePlan[] = Array.isArray(localProj?.scenes)
        ? localProj.scenes.map((sc) => {
            const rec = scenesById[sc.id];
            if (!rec) return sc;
            return {
              ...sc,
              clip16x9Url: sc.clip16x9Url && resolveLocalAssetPath(sc.clip16x9Url) ? sc.clip16x9Url : rec.clip16x9Url || sc.clip16x9Url,
              status16x9:
                rec.clip16x9Url && sc.status16x9 !== 'reused'
                  ? 'ready'
                  : sc.status16x9,
              clip9x16Url: sc.clip9x16Url && resolveLocalAssetPath(sc.clip9x16Url) ? sc.clip9x16Url : rec.clip9x16Url || sc.clip9x16Url,
              status9x16:
                rec.clip9x16Url && sc.status9x16 !== 'reused'
                  ? 'ready'
                  : sc.status9x16,
              finalFrameUrl: sc.finalFrameUrl && resolveLocalAssetPath(sc.finalFrameUrl) ? sc.finalFrameUrl : rec.finalFrameUrl || sc.finalFrameUrl,
              finalFrameStatus: rec.finalFrameUrl ? 'ready' : sc.finalFrameStatus,
              draftFrameUrl: sc.draftFrameUrl && resolveLocalAssetPath(sc.draftFrameUrl) ? sc.draftFrameUrl : rec.draftFrameUrl || sc.draftFrameUrl,
              draftFrameStatus: rec.draftFrameUrl ? 'ready' : sc.draftFrameStatus,
              videoInteractionId16x9: sc.videoInteractionId16x9 || rec.videoInteractionId16x9 || null,
              videoInteractionId9x16: sc.videoInteractionId9x16 || rec.videoInteractionId9x16 || null,
            };
          })
        : [];

      res.json({
        projectId: id,
        scenesById,
        fullScenes,
        agentMemory: localProj?.agentMemory || null,
        outputs: localProj?.outputs || {},
        approvedForGeneration: Boolean(localProj?.approvedForGeneration),
      });
    } catch (err) {
      const formatted = formatApiError(err);
      res.status(formatted.status).json({ error: formatted.message });
    }
  });

  // 6. Audio Analysis & Scene Timeline Planner (AI or Zero-Credit Local Beat Grid)
  app.post('/api/projects/:id/analyze', async (req, res) => {
    try {
      const id = sanitizeId(req.params.id);
      const {
        mode,
        audio,
        concept,
        visualStyle,
        vocalMode: rawVocalMode,
        castCharacterIds,
        characters: passedCharacters,
        title,
      } = req.body as {
        mode: 'ai' | 'local_grid';
        audio: AudioAsset;
        concept: string;
        visualStyle: string;
        vocalMode?: VocalMode;
        castCharacterIds: string[];
        characters?: CharacterProfile[];
        title: string;
      };

      const vocalMode: VocalMode =
        rawVocalMode === 'offscreen_singer' ||
        rawVocalMode === 'onscreen_characters' ||
        rawVocalMode === 'mixed'
          ? rawVocalMode
          : 'mixed';

      if (!audio?.url) {
        return res.status(400).json({ error: 'Upload or load a nursery rhyme audio file first.' });
      }

      const characters =
        Array.isArray(passedCharacters) && passedCharacters.length > 0
          ? passedCharacters
          : loadStoredCharacters();
      const cast = characters.filter((c) => (castCharacterIds || []).includes(c.id));
      const activeCast = cast.length > 0 ? cast : characters.slice(0, 3);

      // Local zero-credit beat grid builder (works even before API key is added)
      if (mode === 'local_grid') {
        const scenes = audio.isSample
          ? buildSampleTwinkleScenes(activeCast.map((c) => c.id))
          : buildLocalBeatGridScenes(audio.durationSec, concept, activeCast, vocalMode);
        return res.json({
          scenes,
          transcript: audio.isSample
            ? 'Twinkle, twinkle, little star, how I wonder what you are. Up above the world so high, like a diamond in the sky.'
            : '',
          source: 'local_grid',
        });
      }

      // Live AI mode: Transcribe audio with gemini-3.5-transcribe (v1beta) + plan scenes with gemini-4-hydrogen (v1)
      const ai = getGeminiClient();
      const audioAi = getGeminiBetaClient();
      const audioFilePath = resolveLocalAssetPath(audio.url);
      if (!audioFilePath) {
        return res.status(404).json({ error: 'Uploaded audio file could not be located on server.' });
      }

      const audioBase64 = fs.readFileSync(audioFilePath).toString('base64');
      const transcribeInteraction = await audioAi.interactions.create({
        model: 'gemini-3.5-transcribe',
        input: [
          {
            type: 'audio',
            mime_type: audio.mimeType || 'audio/mpeg',
            data: audioBase64,
          },
          {
            type: 'text',
            text: 'Transcribe this nursery rhyme accurately line by line, preserving exact repeated chorus phrases and noting pauses or instrumental intros/outros.',
          },
        ],
      });

      const transcript = (transcribeInteraction.output_text || '').trim();
      const totalDuration = Math.max(6, Math.round(audio.durationSec));
      const castSummary =
        activeCast.length > 0
          ? activeCast
              .map((c) => `- id: "${c.id}", name: "${c.name}", role: "${c.role}", style: "${c.styleDna}"`)
              .join('\n')
          : '(No specific cast selected yet — describe child-friendly storybook characters performing the rhyme)';

      const vocalDirection =
        vocalMode === 'offscreen_singer'
          ? `VOCAL MODE = OFF-SCREEN SINGER (CHARACTERS ACT & RESPOND):
- The singer/narrator is OFF-SCREEN, NOT an on-screen character.
- Set singingCharacterId to "" (empty string) on EVERY scene.
- Set lipSyncIntensity to "action_response" for lyrical scenes (or "reaction_only" for pure instrumental openings/interludes).
- In visualPrompt, describe vivid physical actions, playful gestures, expressions, and reactions where the on-screen characters act out and respond to each line of the rhyme rather than singing.`
          : vocalMode === 'onscreen_characters'
            ? `VOCAL MODE = ON-SCREEN CHARACTER SINGING:
- Assign an on-screen singingCharacterId for lyrical scenes with lipSyncIntensity = "full_singing" (or "gentle_hum" for soft endings), while other appearing characters act out and respond to the rhyme.
- Use lipSyncIntensity = "reaction_only" and singingCharacterId = "" for pure instrumental sections.`
            : `VOCAL MODE = MIXED (OFF-SCREEN SINGER OR ON-SCREEN CHARACTER):
- Important: The singer is NOT always an on-screen character! Characters with roles like "Action Performer", "Lead Character", "Co-Star", or "Sidekick" primarily perform physical actions and respond to the rhyme.
- Only assign a singingCharacterId (with lipSyncIntensity = "full_singing" or "gentle_hum") when a character (especially a "Lead Singer") is actually singing on screen.
- Whenever the voice is an off-screen singer/narrator and characters are acting out or responding to the rhyme, set singingCharacterId to "" and lipSyncIntensity to "action_response".
- For pure instrumental openings/outros with no vocals, set singingCharacterId to "" and lipSyncIntensity to "reaction_only".`;

      const plannerResp = await ai.models.generateContent({
        model: 'gemini-4-hydrogen',
        contents: `You are a YouTube children's animation director planning an audio-synced nursery rhyme video.
Song Title: ${title || 'Nursery Rhyme'}
Total Audio Duration: ${totalDuration} seconds
Story Concept: ${concept || 'Cozy musical nursery rhyme adventure'}
Art Style: ${visualStyle || '3D Stop-Motion Felt Storybook'}
Available Reusable Cast Characters:
${castSummary}

${vocalDirection}

Transcribed Lyrics:
${transcript || '(Instrumental or faint vocal track — segment musically across the duration)'}

Task:
1. Partition the entire ${totalDuration}s audio timeline into contiguous, non-overlapping scenes from 0 to ${totalDuration}s.
2. Each scene duration MUST be an integer between 4 and 14 seconds (prefer 8s–12s to minimize AI video calls and keep motion continuous).
3. Map the exact lyric lines heard in each scene, list which characterIds appear, and set lipSyncIntensity ("action_response", "full_singing", "gentle_hum", or "reaction_only") and singingCharacterId (character id if singing on-screen, or "" if off-screen singer / instrumental).
4. Write rich visualPrompt descriptions focused on what the characters physically DO and how they RESPOND to the rhyme lyrics.
5. Detect repeated identical chorus scenes: if a later chorus repeats an earlier chorus verbatim, set reuseSourceSceneIndex to the 1-based index of the earlier scene to save credits (otherwise 0).
6. Recommend 1 to 3 highest-energy hook/chorus scenes (total ~15s–30s) as isRecommendedShort = true for 9:16 YouTube Shorts so the creator does not pay to render the full song vertically. Provide a crisp shortReason.`,
        config: {
          responseMimeType: 'application/json',
          responseSchema: {
            type: Type.ARRAY,
            items: {
              type: Type.OBJECT,
              properties: {
                title: { type: Type.STRING },
                startSec: { type: Type.INTEGER },
                endSec: { type: Type.INTEGER },
                lyrics: { type: Type.STRING },
                sectionType: { type: Type.STRING },
                characterIds: { type: Type.ARRAY, items: { type: Type.STRING } },
                singingCharacterId: { type: Type.STRING },
                lipSyncIntensity: { type: Type.STRING },
                visualPrompt: { type: Type.STRING },
                cameraMotion: { type: Type.STRING },
                isRecommendedShort: { type: Type.BOOLEAN },
                shortReason: { type: Type.STRING },
                reuseSourceSceneIndex: { type: Type.INTEGER },
              },
            },
          },
        },
      });

      const rawScenes = JSON.parse((plannerResp.text || '[]').trim()) as Array<Record<string, unknown>>;
      const validCastIds = new Set(activeCast.map((c) => c.id));
      const hasDesignatedLeadSinger = activeCast.some((c) => c.role === 'Lead Singer');
      let cursor = 0;

      const scenes: ScenePlan[] = rawScenes.map((item, idx) => {
        const rawStart = Number(item.startSec);
        const rawEnd = Number(item.endSec);
        const startSec = idx === 0 ? 0 : cursor;
        let dur = Math.round((Number.isFinite(rawEnd) ? rawEnd : startSec + 8) - (Number.isFinite(rawStart) ? rawStart : startSec));
        dur = Math.max(3, Math.min(15, dur || 8));
        if (idx === rawScenes.length - 1 && totalDuration - startSec >= 3 && totalDuration - startSec <= 15) {
          dur = Math.round(totalDuration - startSec);
        }
        const endSec = startSec + dur;
        cursor = endSec;

        const mappedCast = Array.isArray(item.characterIds)
          ? (item.characterIds as string[]).filter((cid) => validCastIds.has(cid))
          : [];
        const finalCast =
          mappedCast.length > 0 ? mappedCast : activeCast[0]?.id ? [activeCast[0].id] : [];

        const reuseIdx = Number(item.reuseSourceSceneIndex) || 0;
        const reuseSourceSceneId = reuseIdx > 0 && reuseIdx <= idx ? `scene_${reuseIdx}` : null;

        const sectionRaw = String(item.sectionType || 'Verse');
        const sectionType: ScenePlan['sectionType'] = [
          'Opening Music',
          'Hook',
          'Intro',
          'Verse',
          'Chorus',
          'Bridge',
          'Outro',
        ].includes(sectionRaw)
          ? (sectionRaw as ScenePlan['sectionType'])
          : 'Verse';

        const lipRaw = String(item.lipSyncIntensity || '');
        const defaultMode: ScenePlan['lipSyncIntensity'] =
          sectionType === 'Opening Music'
            ? 'reaction_only'
            : vocalMode === 'offscreen_singer' || (vocalMode === 'mixed' && !hasDesignatedLeadSinger)
              ? 'action_response'
              : 'full_singing';

        let lipSyncIntensity: ScenePlan['lipSyncIntensity'] = [
          'action_response',
          'full_singing',
          'gentle_hum',
          'reaction_only',
        ].includes(lipRaw)
          ? (lipRaw as ScenePlan['lipSyncIntensity'])
          : defaultMode;

        if (vocalMode === 'offscreen_singer' && lipSyncIntensity !== 'reaction_only') {
          lipSyncIntensity = 'action_response';
        }

        const rawSinger = typeof item.singingCharacterId === 'string' ? item.singingCharacterId.trim() : '';
        let singingId: string | null = null;
        if (lipSyncIntensity === 'full_singing' || lipSyncIntensity === 'gentle_hum') {
          if (rawSinger && validCastIds.has(rawSinger)) {
            singingId = rawSinger;
          } else if (vocalMode === 'onscreen_characters') {
            singingId = finalCast[0] || null;
          } else {
            // No valid on-screen singer specified -> treat as off-screen singer with characters acting & responding
            lipSyncIntensity = 'action_response';
            singingId = null;
          }
        }

        const isRec = Boolean(item.isRecommendedShort);

        return {
          id: `scene_${idx + 1}`,
          index: idx + 1,
          title: String(item.title || `Scene ${idx + 1}`),
          startSec,
          endSec,
          durationSec: dur,
          lyrics: String(item.lyrics || ''),
          sectionType,
          characterIds: finalCast,
          singingCharacterId: singingId,
          lipSyncIntensity,
          visualPrompt: String(item.visualPrompt || concept || 'Warm children animation scene'),
          cameraMotion: String(item.cameraMotion || 'Smooth cinematic animation camera'),
          isRecommendedShort: isRec,
          shortReason: String(
            item.shortReason ||
              (isRec ? 'Recommended chorus/hook highlight for YouTube Shorts' : 'Part of full 16:9 story arc')
          ),
          includeInShort: isRec,
          reuseSourceSceneId,
          clip16x9Url: null,
          clip9x16Url: null,
          status16x9: 'pending',
          status9x16: 'pending',
        };
      });

      appendLedger({
        projectId: id,
        projectTitle: title || 'Nursery Rhyme Project',
        action: `Audio transcription & ${scenes.length}-scene timeline plan`,
        model: 'gemini-3.5-transcribe + gemini-4-hydrogen',
        credits: CREDIT_RATES.audioAnalysisAndPlan,
        estimatedUsd: Number((CREDIT_RATES.audioAnalysisAndPlan * CREDIT_RATES.usdPerCredit).toFixed(2)),
      });

      res.json({ scenes, transcript, source: 'ai' });
    } catch (err) {
      const formatted = formatApiError(err);
      res.status(formatted.status).json({ error: formatted.message, code: formatted.code });
    }
  });

  // 6B. Project-Wise Low-Cost Director Agent (All Scenes or Single Scene + Persistent Project Memory File)
  app.post('/api/projects/:id/agent-direct', async (req, res) => {
    try {
      const projectId = sanitizeId(req.params.id);
      const {
        scope = 'all',
        targetSceneId,
        customInstruction,
        agentModel,
        project,
        scenes: passedScenes,
        characters: passedCharacters,
      } = req.body as {
        scope?: 'all' | 'single';
        targetSceneId?: string;
        customInstruction?: string;
        agentModel?: AgentModelId;
        project?: Partial<StudioProject>;
        scenes?: ScenePlan[];
        characters?: CharacterProfile[];
      };

      const scenes = Array.isArray(passedScenes) ? passedScenes : [];
      if (scenes.length === 0) {
        return res.status(400).json({ error: 'Build a beat-grid timeline before running the Director Agent.' });
      }

      const targetIndex =
        scope === 'single'
          ? scenes.findIndex((s) => s.id === targetSceneId)
          : -1;
      if (scope === 'single' && targetIndex === -1) {
        return res.status(400).json({ error: 'Target scene not found for single-scene direction.' });
      }

      const selectedAgentModel: AgentModelId = isValidAgentModel(agentModel)
        ? agentModel
        : DEFAULT_AGENT_MODEL;
      const ai = getGeminiClient();

      const allCharacters =
        Array.isArray(passedCharacters) && passedCharacters.length > 0
          ? passedCharacters
          : loadStoredCharacters();
      const castIds = project?.castCharacterIds || [];
      const cast = allCharacters.filter((c) => castIds.includes(c.id));
      const activeCast = cast.length > 0 ? cast : allCharacters.slice(0, 6);
      const validCastIds = new Set(activeCast.map((c) => c.id));
      const vocalMode: VocalMode =
        project?.vocalMode === 'offscreen_singer' ||
        project?.vocalMode === 'onscreen_characters' ||
        project?.vocalMode === 'mixed'
          ? project.vocalMode
          : 'mixed';

      const existingMemory: ProjectMemory = project?.agentMemory || {
        worldBible: `${project?.visualStyle || '3D Stop-Motion Felt Storybook'} world for "${project?.title || 'Nursery Rhyme'}". ${project?.concept || ''}`.slice(0, 1800),
        characterContinuity: activeCast
          .map((c) => `${c.name} (${c.role}): ${c.styleDna.slice(0, 140)}`)
          .join(' | ')
          .slice(0, 1800),
        storyArcSummary: project?.concept || 'Joyful rhythmic children nursery rhyme.',
        userDirectives: '',
        sceneContinuityLog: '',
        updatedAt: new Date().toISOString(),
        version: 0,
      };

      const castManifest =
        activeCast.length > 0
          ? activeCast
              .map(
                (c) =>
                  `- id: "${c.id}", name: "${c.name}", role: "${c.role}", visualDna: "${c.styleDna.slice(0, 180)}", performance: "${c.lipSyncStyle.slice(0, 120)}"`
              )
              .join('\n')
          : '(No cast characters selected — describe child-friendly storybook characters clearly)';

      const compactSceneRows = scenes.map((s) => ({
        id: s.id,
        index: s.index,
        timeWindow: `${s.startSec}s-${s.endSec}s (${s.durationSec}s)`,
        title: s.title,
        sectionType: s.sectionType,
        lyrics: s.lyrics,
        userIdeation: s.ideationNotes || '',
        characterIds: s.characterIds,
        singingCharacterId: s.singingCharacterId || '',
        lipSyncIntensity: s.lipSyncIntensity,
        extendPreviousScene: Boolean(s.extendPreviousScene),
        currentVisualPrompt: s.visualPrompt ? s.visualPrompt.slice(0, 260) : '',
      }));

      const scopeInstruction =
        scope === 'single'
          ? `SCOPE = SINGLE SCENE UPDATE ONLY.
Update ONLY scene id "${scenes[targetIndex].id}" (Scene #${scenes[targetIndex].index}).
Return an array with EXACTLY ONE object in "scenes" matching sceneId "${scenes[targetIndex].id}".
Use surrounding scenes (Scene #${Math.max(1, targetIndex)} and Scene #${Math.min(scenes.length, targetIndex + 2)}) and the Project Memory File to guarantee seamless lighting, character continuity, and transitions.
${customInstruction?.trim() ? `User's specific request for this scene: "${customInstruction.trim()}"` : ''}`
          : `SCOPE = FULL PROJECT DIRECTION (ALL ${scenes.length} SCENES).
Return an entry in "scenes" for EVERY scene in the timeline (all ${scenes.length} sceneIds in order).
Honor every user ideation note, lyric line, character selection, and extendPreviousScene preference where provided; enrich scenes where user left ideation blank.
${customInstruction?.trim() ? `User's global directive for this pass: "${customInstruction.trim()}"` : ''}`;

      const prompt = `You are ToneCraft's low-cost Project Director Agent managing a persistent Project Memory File for a children's nursery rhyme video.

PROJECT BRIEF:
- Title: ${project?.title || 'Untitled Nursery Rhyme'}
- Visual Style: ${project?.visualStyle || '3D Stop-Motion Felt Storybook'}
- Target Age: ${project?.targetAge || 'Toddlers 2–5 yrs'}
- Global Vocal Mode: ${vocalMode} (if offscreen_singer, set singingCharacterId="" and lipSyncIntensity="action_response" unless instrumental "reaction_only")
- Story Concept: ${project?.concept || 'Joyful nursery rhyme'}

CAST ROSTER (ONLY use these characterIds):
${castManifest}

CURRENT PROJECT MEMORY FILE (v${existingMemory.version}):
- World Bible: ${existingMemory.worldBible || '(none yet)'}
- Character Continuity: ${existingMemory.characterContinuity || '(none yet)'}
- Story Arc Summary: ${existingMemory.storyArcSummary || '(none yet)'}
- User Directives: ${existingMemory.userDirectives || '(none yet)'}
- Scene Continuity Log: ${existingMemory.sceneContinuityLog || '(none yet)'}

TIMELINE SCENES (with user's optional ideationNotes):
${JSON.stringify(compactSceneRows, null, 2)}

${scopeInstruction}

DIRECTION RULES:
1. Respect each scene's userIdeation, lyrics, and character assignments whenever the user supplied them.
2. Decide who appears (characterIds from Cast Roster), who sings on-screen (singingCharacterId or "" if off-screen singer / instrumental), and lipSyncIntensity ("action_response", "full_singing", "gentle_hum", "reaction_only").
3. CONTINUOUS SCENE EXTENSION:
   - Scene 1 MUST have extendPreviousScene = false.
   - If the user already marked extendPreviousScene = true on a scene, keep it true and write visualPrompt as a seamless continuation of the previous scene's ending frame & motion (no hard location cut).
   - If a scene naturally continues the exact same setting/action from the immediately preceding scene (and its duration is <= 10s), you may suggest extendPreviousScene = true for visual continuity.
4. Write a vivid, production-ready "visualPrompt" (45-95 words) suitable for BOTH generating the scene's starting keyframe image AND animating the video clip: specify foreground characters, poses, expressions, props, lighting, environment details, and continuity with the World Bible.
5. Update the compact Project Memory File fields (worldBible, characterContinuity, storyArcSummary, sceneContinuityLog) concisely so future single-scene edits stay cheap and visually locked.`;

      const resp = await withRetryOnRateLimit(() =>
        ai.models.generateContent({
          model: selectedAgentModel,
          contents: prompt,
          config: {
            thinkingConfig: {
              thinkingLevel: getThinkingLevelForAgent(selectedAgentModel),
            },
            responseMimeType: 'application/json',
            responseSchema: {
              type: Type.OBJECT,
              properties: {
                agentNotes: { type: Type.STRING },
                memory: {
                  type: Type.OBJECT,
                  properties: {
                    worldBible: { type: Type.STRING },
                    characterContinuity: { type: Type.STRING },
                    storyArcSummary: { type: Type.STRING },
                    sceneContinuityLog: { type: Type.STRING },
                  },
                },
                scenes: {
                  type: Type.ARRAY,
                  items: {
                    type: Type.OBJECT,
                    properties: {
                      sceneId: { type: Type.STRING },
                      title: { type: Type.STRING },
                      sectionType: { type: Type.STRING },
                      characterIds: { type: Type.ARRAY, items: { type: Type.STRING } },
                      singingCharacterId: { type: Type.STRING },
                      lipSyncIntensity: { type: Type.STRING },
                      extendPreviousScene: { type: Type.BOOLEAN },
                      visualPrompt: { type: Type.STRING },
                      cameraMotion: { type: Type.STRING },
                      shortReason: { type: Type.STRING },
                    },
                  },
                },
              },
            },
          },
        })
      );

      const parsed = JSON.parse((resp.text || '{}').trim()) as {
        agentNotes?: string;
        memory?: Partial<ProjectMemory>;
        scenes?: Array<Record<string, unknown>>;
      };

      const returnedScenes = Array.isArray(parsed.scenes) ? parsed.scenes : [];
      const patchById = new Map<string, Record<string, unknown>>();
      for (const item of returnedScenes) {
        const sid = typeof item.sceneId === 'string' ? item.sceneId.trim() : '';
        if (sid) patchById.set(sid, item);
      }
      // Fallback if single-scene returned 1 item without matching sceneId
      if (scope === 'single' && returnedScenes.length === 1 && !patchById.has(scenes[targetIndex].id)) {
        patchById.set(scenes[targetIndex].id, returnedScenes[0]);
      }

      const validSections = new Set([
        'Opening Music',
        'Hook',
        'Intro',
        'Verse',
        'Chorus',
        'Bridge',
        'Outro',
      ]);
      const validLipModes = new Set([
        'action_response',
        'full_singing',
        'gentle_hum',
        'reaction_only',
      ]);

      const updatedScenes: ScenePlan[] = scenes.map((sc, idx) => {
        const patch = patchById.get(sc.id);
        if (!patch) return sc;

        const rawChars = Array.isArray(patch.characterIds)
          ? (patch.characterIds as string[]).filter((cid) => validCastIds.has(cid))
          : sc.characterIds;
        const nextChars =
          rawChars.length > 0 ? rawChars : sc.characterIds.length > 0 ? sc.characterIds : activeCast[0] ? [activeCast[0].id] : [];

        const nextSection =
          typeof patch.sectionType === 'string' && validSections.has(patch.sectionType)
            ? (patch.sectionType as ScenePlan['sectionType'])
            : sc.sectionType;

        let nextLip: ScenePlan['lipSyncIntensity'] =
          typeof patch.lipSyncIntensity === 'string' && validLipModes.has(patch.lipSyncIntensity)
            ? (patch.lipSyncIntensity as ScenePlan['lipSyncIntensity'])
            : sc.lipSyncIntensity;

        if (vocalMode === 'offscreen_singer' && nextLip !== 'reaction_only') {
          nextLip = 'action_response';
        }

        const rawSinger =
          typeof patch.singingCharacterId === 'string' ? patch.singingCharacterId.trim() : '';
        let nextSinger: string | null = null;
        if (nextLip === 'full_singing' || nextLip === 'gentle_hum') {
          if (rawSinger && validCastIds.has(rawSinger)) {
            nextSinger = rawSinger;
            if (!nextChars.includes(rawSinger)) nextChars.unshift(rawSinger);
          } else if (sc.singingCharacterId && nextChars.includes(sc.singingCharacterId)) {
            nextSinger = sc.singingCharacterId;
          } else if (vocalMode === 'onscreen_characters') {
            nextSinger = nextChars[0] || null;
          } else {
            nextLip = 'action_response';
            nextSinger = null;
          }
        }

        const nextExtend =
          idx === 0
            ? false
            : typeof patch.extendPreviousScene === 'boolean'
              ? patch.extendPreviousScene
              : Boolean(sc.extendPreviousScene);

        return {
          ...sc,
          title:
            typeof patch.title === 'string' && patch.title.trim()
              ? patch.title.trim().slice(0, 200)
              : sc.title,
          sectionType: nextSection,
          characterIds: nextChars.slice(0, 10),
          singingCharacterId: nextSinger,
          lipSyncIntensity: nextLip,
          extendPreviousScene: nextExtend,
          reuseSourceSceneId: nextExtend ? null : sc.reuseSourceSceneId,
          visualPrompt:
            typeof patch.visualPrompt === 'string' && patch.visualPrompt.trim()
              ? patch.visualPrompt.trim().slice(0, 2000)
              : sc.visualPrompt,
          cameraMotion:
            typeof patch.cameraMotion === 'string' && patch.cameraMotion.trim()
              ? patch.cameraMotion.trim().slice(0, 400)
              : sc.cameraMotion,
          shortReason:
            typeof patch.shortReason === 'string' && patch.shortReason.trim()
              ? patch.shortReason.trim().slice(0, 400)
              : sc.shortReason,
        };
      });

      const mergedDirectives = customInstruction?.trim()
        ? [existingMemory.userDirectives, customInstruction.trim()]
            .filter(Boolean)
            .join('\n')
            .slice(-1400)
        : existingMemory.userDirectives;

      const nextMemory: ProjectMemory = {
        worldBible: String(parsed.memory?.worldBible || existingMemory.worldBible).slice(0, 1950),
        characterContinuity: String(
          parsed.memory?.characterContinuity || existingMemory.characterContinuity
        ).slice(0, 1950),
        storyArcSummary: String(
          parsed.memory?.storyArcSummary || existingMemory.storyArcSummary
        ).slice(0, 1950),
        userDirectives: mergedDirectives,
        sceneContinuityLog: String(
          parsed.memory?.sceneContinuityLog || existingMemory.sceneContinuityLog
        ).slice(0, 3900),
        updatedAt: new Date().toISOString(),
        version: (existingMemory.version || 0) + 1,
      };

      const memoryFileUrl = saveProjectMemoryFile(
        projectId,
        project?.title || 'Nursery Rhyme Project',
        nextMemory
      );

      const creditsUsed = getAgentModelCredits(selectedAgentModel, scope);
      appendLedger({
        projectId,
        projectTitle: project?.title || 'Nursery Rhyme Project',
        action:
          scope === 'single'
            ? `Director Agent refined Scene ${scenes[targetIndex].index} + Memory v${nextMemory.version}`
            : `Director Agent directed all ${scenes.length} scenes + Memory v${nextMemory.version}`,
        model: selectedAgentModel,
        credits: creditsUsed,
        estimatedUsd: Number((creditsUsed * CREDIT_RATES.usdPerCredit).toFixed(2)),
      });

      res.json({
        scenes: updatedScenes,
        agentMemory: nextMemory,
        agentNotes:
          parsed.agentNotes ||
          (scope === 'single'
            ? `Refined Scene ${scenes[targetIndex].index} and updated Project Memory v${nextMemory.version}.`
            : `Directed all ${scenes.length} scenes with character involvement, continuity, and Project Memory v${nextMemory.version}.`),
        modelUsed: selectedAgentModel,
        creditsUsed,
        memoryFileUrl,
      });
    } catch (err) {
      const formatted = formatApiError(err);
      res.status(formatted.status).json({ error: formatted.message, code: formatted.code });
    }
  });

  // 6B-2. AI Duration-Free Lyrics or StoryScript Generator (Type: lyric | Type: storyscript)
  app.post('/api/projects/:id/generate-script', async (req, res) => {
    try {
      const projectId = sanitizeId(req.params.id);
      const {
        agentModel,
        docType: rawDocType,
        userNotes,
        project,
        characters: passedCharacters,
      } = req.body as {
        agentModel?: AgentModelId;
        docType?: ScriptDocType;
        userNotes?: string;
        project?: Partial<StudioProject>;
        characters?: CharacterProfile[];
      };

      const docType: ScriptDocType = rawDocType === 'storyscript' ? 'storyscript' : 'lyric';
      const selectedAgentModel: AgentModelId = isValidAgentModel(agentModel)
        ? agentModel
        : DEFAULT_AGENT_MODEL;
      const ai = getGeminiClient();

      const allCharacters =
        Array.isArray(passedCharacters) && passedCharacters.length > 0
          ? passedCharacters
          : loadStoredCharacters();
      const castIds = project?.castCharacterIds || [];
      const cast = allCharacters.filter((c) => castIds.includes(c.id));
      const activeCast = cast.length > 0 ? cast : allCharacters.slice(0, 4);
      const castListText =
        activeCast.length > 0
          ? activeCast.map((c) => `${c.name} (${c.role}: ${c.styleDna.slice(0, 120)})`).join('\n- ')
          : 'Luna (Lead Character), Milo (Action Performer)';

      const vocalMode = project?.vocalMode || 'mixed';
      const prompt =
        docType === 'storyscript'
          ? `You are a children's storybook writer for ToneCraft.
Write a warm, engaging, duration-free Story Script in the EXACT format shown below. Do NOT include any timestamps or second durations.

PROJECT DETAILS:
- Title: ${project?.title || 'Untitled Story'}
- Visual Style: ${project?.visualStyle || '3D Stop-Motion Felt Storybook'}
- Target Age: ${project?.targetAge || 'Toddlers 2–5 yrs'}
- Story Concept: ${project?.concept || 'Cozy animated storybook adventure'}
- Cast Characters:
- ${castListText}
${userNotes?.trim() ? `- Creator Notes / Theme: ${userNotes.trim()}` : ''}

REQUIRED OUTPUT FORMAT (plain text only — NO markdown code fences, NO durations/timestamps):
Type: storyscript
Title: ${project?.title || 'Cozy Story'}
Style: Warm cozy storybook narration, expressive friendly pacing

[Scene 1: Short Scene Title]
Characters: Name1, Name2
Speaker: Narrator
Dialogue:
1 to 2 short, vivid spoken narration or character dialogue sentences.
Action: Concrete visual staging of what happens on screen.

Rules:
- Start with "Type: storyscript" on line 1.
- Write 4 to 6 sequential story scenes.
- Do NOT include timestamps or durations anywhere.
- Always list Characters present and Speaker (Narrator or a specific character name from the cast).
- Keep Dialogue concise, natural for voice-over narration, and toddler-friendly.`
          : `You are a children's nursery rhyme lyricist for ToneCraft.
Write catchy, rhythmic, duration-free Song Lyrics in the EXACT format shown below. Do NOT include any timestamps or second durations.

PROJECT DETAILS:
- Title: ${project?.title || 'Untitled Nursery Rhyme'}
- Visual Style: ${project?.visualStyle || '3D Stop-Motion Felt Storybook'}
- Target Age: ${project?.targetAge || 'Toddlers 2–5 yrs'}
- Vocal Mode: ${vocalMode} (if offscreen_singer, set "Singer: Off-Screen" on every section)
- Story Concept: ${project?.concept || 'Cozy musical nursery rhyme adventure'}
- Cast Characters:
- ${castListText}
${userNotes?.trim() ? `- Creator Notes / Theme: ${userNotes.trim()}` : ''}

REQUIRED OUTPUT FORMAT (plain text only — NO markdown code fences, NO durations/timestamps):
Type: lyric
Title: ${project?.title || 'Nursery Rhyme'}
Style: Cheerful toddler nursery rhyme, warm acoustic xylophone, soft ukulele & gentle rhythm

[Opening Music]
Characters: Name1, Name2
Singer: Off-Screen
Action: Welcoming visual moment while opening melody plays.

[Hook]
Characters: Name1, Name2
Singer: Off-Screen
Lyrics:
Two catchy rhyming lines for kids to sing along!
Action: Joyful physical action matching the lyrics.

Rules:
- Start with "Type: lyric" on line 1.
- Write 4 to 6 musical sections ([Opening Music], [Hook], [Verse 1], [Chorus], [Outro]).
- Do NOT include timestamps or durations anywhere.
- Always list Characters present and Singer (Off-Screen or a cast character name).`;

      const resp = await withRetryOnRateLimit(() =>
        ai.models.generateContent({
          model: selectedAgentModel,
          contents: prompt,
          config: {
            thinkingConfig: {
              thinkingLevel: getThinkingLevelForAgent(selectedAgentModel),
            },
          },
        })
      );

      const rawText = (resp.text || '')
        .trim()
        .replace(/^```[a-z]*\n?/i, '')
        .replace(/\n?```$/i, '')
        .trim();

      if (!rawText) {
        return res.status(502).json({ error: 'AI model returned an empty script.' });
      }

      const creditsUsed = getAgentModelCredits(selectedAgentModel, 'all');
      appendLedger({
        projectId,
        projectTitle: project?.title || 'ToneCraft Project',
        action: `AI Generated ${docType === 'storyscript' ? 'Story Script' : 'Song Lyrics'}`,
        model: selectedAgentModel,
        credits: creditsUsed,
        estimatedUsd: Number((creditsUsed * CREDIT_RATES.usdPerCredit).toFixed(2)),
      });

      res.json({
        scriptText: rawText,
        docType,
        modelUsed: selectedAgentModel,
        creditsUsed,
      });
    } catch (err) {
      const formatted = formatApiError(err);
      res.status(formatted.status).json({ error: formatted.message, code: formatted.code });
    }
  });

  // 6B-3. Flow 1 — Generate Song Audio from Song Lyrics using Lyria (lyria-3-clip-preview / lyria-3-pro-preview)
  app.post('/api/projects/:id/generate-song', async (req, res) => {
    try {
      const projectId = sanitizeId(req.params.id);
      const {
        scriptText,
        songLength = 'clip_30s',
        musicStyle,
        title,
        targetAge,
      } = req.body as {
        scriptText: string;
        songLength?: 'clip_30s' | 'full_track';
        musicStyle?: string;
        title?: string;
        targetAge?: string;
      };

      if (!scriptText || !scriptText.trim()) {
        return res.status(400).json({ error: 'Provide song lyrics first before generating a song.' });
      }

      const lyriaAi = getGeminiBetaClient();
      const lyriaModel =
        songLength === 'full_track' ? 'lyria-3-pro-preview' : 'lyria-3-clip-preview';
      const extracted = extractLyriaLyricsFromScript(scriptText);
      const effectiveTitle = title || extracted.title || 'Nursery Rhyme Song';
      const effectiveStyle =
        musicStyle?.trim() ||
        extracted.style ||
        'Cheerful children nursery rhyme, warm acoustic xylophone, gentle ukulele, playful clear singing voice';

      const lyriaPrompt = `Compose and perform a joyful ${
        songLength === 'full_track' ? 'full-length' : '30-second'
      } children's song titled "${effectiveTitle}" for ${targetAge || 'Toddlers 2–5 yrs'}.
Musical Style & Mood: ${effectiveStyle}.
Clear, friendly, intelligible vocals singing these exact lyrics:

${extracted.sungLyrics}`;

      const responseStream = await withRetryOnRateLimit(() =>
        lyriaAi.models.generateContentStream({
          model: lyriaModel,
          contents: lyriaPrompt,
        })
      );

      const audioChunks: Buffer[] = [];
      let lyriaLyrics = '';
      let mimeType = 'audio/mpeg';

      for await (const chunk of responseStream) {
        const parts = chunk.candidates?.[0]?.content?.parts;
        if (!parts) continue;
        for (const part of parts) {
          if (part.inlineData?.data) {
            if (audioChunks.length === 0 && part.inlineData.mimeType) {
              mimeType = part.inlineData.mimeType;
            }
            audioChunks.push(Buffer.from(part.inlineData.data, 'base64'));
          }
          if (part.text) {
            lyriaLyrics += part.text;
          }
        }
      }

      if (audioChunks.length === 0) {
        return res.status(502).json({
          error: 'Lyria returned no audio stream. Try simplifying the lyrics or style prompt and retry.',
        });
      }

      const ext = mimeType.includes('wav') ? '.wav' : '.mp3';
      const filename = `lyria_${projectId}_${Date.now().toString(36)}${ext}`;
      const filePath = path.join(UPLOADS_DIR, filename);
      fs.writeFileSync(filePath, Buffer.concat(audioChunks));

      const probed = await probeAudio(filePath);
      const audioAsset: AudioAsset = {
        id: `aud_${Date.now().toString(36)}`,
        filename,
        originalName: `${effectiveTitle} (AI Song)${ext}`,
        url: `/studio-files/uploads/${filename}`,
        durationSec: probed.durationSec,
        sampleRate: probed.sampleRate,
        channels: probed.channels,
        mimeType,
        isSample: false,
      };

      const creditsUsed = songLength === 'full_track' ? 12 : 6;
      appendLedger({
        projectId,
        projectTitle: effectiveTitle,
        action: `Generated Song from Lyrics (${songLength === 'full_track' ? 'Full Track' : '30s Clip'}, ${probed.durationSec}s)`,
        model: lyriaModel,
        credits: creditsUsed,
        estimatedUsd: Number((creditsUsed * CREDIT_RATES.usdPerCredit).toFixed(2)),
      });

      res.json({
        audio: audioAsset,
        lyriaLyrics: lyriaLyrics.trim(),
        modelUsed: lyriaModel,
        creditsUsed,
      });
    } catch (err) {
      const formatted = formatApiError(err);
      res.status(formatted.status).json({ error: formatted.message, code: formatted.code });
    }
  });

  // 6B-4. Flow 2 — Generate Voice-Over from Story Script using Gemini 3.8 TTS (v1beta)
  app.post('/api/projects/:id/generate-voiceover', async (req, res) => {
    try {
      const projectId = sanitizeId(req.params.id);
      const {
        scriptText,
        voiceName = 'Kore',
        secondaryVoiceName = 'Puck',
        narrationStyle,
        multiSpeaker = true,
        title,
      } = req.body as {
        scriptText: string;
        voiceName?: string;
        secondaryVoiceName?: string;
        narrationStyle?: string;
        multiSpeaker?: boolean;
        title?: string;
      };

      if (!scriptText || !scriptText.trim()) {
        return res.status(400).json({ error: 'Provide a story script first before generating a voice-over.' });
      }

      const VALID_VOICES = ['Kore', 'Puck', 'Zephyr', 'Charon', 'Fenrir'];
      const primaryVoice = VALID_VOICES.includes(voiceName) ? voiceName : 'Kore';
      const secondVoice =
        VALID_VOICES.includes(secondaryVoiceName) && secondaryVoiceName !== primaryVoice
          ? secondaryVoiceName
          : primaryVoice === 'Puck'
            ? 'Kore'
            : 'Puck';

      const extracted = extractStoryTurnsFromScript(scriptText);
      const effectiveTitle = title || extracted.title || 'Story Voice-Over';
      const effectiveStyle =
        narrationStyle?.trim() ||
        extracted.style ||
        'Warm, expressive children storybook narrator with gentle clear pacing';

      const ttsAi = getGeminiBetaClient();
      const useMultiSpeaker = multiSpeaker && extracted.uniqueSpeakers.length >= 2;
      let ttsModel = 'gemini-3.8-flash-lite-tts';
      let base64Audio: string | undefined;
      let speakersUsed: string[] = [extracted.uniqueSpeakers[0] || 'Narrator'];

      if (useMultiSpeaker) {
        ttsModel = 'gemini-3.8-flash-tts';
        const speakerA = extracted.uniqueSpeakers[0];
        const speakerB = extracted.uniqueSpeakers[1];
        speakersUsed = [speakerA, speakerB];

        const parts = extracted.turns.map((turn) => {
          const mappedSpeaker = turn.speaker === speakerA ? speakerA : speakerB;
          return {
            text: `${mappedSpeaker}: ${turn.text}`,
            speechMetadata: {
              speaker: mappedSpeaker,
              style:
                mappedSpeaker === speakerA
                  ? effectiveStyle
                  : 'Playful, friendly animated storybook character voice',
            },
          };
        });

        const resp = await withRetryOnRateLimit(() =>
          ttsAi.models.generateContent({
            model: ttsModel,
            contents: [{ role: 'user', parts }],
            config: {
              responseModalities: ['AUDIO'],
              speechConfig: {
                multiSpeakerVoiceConfig: {
                  speakerVoiceConfigs: [
                    {
                      speaker: speakerA,
                      voiceConfig: { prebuiltVoiceConfig: { voiceName: primaryVoice } },
                    },
                    {
                      speaker: speakerB,
                      voiceConfig: { prebuiltVoiceConfig: { voiceName: secondVoice } },
                    },
                  ],
                },
              },
            },
          })
        );
        base64Audio = resp.candidates?.[0]?.content?.parts?.[0]?.inlineData?.data;
      } else {
        const spokenScript = extracted.turns.map((t) => t.text).join('\n\n');
        const resp = await withRetryOnRateLimit(() =>
          ttsAi.models.generateContent({
            model: ttsModel,
            contents: [
              {
                role: 'user',
                parts: [
                  {
                    text: spokenScript,
                    speechMetadata: {
                      style: effectiveStyle,
                    },
                  },
                ],
              },
            ],
            config: {
              responseModalities: ['AUDIO'],
              speechConfig: {
                voiceConfig: {
                  prebuiltVoiceConfig: { voiceName: primaryVoice },
                },
              },
            },
          })
        );
        base64Audio = resp.candidates?.[0]?.content?.parts?.[0]?.inlineData?.data;
      }

      if (!base64Audio) {
        return res.status(502).json({
          error: 'Voice-over TTS model returned no audio output. Check your script text and retry.',
        });
      }

      // Unary Gemini 3.8 TTS returns a complete 24kHz 16-bit mono WAV file directly
      const wavBuffer = Buffer.from(base64Audio, 'base64');
      const filename = `voiceover_${projectId}_${Date.now().toString(36)}.wav`;
      const filePath = path.join(UPLOADS_DIR, filename);
      fs.writeFileSync(filePath, wavBuffer);

      const probed = await probeAudio(filePath);
      const audioAsset: AudioAsset = {
        id: `aud_${Date.now().toString(36)}`,
        filename,
        originalName: `${effectiveTitle} (Voice-Over).wav`,
        url: `/studio-files/uploads/${filename}`,
        durationSec: probed.durationSec,
        sampleRate: probed.sampleRate,
        channels: probed.channels,
        mimeType: 'audio/wav',
        isSample: false,
      };

      const creditsUsed = useMultiSpeaker ? 4 : 2;
      appendLedger({
        projectId,
        projectTitle: effectiveTitle,
        action: `Generated Story Voice-Over (${useMultiSpeaker ? 'Multi-Speaker' : primaryVoice}, ${probed.durationSec}s)`,
        model: ttsModel,
        credits: creditsUsed,
        estimatedUsd: Number((creditsUsed * CREDIT_RATES.usdPerCredit).toFixed(2)),
      });

      res.json({
        audio: audioAsset,
        speakersUsed,
        modelUsed: ttsModel,
        creditsUsed,
      });
    } catch (err) {
      const formatted = formatApiError(err);
      res.status(formatted.status).json({ error: formatted.message, code: formatted.code });
    }
  });

  // 6B-5. Entry 2 — Transcribe Uploaded Song with Exact Durations (gemini-3.5-transcribe + timestamp alignment)
  app.post('/api/projects/:id/transcribe-song', async (req, res) => {
    try {
      const projectId = sanitizeId(req.params.id);
      const { audio, title } = req.body as { audio: AudioAsset; title?: string };

      if (!audio?.url) {
        return res.status(400).json({ error: 'Upload a song audio file first before transcribing.' });
      }
      const audioFilePath = resolveLocalAssetPath(audio.url);
      if (!audioFilePath) {
        return res.status(404).json({ error: 'Uploaded song file could not be located on server.' });
      }

      const ai = getGeminiClient();
      const audioAi = getGeminiBetaClient();
      const audioBase64 = fs.readFileSync(audioFilePath).toString('base64');
      const extLower = path.extname(audioFilePath).toLowerCase();
      const inferredMime =
        extLower === '.wav'
          ? 'audio/wav'
          : extLower === '.m4a' || extLower === '.mp4'
            ? 'audio/mp4'
            : extLower === '.ogg'
              ? 'audio/ogg'
              : extLower === '.webm'
                ? 'audio/webm'
                : 'audio/mpeg';
      const safeMime =
        audio.mimeType && audio.mimeType.startsWith('audio/') ? audio.mimeType : inferredMime;
      const audioPart = {
        inlineData: {
          mimeType: safeMime,
          data: audioBase64,
        },
      };

      // Step 1: Accurate verbatim transcription via gemini-3.5-transcribe (served on v1beta)
      const transcribeResp = await withRetryOnRateLimit(() =>
        audioAi.models.generateContent({
          model: 'gemini-3.5-transcribe',
          contents: {
            parts: [
              audioPart,
              {
                text: 'Transcribe all sung lyrics in this song accurately line by line, noting instrumental openings, interludes, or outros.',
              },
            ],
          },
        })
      );
      const rawTranscript = (transcribeResp.text || '').trim();
      let measuredDur = Number(audio.durationSec) || 0;
      if (measuredDur <= 0) {
        const probed = await probeAudio(audioFilePath).catch(() => ({ durationSec: 32 }));
        measuredDur = probed.durationSec || 32;
      }
      const totalDur = Math.max(6, Math.round(measuredDur));

      // Step 2: Align exact timestamps & durations across 0..totalDur using multimodal gemini-4-hydrogen
      const alignResp = await withRetryOnRateLimit(() =>
        ai.models.generateContent({
          model: 'gemini-4-hydrogen',
          contents: {
            parts: [
              audioPart,
              {
                text: `You are an audio-to-lyrics timing aligner.
Total audio duration is EXACTLY ${totalDur} seconds (0 to ${totalDur}).
Verbatim transcript from gemini-3.5-transcribe:
${rawTranscript || '(Instrumental or faint vocal song)'}

Listen to the audio and segment the entire 0s to ${totalDur}s song into contiguous, non-overlapping timed lyric sections (each 3 to 14 seconds) so every lyric phrase has exact startSec and endSec timestamps. Include instrumental sections like Opening Music or Outro with empty text if present.`,
              },
            ],
          },
          config: {
            thinkingConfig: { thinkingLevel: ThinkingLevel.LOW },
            responseMimeType: 'application/json',
            responseSchema: {
              type: Type.OBJECT,
              properties: {
                segments: {
                  type: Type.ARRAY,
                  items: {
                    type: Type.OBJECT,
                    properties: {
                      startSec: { type: Type.INTEGER },
                      endSec: { type: Type.INTEGER },
                      section: { type: Type.STRING },
                      text: { type: Type.STRING },
                    },
                    required: ['startSec', 'endSec', 'section', 'text'],
                  },
                },
              },
              required: ['segments'],
            },
          },
        })
      );

      let rawSegments: Array<{
        startSec?: number;
        endSec?: number;
        section?: string;
        text?: string;
      }> = [];
      try {
        const cleanedJson = (alignResp.text || '{}')
          .trim()
          .replace(/^```json\s*/i, '')
          .replace(/^```\s*/i, '')
          .replace(/```$/i, '')
          .trim();
        const parsedObj = JSON.parse(cleanedJson) as { segments?: unknown } | unknown[];
        if (Array.isArray(parsedObj)) {
          rawSegments = parsedObj as typeof rawSegments;
        } else if (parsedObj && Array.isArray(parsedObj.segments)) {
          rawSegments = parsedObj.segments as typeof rawSegments;
        }
      } catch {
        rawSegments = [];
      }

      const fmtMmSs = (sec: number) => {
        const s = Math.max(0, Math.round(sec));
        return `${String(Math.floor(s / 60)).padStart(2, '0')}:${String(s % 60).padStart(2, '0')}`;
      };

      let cursor = 0;
      const segments: Array<TranscriptSegment & { section: string }> = [];
      for (let i = 0; i < rawSegments.length; i++) {
        const item = rawSegments[i];
        const startSec = i === 0 ? 0 : cursor;
        let endSec = Math.round(Number(item.endSec) || startSec + 6);
        if (i === rawSegments.length - 1) endSec = totalDur;
        endSec = Math.max(startSec + 3, Math.min(totalDur, endSec));
        if (startSec >= totalDur) break;
        cursor = endSec;
        segments.push({
          startSec,
          endSec,
          section: String(item.section || (i === 0 ? 'Opening Music' : 'Verse')),
          text: String(item.text || '').trim(),
        });
      }

      if (segments.length === 0) {
        segments.push({
          startSec: 0,
          endSec: totalDur,
          section: 'Verse',
          text: rawTranscript,
        });
      }

      const transcriptText = segments
        .map(
          (seg) =>
            `[${fmtMmSs(seg.startSec)} - ${fmtMmSs(seg.endSec)}] (${seg.endSec - seg.startSec}s) ${seg.section}${
              seg.text ? `: ${seg.text}` : ' (Instrumental)'
            }`
        )
        .join('\n');

      const creditsUsed = 2;
      appendLedger({
        projectId,
        projectTitle: title || audio.originalName || 'Uploaded Song',
        action: `Transcribed Song with Timestamps (${segments.length} timed segments, ${totalDur}s)`,
        model: 'gemini-3.5-transcribe + gemini-4-hydrogen',
        credits: creditsUsed,
        estimatedUsd: Number((creditsUsed * CREDIT_RATES.usdPerCredit).toFixed(2)),
      });

      res.json({
        transcriptText,
        segments,
        rawTranscript,
        modelUsed: 'gemini-3.5-transcribe + gemini-4-hydrogen',
        creditsUsed,
      });
    } catch (err) {
      const formatted = formatApiError(err);
      res.status(formatted.status).json({ error: formatted.message, code: formatted.code });
    }
  });

  // 6B-6. Dual-Flow AI Scene Recommender (Song & Lyrics OR Story Script & Voice-Over -> Timeline Handover)
  app.post('/api/projects/:id/recommend-scenes', async (req, res) => {
    try {
      const projectId = sanitizeId(req.params.id);
      const {
        productionFlow = 'song_lyrics',
        audio,
        scriptText = '',
        transcriptText = '',
        concept = '',
        visualStyle = '3D Stop-Motion Felt Storybook',
        targetAge = 'Toddlers 2–5 yrs',
        vocalMode: rawVocalMode = 'mixed',
        castCharacterIds = [],
        characters: passedCharacters,
        title = 'ToneCraft Video',
        agentModel,
      } = req.body as {
        productionFlow?: ProductionFlow;
        audio: AudioAsset;
        scriptText?: string;
        transcriptText?: string;
        concept?: string;
        visualStyle?: string;
        targetAge?: string;
        vocalMode?: VocalMode;
        castCharacterIds?: string[];
        characters?: CharacterProfile[];
        title?: string;
        agentModel?: AgentModelId;
      };

      if (!audio?.url) {
        return res.status(400).json({
          error:
            productionFlow === 'story_voiceover'
              ? 'Generate your story voice-over audio first before recommending scenes.'
              : 'Upload or generate your song audio first before recommending scenes.',
        });
      }

      const selectedAgentModel: AgentModelId = isValidAgentModel(agentModel)
        ? agentModel
        : DEFAULT_AGENT_MODEL;
      const vocalMode: VocalMode =
        rawVocalMode === 'offscreen_singer' ||
        rawVocalMode === 'onscreen_characters' ||
        rawVocalMode === 'mixed'
          ? rawVocalMode
          : 'mixed';

      const allCharacters =
        Array.isArray(passedCharacters) && passedCharacters.length > 0
          ? passedCharacters
          : loadStoredCharacters();
      const cast = allCharacters.filter((c) => castCharacterIds.includes(c.id));
      const activeCast = cast.length > 0 ? cast : allCharacters.slice(0, 4);
      const castSummary =
        activeCast.length > 0
          ? activeCast
              .map(
                (c) =>
                  `- id: "${c.id}", name: "${c.name}", role: "${c.role}", visualStyle: "${c.styleDna}"`
              )
              .join('\n')
          : '(No specific cast selected yet — describe warm child-friendly storybook characters)';

      const parsedScript = parseDurationFreeScript(scriptText || '');
      const audioFilePath = resolveLocalAssetPath(audio.url);
      let measuredDuration = Number(audio.durationSec) || 0;
      if (measuredDuration <= 0 && audioFilePath && fs.existsSync(audioFilePath)) {
        const probed = await probeAudio(audioFilePath).catch(() => ({ durationSec: 32 }));
        measuredDuration = probed.durationSec || 32;
      }
      const totalDuration = Math.max(6, Math.round(measuredDuration || 32));
      const isStory = productionFlow === 'story_voiceover';

      const ai = getGeminiClient();
      const hasDetailedTranscript = transcriptText.trim().length >= 30;
      const extLower = audioFilePath ? path.extname(audioFilePath).toLowerCase() : '.mp3';
      const inferredMime =
        extLower === '.wav'
          ? 'audio/wav'
          : extLower === '.m4a' || extLower === '.mp4'
            ? 'audio/mp4'
            : extLower === '.ogg'
              ? 'audio/ogg'
              : extLower === '.webm'
                ? 'audio/webm'
                : 'audio/mpeg';
      const safeMime =
        audio.mimeType && audio.mimeType.startsWith('audio/') ? audio.mimeType : inferredMime;

      // Attach audio when we don't yet have a timestamped transcript (e.g. Lyria song or TTS voice-over)
      const audioPart =
        !hasDetailedTranscript && audioFilePath && fs.existsSync(audioFilePath)
          ? {
              inlineData: {
                mimeType: safeMime,
                data: fs.readFileSync(audioFilePath).toString('base64'),
              },
            }
          : null;

      // Use gemini-4-hydrogen for reliable structured scene timelines (or neon when selected)
      const plannerModel: AgentModelId =
        selectedAgentModel === 'gemini-4-neon' ? 'gemini-4-neon' : 'gemini-4-hydrogen';

      const flowPrompt = isStory
        ? `PRODUCTION FLOW: STORY SCRIPT & VOICE-OVER
- This is a narrated animated story synced to a generated voice-over track (NOT a song).
- Match each spoken narration or character dialogue line from the Story Script to the exact timestamps heard in the voice-over audio.
- For scenes spoken by "Narrator" (off-screen), set singingCharacterId = "" and lipSyncIntensity = "action_response".
- For scenes spoken by a specific on-screen character (e.g. "Speaker: Luna"), set singingCharacterId to that character's id and lipSyncIntensity = "full_singing" (used for on-screen talking lip-sync).
- Always set reuseSourceSceneIndex = 0 (stories do not repeat choruses).
- Use sectionType values: Intro (opening scene), Verse (story beat), Bridge (turning point), Outro (ending).`
        : `PRODUCTION FLOW: SONG & LYRICS
- This is a musical nursery rhyme video synced to song audio.
- Match each sung lyric phrase (from the Lyrics script and/or timestamped Song Transcription) to exact timestamps in the song audio.
- Vocal Mode is "${vocalMode}":
  * If "offscreen_singer": set singingCharacterId = "" and lipSyncIntensity = "action_response" (or "reaction_only" for pure instrumental).
  * If "onscreen_characters": set singingCharacterId to the singing cast character id and lipSyncIntensity = "full_singing".
  * If "mixed": honor the script's "Singer:" field — "Off-Screen" => singingCharacterId = "", action_response; named cast character => that character's id, full_singing.
- If a later chorus repeats an earlier chorus verbatim, set reuseSourceSceneIndex to the 1-based index of the earlier chorus scene (otherwise 0).`;

      const suggestedSceneCount = Math.max(2, Math.min(24, Math.round(totalDuration / 8)));
      const textPrompt = `You are a senior YouTube children's animation director recommending an exact audio-synced scene timeline for ToneCraft.

PROJECT:
- Title: ${title}
- Total Audio Duration: ${totalDuration} seconds (MUST cover 0s to ${totalDuration}s contiguously with ZERO gaps, targeting roughly ${suggestedSceneCount} scenes!)
- Art Style: ${visualStyle}
- Target Age: ${targetAge}
- Story Concept: ${concept || parsedScript.style || 'Cozy animated storybook production'}

CAST CHARACTERS:
${castSummary}

${flowPrompt}

DURATION-FREE ${isStory ? 'STORY SCRIPT' : 'SONG LYRICS'} (characters present, who is talking/singing, actions):
${scriptText.trim() || '(None provided — derive directly from audio & transcript)'}

${
  transcriptText.trim()
    ? `TIMESTAMPED TRANSCRIPTION WITH DURATIONS:\n${transcriptText.trim()}`
    : ''
}

REQUIREMENTS:
1. Partition 0s to ${totalDuration}s into contiguous, non-overlapping scenes (group short 3–4s transcript lines into natural 6–12s animated scenes where helpful). Each scene duration MUST be an integer between 4 and 14 seconds (or 4..10s if extendPreviousScene is true).
2. Respect every character presence ("Characters:") and speaker/singer ("Singer:" / "Speaker:") requested in the script.
3. For EVERY scene, write concise, production-ready prompts:
   - visualPrompt (1–2 sentences): vivid starting-frame staging in the "${visualStyle}" art style (environment, lighting, character positions, poses, props, expressions).
   - cameraMotion (1 sentence): specific animation & camera choreography paced explicitly for this scene's exact duration in seconds.
4. Set extendPreviousScene = true ONLY on scenes (index >= 2) that smoothly continue the exact same setting and motion from the previous scene and are <= 10s long.
5. Flag 1–3 strongest highlight scenes with isRecommendedShort = true + shortReason for 9:16 YouTube Shorts.
6. Also return a concise worldBible, characterContinuity, and storyArcSummary to seed the Project Director Memory File.`;

      const resp = await withRetryOnRateLimit(() =>
        ai.models.generateContent({
          model: plannerModel,
          contents: audioPart ? { parts: [audioPart, { text: textPrompt }] } : textPrompt,
          config: {
            maxOutputTokens: 16384,
            thinkingConfig: { thinkingLevel: getThinkingLevelForAgent(plannerModel) },
            responseMimeType: 'application/json',
            responseSchema: {
              type: Type.OBJECT,
              properties: {
                worldBible: { type: Type.STRING },
                characterContinuity: { type: Type.STRING },
                storyArcSummary: { type: Type.STRING },
                scenes: {
                  type: Type.ARRAY,
                  items: {
                    type: Type.OBJECT,
                    properties: {
                      title: { type: Type.STRING },
                      startSec: { type: Type.INTEGER },
                      endSec: { type: Type.INTEGER },
                      lyrics: { type: Type.STRING },
                      sectionType: { type: Type.STRING },
                      characterIds: { type: Type.ARRAY, items: { type: Type.STRING } },
                      singingCharacterId: { type: Type.STRING },
                      lipSyncIntensity: { type: Type.STRING },
                      visualPrompt: { type: Type.STRING },
                      cameraMotion: { type: Type.STRING },
                      extendPreviousScene: { type: Type.BOOLEAN },
                      isRecommendedShort: { type: Type.BOOLEAN },
                      shortReason: { type: Type.STRING },
                      reuseSourceSceneIndex: { type: Type.INTEGER },
                    },
                    required: [
                      'title',
                      'startSec',
                      'endSec',
                      'lyrics',
                      'sectionType',
                      'visualPrompt',
                      'cameraMotion',
                    ],
                  },
                },
              },
              required: ['worldBible', 'characterContinuity', 'storyArcSummary', 'scenes'],
            },
          },
        })
      );

      let parsedOut: {
        worldBible?: string;
        characterContinuity?: string;
        storyArcSummary?: string;
        scenes?: Array<Record<string, unknown>>;
      } = {};
      try {
        const cleanedJson = (resp.text || '{}')
          .trim()
          .replace(/^```json\s*/i, '')
          .replace(/^```\s*/i, '')
          .replace(/```$/i, '')
          .trim();
        parsedOut = JSON.parse(cleanedJson);
      } catch {
        parsedOut = {};
      }

      const rawScenes = Array.isArray(parsedOut.scenes) ? parsedOut.scenes : [];
      if (rawScenes.length === 0) {
        return res.status(502).json({ error: 'AI scene recommender returned no scenes. Please retry.' });
      }

      const validCastIds = new Set(activeCast.map((c) => c.id));
      let cursor = 0;

      const recommendedScenes: ScenePlan[] = rawScenes.map((item, idx) => {
        const rawStart = Number(item.startSec);
        const rawEnd = Number(item.endSec);
        const startSec = idx === 0 ? 0 : cursor;
        const isLast = idx === rawScenes.length - 1;
        const wantExtend = idx > 0 && Boolean(item.extendPreviousScene);
        const maxDur = wantExtend ? 10 : 15;
        let dur = Math.round(
          (Number.isFinite(rawEnd) ? rawEnd : startSec + 7) -
            (Number.isFinite(rawStart) ? rawStart : startSec)
        );
        if (isLast && totalDuration - startSec >= 3 && totalDuration - startSec <= maxDur) {
          dur = Math.round(totalDuration - startSec);
        }
        dur = Math.max(3, Math.min(maxDur, dur || 7));
        const endSec = startSec + dur;
        cursor = endSec;

        const mappedCast = Array.isArray(item.characterIds)
          ? (item.characterIds as string[]).filter((cid) => validCastIds.has(cid))
          : [];
        const finalCast =
          mappedCast.length > 0 ? mappedCast : activeCast[0]?.id ? [activeCast[0].id] : [];

        const sectionRaw = String(item.sectionType || (isStory ? 'Verse' : 'Verse'));
        const sectionType: ScenePlan['sectionType'] = [
          'Opening Music',
          'Hook',
          'Intro',
          'Verse',
          'Chorus',
          'Bridge',
          'Outro',
        ].includes(sectionRaw)
          ? (sectionRaw as ScenePlan['sectionType'])
          : isStory
            ? idx === 0
              ? 'Intro'
              : isLast
                ? 'Outro'
                : 'Verse'
            : 'Verse';

        const rawSinger = String(item.singingCharacterId || '').trim();
        let singingCharacterId =
          rawSinger && validCastIds.has(rawSinger) ? rawSinger : null;
        if (!isStory && vocalMode === 'offscreen_singer') {
          singingCharacterId = null;
        }
        if (singingCharacterId && !finalCast.includes(singingCharacterId)) {
          finalCast.unshift(singingCharacterId);
        }

        const lipRaw = String(item.lipSyncIntensity || '');
        const lipSyncIntensity: ScenePlan['lipSyncIntensity'] =
          lipRaw === 'action_response' ||
          lipRaw === 'full_singing' ||
          lipRaw === 'gentle_hum' ||
          lipRaw === 'reaction_only'
            ? (lipRaw as ScenePlan['lipSyncIntensity'])
            : singingCharacterId
              ? 'full_singing'
              : sectionType === 'Opening Music'
                ? 'reaction_only'
                : 'action_response';

        const reuseIdx = isStory ? 0 : Number(item.reuseSourceSceneIndex) || 0;
        const reuseSourceSceneId = reuseIdx > 0 && reuseIdx <= idx ? `scene_${reuseIdx}` : null;

        return {
          id: `scene_${idx + 1}`,
          index: idx + 1,
          title: String(item.title || `Scene ${idx + 1}`).slice(0, 120),
          startSec,
          endSec,
          durationSec: dur,
          lyrics: String(item.lyrics || '').slice(0, 2000),
          ideationNotes: '',
          sectionType,
          characterIds: finalCast,
          singingCharacterId,
          lipSyncIntensity,
          visualPrompt: String(item.visualPrompt || `Warm ${visualStyle} scene.`).slice(0, 2000),
          cameraMotion: String(
            item.cameraMotion || `Smooth ${dur}s animated camera motion synced to the audio.`
          ).slice(0, 400),
          extendPreviousScene: wantExtend && dur <= 10,
          draftFrameUrl: null,
          draftFrameStatus: 'idle',
          draftFrameModel: null,
          finalFrameUrl: null,
          finalFrameStatus: 'idle',
          finalFrameModel: null,
          finalFrameSize: null,
          repromptHistoryCount: 0,
          videoInteractionId16x9: null,
          videoInteractionId9x16: null,
          isRecommendedShort: Boolean(item.isRecommendedShort),
          shortReason: String(item.shortReason || 'Engaging highlight scene').slice(0, 400),
          includeInShort: Boolean(item.isRecommendedShort),
          reuseSourceSceneId,
          sceneApproved: false,
          clip16x9Url: null,
          clip9x16Url: null,
          status16x9: 'pending',
          status9x16: 'pending',
        };
      });

      // Ensure final scene cleanly touches totalDuration if there is a small rounding gap
      if (recommendedScenes.length > 0) {
        const lastSc = recommendedScenes[recommendedScenes.length - 1];
        if (lastSc.endSec < totalDuration && totalDuration - lastSc.startSec <= 15) {
          lastSc.endSec = totalDuration;
          lastSc.durationSec = Math.max(3, lastSc.endSec - lastSc.startSec);
        }
      }

      const memory: ProjectMemory = {
        worldBible: String(parsedOut.worldBible || `Consistent ${visualStyle} world for ${title}.`).slice(0, 2000),
        characterContinuity: String(
          parsedOut.characterContinuity ||
            activeCast.map((c) => `${c.name}: ${c.styleDna.slice(0, 140)}`).join(' | ')
        ).slice(0, 2000),
        storyArcSummary: String(parsedOut.storyArcSummary || concept || title).slice(0, 2000),
        userDirectives: '',
        sceneContinuityLog: recommendedScenes
          .map((s) => `S${s.index} (${s.startSec}-${s.endSec}s): ${s.title}${s.extendPreviousScene ? ' [Extends Prev]' : ''}`)
          .join('\n')
          .slice(0, 4000),
        updatedAt: new Date().toISOString(),
        version: 1,
      };
      saveProjectMemoryFile(projectId, title, memory);

      const creditsUsed = getAgentModelCredits(plannerModel, 'all');
      appendLedger({
        projectId,
        projectTitle: title,
        action: `AI Recommended ${recommendedScenes.length} Scenes (${isStory ? 'Story & Voice-Over' : 'Song & Lyrics'})`,
        model: plannerModel,
        credits: creditsUsed,
        estimatedUsd: Number((creditsUsed * CREDIT_RATES.usdPerCredit).toFixed(2)),
      });

      res.json({
        scenes: recommendedScenes,
        agentMemory: memory,
        modelUsed: plannerModel,
        creditsUsed,
      });
    } catch (err) {
      const formatted = formatApiError(err);
      res.status(formatted.status).json({ error: formatted.message, code: formatted.code });
    }
  });

  // 6C. Starting Frame Generator (Low-Res Draft for Cheap Reprompting OR Final High-Res Starting Frame)
  app.post('/api/projects/:id/generate-frame', async (req, res) => {
    try {
      const projectId = sanitizeId(req.params.id);
      const {
        tier = 'draft',
        scene,
        previousScene,
        aspectRatio = '16:9',
        imageModel,
        imageSize,
        repromptInstruction,
        useCurrentFrameAsBase,
        visualStyle,
        projectTitle,
        agentMemory,
        characters: passedCharacters,
      } = req.body as {
        tier?: 'draft' | 'final';
        scene: ScenePlan;
        previousScene?: ScenePlan | null;
        aspectRatio?: AspectRatioTarget;
        imageModel?: ImageModelId;
        imageSize?: ImageResolution;
        repromptInstruction?: string;
        useCurrentFrameAsBase?: boolean;
        visualStyle?: string;
        projectTitle?: string;
        agentMemory?: ProjectMemory | null;
        characters?: CharacterProfile[];
      };

      if (!scene?.id) {
        return res.status(400).json({ error: 'Scene payload is required to generate a starting frame.' });
      }

      const ai = getGeminiClient();
      const selectedModel: ImageModelId = isValidImageModel(imageModel)
        ? imageModel
        : tier === 'draft'
          ? DEFAULT_DRAFT_IMAGE_MODEL
          : DEFAULT_IMAGE_MODEL;

      const supportsResolution =
        selectedModel === 'gemini-3-pro-image' || selectedModel === 'gemini-nano-banana-3';
      const selectedSize: ImageResolution =
        tier === 'draft'
          ? '1K'
          : supportsResolution && isValidImageResolution(imageSize)
            ? imageSize
            : DEFAULT_IMAGE_SIZE;

      const allCharacters =
        Array.isArray(passedCharacters) && passedCharacters.length > 0
          ? passedCharacters
          : loadStoredCharacters();
      const sceneCharacters = allCharacters.filter((c) => scene.characterIds.includes(c.id));

      const parts: Array<
        { inlineData: { mimeType: string; data: string } } | { text: string }
      > = [];
      const refNotes: string[] = [];

      // Optional base frame when reprompting / editing an existing draft or final frame
      if (useCurrentFrameAsBase) {
        const baseUrl = scene.draftFrameUrl || scene.finalFrameUrl || '';
        const basePath = resolveLocalAssetPath(baseUrl);
        if (basePath) {
          parts.push({
            inlineData: {
              mimeType: guessImageMime(basePath),
              data: fs.readFileSync(basePath).toString('base64'),
            },
          });
          refNotes.push(
            `Reference ${parts.length} is the CURRENT STARTING FRAME to refine based on the user's reprompt instructions.`
          );
        }
      }

      // Include locked character reference sheets (up to 4)
      for (const ch of sceneCharacters.slice(0, 4)) {
        const imgUrl = ch.referenceImages[0];
        if (!imgUrl) continue;
        const localPath = resolveLocalAssetPath(imgUrl);
        if (localPath && parts.length < 5) {
          parts.push({
            inlineData: {
              mimeType: guessImageMime(localPath),
              data: fs.readFileSync(localPath).toString('base64'),
            },
          });
          refNotes.push(`Reference ${parts.length} is character ${ch.name} (${ch.role}): ${ch.styleDna.slice(0, 160)}`);
        }
      }

      // Include previous scene's frame for visual/lighting continuity if available
      const prevFrameUrl = previousScene?.finalFrameUrl || previousScene?.draftFrameUrl || '';
      const prevFramePath = prevFrameUrl ? resolveLocalAssetPath(prevFrameUrl) : null;
      if (prevFramePath && parts.length < 6) {
        parts.push({
          inlineData: {
            mimeType: guessImageMime(prevFramePath),
            data: fs.readFileSync(prevFramePath).toString('base64'),
          },
        });
        refNotes.push(
          `Reference ${parts.length} is the PREVIOUS SCENE (${previousScene?.title}) keyframe — match the world palette, lighting, and character scale for continuity.`
        );
      }

      const singer = scene.singingCharacterId
        ? sceneCharacters.find((c) => c.id === scene.singingCharacterId)
        : null;

      const promptLines = [
        `Children's nursery rhyme animated film STARTING KEYFRAME (${aspectRatio}).`,
        `Art Style: ${visualStyle || '3D Stop-Motion Felt Storybook'}.`,
        agentMemory?.worldBible ? `Project World Bible: ${agentMemory.worldBible.slice(0, 450)}` : '',
        refNotes.length > 0 ? `Visual References:\n${refNotes.join('\n')}` : '',
        `Scene ${scene.index}: "${scene.title}" (${scene.sectionType}).`,
        `Visual Staging: ${scene.visualPrompt}`,
        scene.ideationNotes?.trim() ? `Creator Ideation Notes: ${scene.ideationNotes.trim()}` : '',
        singer
          ? `${singer.name} is framed clearly as the on-screen singer.`
          : 'Off-screen singer: characters are mid-action with joyful, expressive poses (not lip-syncing to camera).',
        scene.cameraMotion ? `Camera Composition: ${scene.cameraMotion}.` : '',
        repromptInstruction?.trim()
          ? `IMPORTANT REPROMPT / EDIT CHANGE REQUESTED BY CREATOR: ${repromptInstruction.trim()}`
          : '',
        'Single crisp film still frame (first frame of the shot), clean storybook lighting, zero on-screen text, no subtitles, no UI overlays, no watermarks.',
      ].filter(Boolean);

      parts.push({ text: promptLines.join('\n\n') });

      const imageConfig: { aspectRatio: string; imageSize?: ImageResolution } = {
        aspectRatio,
      };
      if (supportsResolution && tier === 'final') {
        imageConfig.imageSize = selectedSize;
      }

      const response = await withRetryOnRateLimit(() =>
        ai.models.generateContent({
          model: selectedModel,
          contents: { parts },
          config: { imageConfig },
        })
      );

      let outData: string | null = null;
      let outMime = 'image/png';
      for (const part of response.candidates?.[0]?.content?.parts ?? []) {
        if ((part as { thought?: boolean }).thought) continue;
        if (part.inlineData?.data) {
          outData = part.inlineData.data;
          outMime = part.inlineData.mimeType || 'image/png';
          break;
        }
      }

      if (!outData) {
        return res.status(502).json({ error: 'Image model did not return a starting frame.' });
      }

      const rawExt = outMime.includes('png') ? '.png' : outMime.includes('webp') ? '.webp' : '.jpg';
      const stamp = `${Date.now()}_${crypto.randomBytes(3).toString('hex')}`;
      let finalFilename = `${projectId}_${sanitizeId(scene.id)}_${tier}_${stamp}${rawExt}`;
      let finalPath = path.join(OUTPUTS_DIR, finalFilename);
      fs.writeFileSync(finalPath, Buffer.from(outData, 'base64'));

      // For low-res draft frames, compact to 640px JPEG via FFmpeg so previews load instantaneously
      if (tier === 'draft') {
        const ffmpegOk = await checkFfmpeg();
        if (ffmpegOk) {
          const draftJpgName = `${projectId}_${sanitizeId(scene.id)}_draft_${stamp}.jpg`;
          const draftJpgPath = path.join(OUTPUTS_DIR, draftJpgName);
          const draftW = aspectRatio === '9:16' ? 360 : 640;
          const draftH = aspectRatio === '9:16' ? 640 : 360;
          try {
            await execFileAsync('ffmpeg', [
              '-y',
              '-i',
              finalPath,
              '-vf',
              `scale=${draftW}:${draftH}:force_original_aspect_ratio=increase,crop=${draftW}:${draftH}`,
              '-q:v',
              '6',
              draftJpgPath,
            ]);
            if (draftJpgPath !== finalPath && fs.existsSync(finalPath)) {
              fs.unlinkSync(finalPath);
            }
            finalFilename = draftJpgName;
            finalPath = draftJpgPath;
          } catch {
            // Keep original image if FFmpeg resize fails
          }
        }
      }

      const creditsUsed =
        tier === 'draft'
          ? getDraftFrameCredits(selectedModel)
          : getImageModelCredits(selectedModel, selectedSize);

      appendLedger({
        projectId,
        projectTitle: projectTitle || 'Nursery Rhyme Project',
        action:
          tier === 'draft'
            ? `Scene ${scene.index} Low-Res Draft Starting Frame${repromptInstruction?.trim() ? ' (Reprompt)' : ''}`
            : `Scene ${scene.index} Final Starting Frame (${selectedSize})`,
        model: selectedModel,
        credits: creditsUsed,
        estimatedUsd: Number((creditsUsed * CREDIT_RATES.usdPerCredit).toFixed(2)),
      });

      res.json({
        frameUrl: `/studio-files/outputs/${finalFilename}`,
        tier,
        modelUsed: selectedModel,
        imageSize: tier === 'draft' ? '640px low-res' : selectedSize,
        creditsUsed,
      });
    } catch (err) {
      const formatted = formatApiError(err);
      res.status(formatted.status).json({ error: formatted.message, code: formatted.code });
    }
  });

  // 7. Generate Single Scene AI Video Clip (Starting Keyframe Lock + Continuous Previous-Scene Extension)
  app.post('/api/projects/:id/generate-scene', async (req, res) => {
    const tempFiles: string[] = [];
    try {
      const projectId = sanitizeId(req.params.id);
      const {
        scene,
        previousScene,
        previousSourceScene,
        aspectRatio,
        resolution,
        videoModel,
        visualStyle,
        projectTitle,
        agentMemory,
        characters: passedCharacters,
      } = req.body as {
        scene: ScenePlan;
        previousScene?: ScenePlan | null;
        previousSourceScene?: ScenePlan | null;
        aspectRatio: AspectRatioTarget;
        resolution?: VideoResolution;
        videoModel?: VideoModelId;
        visualStyle: string;
        projectTitle: string;
        agentMemory?: ProjectMemory | null;
        characters?: CharacterProfile[];
      };

      if (!scene?.id) {
        return res.status(400).json({ error: 'Scene payload is required.' });
      }

      const selectedVideoModel: VideoModelId = isValidVideoModel(videoModel)
        ? videoModel
        : DEFAULT_VIDEO_MODEL;
      const selectedResolution: VideoResolution = isValidVideoResolution(resolution)
        ? resolution
        : DEFAULT_VIDEO_RESOLUTION;

      const videoAi = getGeminiBetaClient();
      const storedCharacters = loadStoredCharacters();
      const allCharacters =
        Array.isArray(passedCharacters) && passedCharacters.length > 0
          ? passedCharacters
          : storedCharacters;
      const sceneCharacters = allCharacters.filter((c) => scene.characterIds.includes(c.id));
      const singer = scene.singingCharacterId
        ? sceneCharacters.find((c) => c.id === scene.singingCharacterId) || null
        : null;

      const isExtension = Boolean(scene.extendPreviousScene && scene.index > 1);
      // Gemini Omni Flash video extension supports 3s..10s per turn; fresh shots support 3s..15s
      const clampedDuration = isExtension
        ? Math.max(3, Math.min(10, Math.round(scene.durationSec || 8)))
        : Math.max(3, Math.min(15, Math.round(scene.durationSec || 8)));

      const sceneNames = sceneCharacters.map((c) => c.name).join(', ') || 'The characters';
      const castPerformanceNotes = sceneCharacters
        .map((c) => (c.lipSyncStyle ? `${c.name}: ${c.lipSyncStyle}` : ''))
        .filter(Boolean)
        .join(' ');

      let performanceInstruction: string;
      if (scene.lipSyncIntensity === 'reaction_only') {
        performanceInstruction = `Instrumental musical segment (no singing on camera). ${sceneNames} move playfully, smile, and sway gently to the beat without mouthing words.`;
      } else if (scene.lipSyncIntensity === 'action_response' || !singer) {
        performanceInstruction = `OFF-SCREEN SINGER — DO NOT lip-sync or move character mouths as if singing. The song is sung by an off-screen vocalist/narrator. Instead, ${sceneNames} physically act out, gesture, play, and respond expressively to the rhyme lyrics over ${clampedDuration} seconds: "${scene.lyrics}". ${castPerformanceNotes}`;
      } else if (scene.lipSyncIntensity === 'gentle_hum') {
        performanceInstruction = `${singer.name} gently sings/hums along with warm smiles and rhythmic sway to the lyrics over ${clampedDuration} seconds: "${scene.lyrics}", while other characters perform actions and respond playfully to the rhyme. ${singer.lipSyncStyle || ''}`;
      } else {
        performanceInstruction = `${singer.name} clearly sings and lip-syncs naturally on-camera to the exact nursery rhyme lyrics over ${clampedDuration} seconds: "${scene.lyrics}", while other characters perform supportive actions and respond expressively to the rhyme. ${singer.lipSyncStyle || ''}`;
      }

      const framingInstruction =
        aspectRatio === '9:16'
          ? 'Vertical 9:16 YouTube Shorts framing: keep the featured character(s) and main action centered in the middle third with headroom for mobile UI.'
          : 'Widescreen 16:9 YouTube cinema framing with balanced storybook staging.';

      type VideoInputPart =
        | { type: 'image'; mime_type: string; data: string }
        | { type: 'video'; uri: string }
        | { type: 'text'; text: string };

      const uploadedFileNames: string[] = [];
      let prevClipPathForFallback: string | null = null;
      let resolvedPrevId: string | undefined;

      const buildPromptText = (mode: 'extension' | 'last_frame' | 'fresh', refNotes: string[]) =>
        [
          mode === 'extension'
            ? `SEAMLESS CONTINUOUS VIDEO EXTENSION (${clampedDuration} seconds) continuing directly from the exact last frame, lighting, character positions, and momentum of the previous scene without any jump cut. Art Style: ${visualStyle || '3D Stop-Motion Felt Storybook'}.`
            : mode === 'last_frame'
              ? `SEAMLESS CONTINUOUS SCENE CONTINUATION (${clampedDuration} seconds). Reference image 1 is the EXACT FINAL FRAME of Scene ${scene.index - 1}. Begin frame 1 matching this exact composition, lighting, background, and character positions with zero jump cut, then smoothly animate forward into Scene ${scene.index}. Art Style: ${visualStyle || '3D Stop-Motion Felt Storybook'}.`
              : `Children's nursery rhyme animation clip (${clampedDuration} seconds). Art Style: ${visualStyle || '3D Stop-Motion Felt Storybook'}.`,
          agentMemory?.worldBible ? `World Bible Continuity: ${agentMemory.worldBible.slice(0, 350)}` : '',
          refNotes.length > 0 ? `Strict Visual References:\n${refNotes.join('\n')}` : '',
          `Scene Action: ${scene.visualPrompt}`,
          scene.ideationNotes?.trim() ? `Creator Direction Notes: ${scene.ideationNotes.trim()}` : '',
          `Character Performance & Vocals: ${performanceInstruction}`,
          `Camera Direction: ${scene.cameraMotion}. ${framingInstruction}`,
          'Consistent lighting, smooth 24fps animation, child-friendly joyful expression, no on-screen text or watermarks.',
        ]
          .filter(Boolean)
          .join('\n\n');

      const attachCharacterRefs = (
        parts: VideoInputPart[],
        refNotes: string[],
        maxTotalParts: number,
        maxImagesPerChar: number
      ) => {
        for (const ch of sceneCharacters) {
          for (const imgUrl of ch.referenceImages.slice(0, maxImagesPerChar)) {
            if (parts.length >= maxTotalParts) return;
            const localPath = resolveLocalAssetPath(imgUrl);
            if (localPath) {
              parts.push({
                type: 'image',
                mime_type: guessImageMime(localPath),
                data: fs.readFileSync(localPath).toString('base64'),
              });
              refNotes.push(`Reference image ${parts.length} is ${ch.name} (${ch.role}): ${ch.styleDna.slice(0, 160)}`);
            }
          }
        }
      };

      const callOmniVideo = async (
        parts: VideoInputPart[],
        prevInteractionId?: string
      ) =>
        withRetryOnRateLimit(() =>
          videoAi.interactions.create(
            {
              model: selectedVideoModel,
              ...(prevInteractionId ? { previous_interaction_id: prevInteractionId } : {}),
              input: parts,
              background: false,
              store: true,
              stream: false,
              response_format: {
                type: 'video',
                aspect_ratio: aspectRatio,
                duration: `${clampedDuration}s`,
                resolution: selectedResolution,
              },
            },
            { timeout: 300000 }
          )
        );

      const extractVideoBuffer = async (interaction: Awaited<ReturnType<typeof callOmniVideo>>) => {
        let buf: Buffer | null = null;
        const videoPart = interaction.output_video;
        if (videoPart?.data) {
          buf = Buffer.from(videoPart.data, 'base64');
        } else if (videoPart?.uri) {
          const dlRes = await fetch(videoPart.uri, {
            headers: { 'x-goog-api-key': requireGeminiApiKey() },
          });
          if (dlRes.ok) {
            buf = Buffer.from(await dlRes.arrayBuffer());
          }
        } else if (Array.isArray(interaction.steps)) {
          for (const step of interaction.steps) {
            if (step.type === 'model_output' && Array.isArray(step.content)) {
              const vidBlock = step.content.find(
                (c): c is { type: 'video'; data?: string; uri?: string } => c.type === 'video'
              );
              if (vidBlock?.data) {
                buf = Buffer.from(vidBlock.data, 'base64');
                break;
              }
            }
          }
        }
        return buf;
      };

      const buildLastFrameContinuation = async (clipPath: string) => {
        const lastFramePath = path.join(
          OUTPUTS_DIR,
          `tmp_lastframe_${Date.now()}_${crypto.randomBytes(3).toString('hex')}.jpg`
        );
        tempFiles.push(lastFramePath);
        await execFileAsync('ffmpeg', [
          '-y',
          '-sseof',
          '-0.15',
          '-i',
          clipPath,
          '-frames:v',
          '1',
          '-q:v',
          '2',
          lastFramePath,
        ]);
        const lfParts: VideoInputPart[] = [
          {
            type: 'image',
            mime_type: 'image/jpeg',
            data: fs.readFileSync(lastFramePath).toString('base64'),
          },
        ];
        const lfNotes: string[] = [
          `Reference image 1 is the EXACT LAST FRAME of Scene ${scene.index - 1}. Continue smoothly from this exact frame with consistent characters, lighting, and setting.`,
        ];
        attachCharacterRefs(lfParts, lfNotes, 5, 1);
        lfParts.push({ type: 'text', text: buildPromptText('last_frame', lfNotes) });
        return callOmniVideo(lfParts);
      };

      let interaction: Awaited<ReturnType<typeof callOmniVideo>> | null = null;

      try {
        if (isExtension) {
          if (!previousScene) {
            return res.status(400).json({
              error: `Scene ${scene.index} is set to Extend Previous Scene, but Scene ${scene.index - 1} data was not provided.`,
            });
          }

          // Resolve reused source scene (e.g., if S14 reuses S4, inherit S4's interactionId & clipUrl!)
          let resolvedSource: ScenePlan | null = previousSourceScene || null;
          if (!resolvedSource && previousScene.reuseSourceSceneId) {
            const localProjects = readJsonFile<StudioProject[]>(PROJECTS_FILE, []);
            const localProj = localProjects.find((p) => p.id === projectId) || null;
            resolvedSource =
              localProj?.scenes?.find((s) => s.id === previousScene.reuseSourceSceneId) || null;
          }

          // Also recover missing interactionId/clipUrl from disk if client state was stale
          let diskPrev: ScenePlan | null = null;
          if (
            !(aspectRatio === '9:16'
              ? previousScene.videoInteractionId9x16 || resolvedSource?.videoInteractionId9x16
              : previousScene.videoInteractionId16x9 || resolvedSource?.videoInteractionId16x9)
          ) {
            const localProjects = readJsonFile<StudioProject[]>(PROJECTS_FILE, []);
            const localProj = localProjects.find((p) => p.id === projectId) || null;
            diskPrev =
              localProj?.scenes?.find((s) => s.id === (previousScene.reuseSourceSceneId || previousScene.id)) ||
              null;
          }

          const prevId =
            aspectRatio === '9:16'
              ? previousScene.videoInteractionId9x16 ||
                resolvedSource?.videoInteractionId9x16 ||
                diskPrev?.videoInteractionId9x16 ||
                null
              : previousScene.videoInteractionId16x9 ||
                resolvedSource?.videoInteractionId16x9 ||
                diskPrev?.videoInteractionId16x9 ||
                null;

          const prevClipUrl =
            aspectRatio === '9:16'
              ? previousScene.clip9x16Url ||
                resolvedSource?.clip9x16Url ||
                diskPrev?.clip9x16Url ||
                previousScene.clip16x9Url ||
                resolvedSource?.clip16x9Url ||
                diskPrev?.clip16x9Url ||
                null
              : previousScene.clip16x9Url ||
                resolvedSource?.clip16x9Url ||
                diskPrev?.clip16x9Url ||
                null;

          prevClipPathForFallback = prevClipUrl ? resolveLocalAssetPath(prevClipUrl) : null;
          if (prevId) resolvedPrevId = prevId;

          if (!resolvedPrevId && !prevClipPathForFallback) {
            return res.status(400).json({
              error: `Scene ${scene.index} is set to Extend Previous Scene — please generate Scene ${scene.index - 1}'s video clip first (or disable Extend Previous Scene).`,
            });
          }

          // Attempt 1: Native multi-turn extension via previous_interaction_id (fastest & highest continuity)
          if (resolvedPrevId) {
            try {
              const extParts: VideoInputPart[] = [];
              const extNotes: string[] = [];
              attachCharacterRefs(extParts, extNotes, 4, 1);
              extParts.push({ type: 'text', text: buildPromptText('extension', extNotes) });
              interaction = await callOmniVideo(extParts, resolvedPrevId);
            } catch (extErr) {
              console.warn(
                `[generate-scene] S${scene.index} previous_interaction_id extension failed, falling back to clip continuation:`,
                extErr instanceof Error ? extErr.message : extErr
              );
              if (!prevClipPathForFallback) throw extErr;
            }
          }

          // Attempt 2: Uploaded video extension via Files API (if no interactionId or Attempt 1 failed)
          if (!interaction && prevClipPathForFallback) {
            try {
              let uploadPath = prevClipPathForFallback;
              const ffmpegOk = await checkFfmpeg();
              if (ffmpegOk && (previousScene.durationSec || 8) > 10) {
                const trimmedPath = path.join(
                  OUTPUTS_DIR,
                  `tmp_ext_tail_${Date.now()}_${crypto.randomBytes(3).toString('hex')}.mp4`
                );
                tempFiles.push(trimmedPath);
                await execFileAsync('ffmpeg', [
                  '-y',
                  '-sseof',
                  '-9.5',
                  '-i',
                  prevClipPathForFallback,
                  '-c',
                  'copy',
                  trimmedPath,
                ]);
                uploadPath = trimmedPath;
              }

              let uploaded = await videoAi.files.upload({
                file: uploadPath,
                config: { mimeType: 'video/mp4' },
              });
              if (uploaded.name) uploadedFileNames.push(uploaded.name);
              for (let wait = 0; wait < 25 && uploaded.state === 'PROCESSING'; wait++) {
                await new Promise((resolve) => setTimeout(resolve, 1500));
                uploaded = await videoAi.files.get({ name: uploaded.name! });
              }
              if (uploaded.state !== 'ACTIVE' || !uploaded.uri) {
                throw new Error(`Previous scene clip upload failed (${uploaded.state}).`);
              }

              const uploadParts: VideoInputPart[] = [{ type: 'video', uri: uploaded.uri }];
              const uploadNotes: string[] = [];
              attachCharacterRefs(uploadParts, uploadNotes, 5, 1);
              uploadParts.push({ type: 'text', text: buildPromptText('extension', uploadNotes) });
              interaction = await callOmniVideo(uploadParts);
            } catch (uploadExtErr) {
              console.warn(
                `[generate-scene] S${scene.index} Files API video extension failed, falling back to FFmpeg exact last-frame continuation:`,
                uploadExtErr instanceof Error ? uploadExtErr.message : uploadExtErr
              );
              const ffmpegOk = await checkFfmpeg();
              if (!ffmpegOk) throw uploadExtErr;
              // Attempt 3: Guaranteed seamless continuation from exact last frame of previous clip
              interaction = await buildLastFrameContinuation(prevClipPathForFallback);
            }
          }
        } else {
          // Fresh shot: lock starting keyframe first if available (Final Frame > Draft Frame)
          const inputParts: VideoInputPart[] = [];
          const refNotes: string[] = [];
          const startFrameUrl = scene.finalFrameUrl || scene.draftFrameUrl || '';
          const startFramePath = startFrameUrl ? resolveLocalAssetPath(startFrameUrl) : null;
          if (startFramePath) {
            inputParts.push({
              type: 'image',
              mime_type: guessImageMime(startFramePath),
              data: fs.readFileSync(startFramePath).toString('base64'),
            });
            refNotes.push(
              `Reference image 1 is the APPROVED STARTING KEYFRAME of Scene ${scene.index}. Begin frame 1 matching this exact composition, character positions, outfits, background, and lighting, then animate smoothly forward.`
            );
          }
          attachCharacterRefs(inputParts, refNotes, 6, 2);
          inputParts.push({ type: 'text', text: buildPromptText('fresh', refNotes) });
          interaction = await callOmniVideo(inputParts);
        }

        const videoBuffer = interaction ? await extractVideoBuffer(interaction) : null;
        if (!videoBuffer) {
          return res.status(502).json({ error: 'Video generation completed without video bytes.' });
        }

        const ratioSlug = aspectRatio === '9:16' ? '9x16' : '16x9';
        const filename = `${projectId}_${sanitizeId(scene.id)}_${ratioSlug}_${Date.now()}.mp4`;
        const outPath = path.join(OUTPUTS_DIR, filename);
        fs.writeFileSync(outPath, videoBuffer);

        const perSec = getVideoCreditsPerSec(selectedResolution);
        const credits = clampedDuration * perSec;

        appendLedger({
          projectId,
          projectTitle: projectTitle || 'Nursery Rhyme Project',
          action: `Scene ${scene.index}${isExtension ? ' (Extended from prev)' : ''} (${aspectRatio} · ${clampedDuration}s · ${selectedResolution})`,
          model: `${selectedVideoModel} (${selectedResolution})`,
          credits,
          estimatedUsd: Number((credits * CREDIT_RATES.usdPerCredit).toFixed(2)),
        });

        // Increment reuse counter on stored characters if present locally
        if (storedCharacters.length > 0) {
          const updatedChars = storedCharacters.map((c) =>
            scene.characterIds.includes(c.id) ? { ...c, usedInProjects: Math.max(1, c.usedInProjects) } : c
          );
          writeJsonFile(CHARACTERS_FILE, updatedChars);
        }

        res.json({
          clipUrl: `/studio-files/outputs/${filename}`,
          interactionId: interaction?.id || null,
          extendedFromPrevious: isExtension,
          creditsUsed: credits,
          durationSec: clampedDuration,
          modelUsed: selectedVideoModel,
          resolutionUsed: selectedResolution,
        });
      } finally {
        for (const name of uploadedFileNames) {
          videoAi.files.delete({ name }).catch(() => {});
        }
      }
    } catch (err) {
      console.error('[generate-scene] Error:', err);
      const formatted = formatApiError(err);
      res.status(formatted.status).json({ error: formatted.message, code: formatted.code });
    } finally {
      for (const f of tempFiles) {
        try {
          if (fs.existsSync(f)) fs.unlinkSync(f);
        } catch {
          // ignore cleanup errors
        }
      }
    }
  });

  // 8. Real FFmpeg Master Audio-Synced Assembly (16:9 YouTube Long & 9:16 YouTube Shorts)
  app.post('/api/projects/:id/assemble', async (req, res) => {
    const workFiles: string[] = [];
    try {
      const projectId = sanitizeId(req.params.id);
      const {
        format,
        audio,
        scenes,
        characters: passedCharacters,
        burnSubtitles,
        upscale1080p,
        allowAnimaticFallback,
        shortsMode,
      } = req.body as {
        format: AspectRatioTarget;
        audio: AudioAsset;
        scenes: ScenePlan[];
        characters?: CharacterProfile[];
        burnSubtitles?: boolean;
        upscale1080p?: boolean;
        allowAnimaticFallback?: boolean;
        shortsMode?: 'reframe_highlights' | 'native_highlights' | 'native_full';
      };

      if (!audio?.url) {
        return res.status(400).json({ error: 'Project audio file is required for assembly.' });
      }
      const audioPath = resolveLocalAssetPath(audio.url);
      if (!audioPath) {
        return res.status(404).json({ error: 'Master audio file not found on server.' });
      }

      const targetScenes =
        format === '9:16' && shortsMode !== 'native_full'
          ? scenes.filter((s) => s.includeInShort)
          : scenes;

      if (targetScenes.length === 0) {
        return res.status(400).json({
          error:
            format === '9:16'
              ? 'Select at least one highlight scene for 9:16 YouTube Shorts before exporting.'
              : 'No scenes found in timeline.',
        });
      }

      const targetW = format === '9:16' ? 1080 : upscale1080p ? 1920 : 1280;
      const targetH = format === '9:16' ? 1920 : upscale1080p ? 1080 : 720;

      const characters =
        Array.isArray(passedCharacters) && passedCharacters.length > 0
          ? passedCharacters
          : loadStoredCharacters();
      const sceneMap = new Map(scenes.map((s) => [s.id, s]));
      const preparedVideoSegments: string[] = [];
      const preparedAudioSegments: string[] = [];
      let isAnimaticPreview = false;

      const stamp = `${Date.now()}_${crypto.randomBytes(3).toString('hex')}`;

      for (let i = 0; i < targetScenes.length; i++) {
        const sc = targetScenes[i];
        const sourceScene = sc.reuseSourceSceneId ? sceneMap.get(sc.reuseSourceSceneId) || sc : sc;
        const dur = Math.max(1, Number((sc.endSec - sc.startSec).toFixed(2)) || sc.durationSec || 8);

        // Pick clip URL: native 9:16 -> 16:9 (smart vertical crop if 9:16) -> animatic fallback
        const clipUrl =
          format === '9:16'
            ? sourceScene.clip9x16Url || sourceScene.clip16x9Url
            : sourceScene.clip16x9Url;

        const clipPath = clipUrl ? resolveLocalAssetPath(clipUrl) : null;
        const segVideoPath = path.join(OUTPUTS_DIR, `tmp_v_${stamp}_${i}.mp4`);
        workFiles.push(segVideoPath);

        if (clipPath) {
          // Normalize real AI video clip to exact duration, 24fps, and exact target aspect ratio (smart center crop for 9:16)
          const vf = `scale=${targetW}:${targetH}:force_original_aspect_ratio=increase,crop=${targetW}:${targetH},fps=24,format=yuv420p`;
          await execFileAsync('ffmpeg', [
            '-y',
            '-stream_loop',
            '-1',
            '-i',
            clipPath,
            '-t',
            String(dur),
            '-vf',
            vf,
            '-an',
            '-c:v',
            'libx264',
            '-preset',
            'veryfast',
            '-crf',
            '20',
            segVideoPath,
          ]);
        } else if (allowAnimaticFallback) {
          // Zero-credit synced storyboard animatic preview using approved starting frame or character/scene artwork
          isAnimaticPreview = true;
          const leadChar = characters.find((c) => c.id === (sc.singingCharacterId || sc.characterIds[0]));
          const fallbackImgUrl =
            sourceScene.finalFrameUrl ||
            sourceScene.draftFrameUrl ||
            (i === 0 ? STARTER_ASSET_URLS.meadow : leadChar?.referenceImages[0]) ||
            STARTER_ASSET_URLS.meadow;
          const imgPath =
            resolveLocalAssetPath(fallbackImgUrl) || resolveLocalAssetPath(STARTER_ASSET_URLS.meadow)!;

          // Smooth subtle zoom + scale/crop to exact 16:9 or 9:16
          const vf = `scale=${targetW}:${targetH}:force_original_aspect_ratio=increase,crop=${targetW}:${targetH},fps=24,format=yuv420p`;
          await execFileAsync('ffmpeg', [
            '-y',
            '-loop',
            '1',
            '-i',
            imgPath,
            '-t',
            String(dur),
            '-vf',
            vf,
            '-an',
            '-c:v',
            'libx264',
            '-preset',
            'ultrafast',
            '-crf',
            '23',
            segVideoPath,
          ]);
        } else {
          return res.status(400).json({
            error: `Scene ${sc.index} does not have a generated AI video clip yet. Generate all scenes first, or use "Render Synced Animatic Preview (0 Credits)".`,
          });
        }

        preparedVideoSegments.push(segVideoPath);

        // Slice exact matching audio window from the master nursery rhyme audio
        const segAudioPath = path.join(OUTPUTS_DIR, `tmp_a_${stamp}_${i}.aac`);
        workFiles.push(segAudioPath);
        await execFileAsync('ffmpeg', [
          '-y',
          '-ss',
          String(Math.max(0, sc.startSec)),
          '-t',
          String(dur),
          '-i',
          audioPath,
          '-vn',
          '-c:a',
          'aac',
          '-ar',
          '44100',
          '-ac',
          '2',
          '-b:a',
          '192k',
          segAudioPath,
        ]);
        preparedAudioSegments.push(segAudioPath);
      }

      // Concatenate video segments
      const vListPath = path.join(OUTPUTS_DIR, `tmp_vlist_${stamp}.txt`);
      const aListPath = path.join(OUTPUTS_DIR, `tmp_alist_${stamp}.txt`);
      workFiles.push(vListPath, aListPath);

      fs.writeFileSync(
        vListPath,
        preparedVideoSegments.map((p) => `file '${p.replace(/'/g, "'\\''")}'`).join('\n'),
        'utf-8'
      );
      fs.writeFileSync(
        aListPath,
        preparedAudioSegments.map((p) => `file '${p.replace(/'/g, "'\\''")}'`).join('\n'),
        'utf-8'
      );

      const concatVideoPath = path.join(OUTPUTS_DIR, `tmp_vconcat_${stamp}.mp4`);
      const concatAudioPath = path.join(OUTPUTS_DIR, `tmp_aconcat_${stamp}.m4a`);
      workFiles.push(concatVideoPath, concatAudioPath);

      await execFileAsync('ffmpeg', [
        '-y',
        '-f',
        'concat',
        '-safe',
        '0',
        '-i',
        vListPath,
        '-c',
        'copy',
        concatVideoPath,
      ]);

      await execFileAsync('ffmpeg', [
        '-y',
        '-f',
        'concat',
        '-safe',
        '0',
        '-i',
        aListPath,
        '-c',
        'copy',
        concatAudioPath,
      ]);

      // Optional synchronized karaoke lyrics SRT
      let srtPath: string | null = null;
      if (burnSubtitles) {
        srtPath = path.join(OUTPUTS_DIR, `tmp_subs_${stamp}.srt`);
        workFiles.push(srtPath);
        let cursor = 0;
        const srtBlocks = targetScenes
          .map((sc, idx) => {
            const dur = Math.max(1, Number((sc.endSec - sc.startSec).toFixed(2)) || sc.durationSec || 8);
            const start = cursor;
            const end = cursor + dur;
            cursor = end;
            const cleanText = (sc.lyrics || sc.title).replace(/\r?\n/g, ' ').trim();
            return `${idx + 1}\n${formatSrtTime(start)} --> ${formatSrtTime(end)}\n${cleanText}\n`;
          })
          .join('\n');
        fs.writeFileSync(srtPath, srtBlocks, 'utf-8');
      }

      const ratioTag = format === '9:16' ? 'youtube_shorts_9x16' : 'youtube_long_16x9';
      const modeTag = isAnimaticPreview ? 'animatic' : 'master';
      const finalFilename = `${projectId}_${ratioTag}_${modeTag}_${Date.now()}.mp4`;
      const finalOutPath = path.join(OUTPUTS_DIR, finalFilename);

      const finalArgs = ['-y', '-i', concatVideoPath, '-i', concatAudioPath];
      if (srtPath) {
        const escapedSrt = srtPath.replace(/\\/g, '/').replace(/:/g, '\\:');
        const fontSize = format === '9:16' ? 20 : 22;
        const marginV = format === '9:16' ? 120 : 42;
        finalArgs.push(
          '-vf',
          `subtitles='${escapedSrt}':force_style='FontName=DejaVu Sans,FontSize=${fontSize},PrimaryColour=&H00FFFFFF,OutlineColour=&H00000000,BorderStyle=1,Outline=2,Shadow=1,Alignment=2,MarginV=${marginV}'`,
          '-c:v',
          'libx264',
          '-preset',
          'veryfast',
          '-crf',
          '20'
        );
      } else {
        finalArgs.push('-c:v', 'copy');
      }

      finalArgs.push('-c:a', 'aac', '-b:a', '192k', '-map', '0:v:0', '-map', '1:a:0', '-shortest', '-movflags', '+faststart', finalOutPath);

      await execFileAsync('ffmpeg', finalArgs);

      const totalDuration = targetScenes.reduce(
        (sum, sc) => sum + Math.max(1, Math.round((sc.endSec - sc.startSec) || sc.durationSec)),
        0
      );

      res.json({
        output: {
          format,
          mode: isAnimaticPreview
            ? 'Synced Storyboard Animatic (0 Credits)'
            : format === '9:16' && shortsMode === 'reframe_highlights'
              ? 'FFmpeg Smart 9:16 Highlight Reframe (0 Extra Credits)'
              : format === '9:16'
                ? 'Native 9:16 AI Shorts Master'
                : '16:9 YouTube Long Master',
          url: `/studio-files/outputs/${finalFilename}`,
          filename: finalFilename,
          durationSec: totalDuration,
          sceneCount: targetScenes.length,
          renderedAt: new Date().toISOString(),
          isAnimaticPreview,
        },
      });
    } catch (err) {
      const formatted = formatApiError(err);
      res.status(formatted.status).json({ error: formatted.message });
    } finally {
      for (const f of workFiles) {
        try {
          if (fs.existsSync(f)) fs.unlinkSync(f);
        } catch {
          // ignore cleanup failure
        }
      }
    }
  });

  // 9. Credits Ledger
  app.get('/api/ledger', (_req, res) => {
    const ledger = readJsonFile<CreditLedgerEntry[]>(LEDGER_FILE, []);
    res.json({ ledger });
  });

  // Ensure unmatched /api routes and /api errors always return JSON (never HTML)
  app.use('/api', (_req, res) => {
    res.status(404).json({ error: 'API endpoint not found.' });
  });

  app.use(
    '/api',
    (
      err: unknown,
      _req: express.Request,
      res: express.Response,
      _next: express.NextFunction
    ) => {
      const formatted = formatApiError(err);
      res.status(formatted.status).json({ error: formatted.message, code: formatted.code });
    }
  );

  // Vite middleware in dev, static dist in production
  if (process.env.NODE_ENV !== 'production') {
    const { createServer: createViteServer } = await import('vite');
    const vite = await createViteServer({
      server: {
        middlewareMode: true,
        hmr: false,
      },
      appType: 'spa',
    });
    app.use(vite.middlewares);
  } else {
    const distPath = path.join(ROOT_DIR, 'dist');
    app.use(express.static(distPath));
    app.get('*', (_req, res) => {
      res.sendFile(path.join(distPath, 'index.html'));
    });
  }

  const PORT = Number(process.env.PORT) || 3000;
  app.listen(PORT, '0.0.0.0', () => {
    console.log(`ToneCraft server running on http://localhost:${PORT}`);
  });
}

startServer().catch((err) => {
  console.error('Failed to start ToneCraft server:', err);
  process.exit(1);
});
