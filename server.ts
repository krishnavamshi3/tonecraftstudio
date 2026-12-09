import 'dotenv/config';
import express from 'express';
import multer from 'multer';
import path from 'path';
import fs from 'fs';
import crypto from 'crypto';
import { execFile } from 'child_process';
import { promisify } from 'util';
import { fileURLToPath } from 'url';
import { GoogleGenAI, Type } from '@google/genai';
import { createServer as createViteServer } from 'vite';
import type {
  AspectRatioTarget,
  AudioAsset,
  CharacterProfile,
  CreditLedgerEntry,
  ScenePlan,
  StudioProject,
} from './src/types';
import { CREDIT_RATES } from './src/lib/credits';

const execFileAsync = promisify(execFile);
const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const ROOT_DIR = __dirname;

const DATA_DIR = path.join(ROOT_DIR, 'studio-data');
const UPLOADS_DIR = path.join(DATA_DIR, 'uploads');
const OUTPUTS_DIR = path.join(DATA_DIR, 'outputs');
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
  for (const dir of [DATA_DIR, UPLOADS_DIR, OUTPUTS_DIR]) {
    if (!fs.existsSync(dir)) {
      fs.mkdirSync(dir, { recursive: true });
    }
  }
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

function seedStarterCharacters(): CharacterProfile[] {
  const existing = readJsonFile<CharacterProfile[]>(CHARACTERS_FILE, []);
  if (existing.length > 0) return existing;
  const now = new Date().toISOString();
  const starters: CharacterProfile[] = [
    {
      id: 'char_luna',
      name: 'Luna',
      role: 'Lead Singer',
      source: 'starter_vault',
      styleDna:
        '4-year-old stylized 3D clay-and-felt storybook girl, curly dark brown hair in two puff buns with beige ribbons, sky-blue knit sweater with cream stars, dark corduroy trousers, brown lace-up boots, soft studio rim light.',
      lipSyncStyle: 'Expressive cheerful singing mouth shapes, bright eye contact with camera, gentle rhythmic head sway.',
      accentColor: '#2563EB',
      referenceImages: [STARTER_ASSET_URLS.luna],
      usedInProjects: 1,
      createdAt: now,
    },
    {
      id: 'char_milo',
      name: 'Milo the Bear',
      role: 'Co-Star',
      source: 'starter_vault',
      styleDna:
        'Stop-motion wool felt honey-brown bear cub, mustard chunky knit scarf, rolled-cuff denim overalls with brass buttons, warm friendly eyes, tactile miniature storybook scale.',
      lipSyncStyle: 'Warm rounded mouth movement on chorus lines, clapping paws and playful rhythmic bounce.',
      accentColor: '#D97706',
      referenceImages: [STARTER_ASSET_URLS.milo],
      usedInProjects: 1,
      createdAt: now,
    },
    {
      id: 'char_pip',
      name: 'Pip the Owl',
      role: 'Sidekick',
      source: 'starter_vault',
      styleDna:
        'Miniature felt baby barn owl with cream and soft lavender-gray layered feathers, big golden eyes, tiny navy knit pom-pom beanie, perched or fluttering gently.',
      lipSyncStyle: 'Small rhythmic beak opening on high notes, curious head tilts and wing flutters.',
      accentColor: '#7C3AED',
      referenceImages: [STARTER_ASSET_URLS.pip],
      usedInProjects: 1,
      createdAt: now,
    },
  ];
  writeJsonFile(CHARACTERS_FILE, starters);
  return starters;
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
  castIds: string[]
): ScenePlan[] {
  const safeDuration = Math.max(6, Math.round(durationSec));
  // Aim for optimal 8s-12s clips to minimize Gemini Omni Flash calls & maximize lip-sync flow
  const targetChunk = safeDuration <= 24 ? 8 : safeDuration <= 60 ? 10 : 12;
  const count = Math.max(1, Math.round(safeDuration / targetChunk));
  const lead = castIds[0] || 'char_luna';
  const coStar = castIds[1] || lead;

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
      lyrics: `[Enter or transcribe exact nursery rhyme lyrics for ${cursor}s–${cursor + actualDur}s]`,
      sectionType,
      characterIds: i % 2 === 0 ? [lead, ...(coStar !== lead ? [coStar] : [])] : castIds.slice(0, 3),
      singingCharacterId: lead,
      lipSyncIntensity: i === count - 1 ? 'gentle_hum' : 'full_singing',
      visualPrompt: `${concept || 'Warm storybook nursery rhyme scene'} — Scene ${i + 1} featuring expressive singing lip movement and playful movement synced to the beat.`,
      cameraMotion: i % 2 === 0 ? 'Gentle push-in medium close-up' : 'Smooth storybook pan',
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
  seedStarterCharacters();

  const app = express();
  app.use(express.json({ limit: '25mb' }));
  app.use('/studio-files', express.static(DATA_DIR));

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
    uploadImage.array('images', 3)(req, res, (err) => {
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
        transcription: 'gemini-3.5-transcribe',
        planner: 'gemini-4-hydrogen',
        image: 'gemini-3.1-flash-lite-image',
        video: 'gemini-omni-1.2-flash',
      },
    });
  });

  // 2. Reusable Character Vault CRUD
  app.get('/api/characters', (_req, res) => {
    const chars = seedStarterCharacters();
    res.json({ characters: chars });
  });

  app.post('/api/characters', handleImageUpload, (req, res) => {
    try {
      const files = (req.files as Express.Multer.File[]) || [];
      const name = String(req.body.name || '').trim();
      const role = String(req.body.role || 'Co-Star') as CharacterProfile['role'];
      const styleDna = String(req.body.styleDna || '').trim();
      const lipSyncStyle = String(
        req.body.lipSyncStyle || 'Natural expressive singing lip sync matched to nursery rhyme tempo.'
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

      const characters = seedStarterCharacters();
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
    const id = sanitizeId(req.params.id);
    const characters = seedStarterCharacters();
    const idx = characters.findIndex((c) => c.id === id);
    if (idx === -1) return res.status(404).json({ error: 'Character not found.' });

    const files = (req.files as Express.Multer.File[]) || [];
    const addedImages = files.map((f) => `/studio-files/uploads/${f.filename}`);
    const current = characters[idx];
    const nextProjectId =
      req.body.projectId !== undefined
        ? req.body.projectId
          ? sanitizeId(String(req.body.projectId))
          : null
        : current.projectId ?? null;

    characters[idx] = {
      ...current,
      projectId: nextProjectId,
      name: req.body.name ? String(req.body.name).trim() : current.name,
      role: req.body.role ? (String(req.body.role) as CharacterProfile['role']) : current.role,
      styleDna: req.body.styleDna !== undefined ? String(req.body.styleDna).trim() : current.styleDna,
      lipSyncStyle:
        req.body.lipSyncStyle !== undefined
          ? String(req.body.lipSyncStyle).trim()
          : current.lipSyncStyle,
      accentColor: req.body.accentColor ? String(req.body.accentColor) : current.accentColor,
      referenceImages: [...current.referenceImages, ...addedImages].slice(0, 4),
    };
    writeJsonFile(CHARACTERS_FILE, characters);
    res.json({ character: characters[idx] });
  });

  app.delete('/api/characters/:id', (req, res) => {
    const id = sanitizeId(req.params.id);
    const characters = seedStarterCharacters();
    const filtered = characters.filter((c) => c.id !== id);
    writeJsonFile(CHARACTERS_FILE, filtered);
    res.json({ ok: true });
  });

  // 3. AI Custom Character Generator (Nano Banana / Gemini Flash Image)
  app.post('/api/characters/generate', async (req, res) => {
    try {
      const ai = getGeminiClient();
      const { name, role, prompt, lipSyncStyle, quality, projectId, projectTitle } = req.body as {
        name?: string;
        role?: CharacterProfile['role'];
        prompt?: string;
        lipSyncStyle?: string;
        quality?: 'fast' | 'pro';
        projectId?: string | null;
        projectTitle?: string;
      };

      if (!name?.trim() || !prompt?.trim()) {
        return res.status(400).json({ error: 'Character name and visual description are required.' });
      }

      const model = quality === 'pro' ? 'gemini-nano-banana-3' : 'gemini-3.1-flash-lite-image';
      const fullPrompt = `Children's animation production character reference portrait, front-facing character sheet pose on a clean neutral light-gray studio backdrop, crisp consistent details for multi-scene video continuity, no text, no watermark: ${prompt.trim()}`;

      const interaction = await ai.interactions.create({
        model,
        input: fullPrompt,
        response_format: {
          type: 'image',
          aspect_ratio: '1:1',
          image_size: '1K',
        },
      });

      const outImg = interaction.output_image;
      if (!outImg?.data) {
        return res.status(502).json({ error: 'Image model did not return an image asset.' });
      }

      const ext = outImg.mime_type?.includes('png') ? '.png' : '.jpg';
      const filename = `char_ai_${Date.now()}_${crypto.randomBytes(3).toString('hex')}${ext}`;
      fs.writeFileSync(path.join(UPLOADS_DIR, filename), Buffer.from(outImg.data, 'base64'));

      const scopedProjectId = projectId ? sanitizeId(String(projectId)) : null;
      const characters = seedStarterCharacters();
      const created: CharacterProfile = {
        id: `char_${crypto.randomBytes(5).toString('hex')}`,
        projectId: scopedProjectId,
        name: name.trim(),
        role: role || 'Co-Star',
        source: 'ai_generated',
        styleDna: prompt.trim(),
        lipSyncStyle:
          lipSyncStyle?.trim() ||
          'Cheerful animated singing mouth shapes aligned cleanly to nursery rhyme lyrics.',
        accentColor: '#2563EB',
        referenceImages: [`/studio-files/uploads/${filename}`],
        usedInProjects: 0,
        createdAt: new Date().toISOString(),
      };

      characters.unshift(created);
      writeJsonFile(CHARACTERS_FILE, characters);

      const credits = quality === 'pro' ? CREDIT_RATES.characterGenPro : CREDIT_RATES.characterGenFast;
      appendLedger({
        projectId: scopedProjectId || 'vault',
        projectTitle: scopedProjectId ? projectTitle || 'Project Character' : 'Global Character Vault',
        action: `Generated ${scopedProjectId ? 'project' : 'global'} character "${created.name}"`,
        model,
        credits,
        estimatedUsd: Number((credits * CREDIT_RATES.usdPerCredit).toFixed(2)),
      });

      res.status(201).json({ character: created });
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
      castCharacterIds: payload.castCharacterIds || ['char_luna', 'char_milo', 'char_pip'],
      scenes: payload.scenes || [],
      deliverables: payload.deliverables || {
        generate16x9: true,
        generate9x16: true,
        shortsMode: 'reframe_highlights',
        resolution: '720p',
        upscaleTo1080pWithFfmpeg: true,
        burnSubtitles: true,
        enableChorusReuse: true,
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
    const now = new Date().toISOString();
    const updated: StudioProject = {
      ...(idx >= 0 ? projects[idx] : {}),
      ...req.body,
      id,
      updatedAt: now,
    };
    if (idx >= 0) projects[idx] = updated;
    else projects.unshift(updated);

    writeJsonFile(PROJECTS_FILE, projects);
    res.json({ project: updated });
  });

  app.delete('/api/projects/:id', (req, res) => {
    const id = sanitizeId(req.params.id);
    const projects = readJsonFile<StudioProject[]>(PROJECTS_FILE, []);
    const filtered = projects.filter((p) => p.id !== id);
    writeJsonFile(PROJECTS_FILE, filtered);
    res.json({ ok: true });
  });

  // 6. Audio Analysis & Scene Timeline Planner (AI or Zero-Credit Local Beat Grid)
  app.post('/api/projects/:id/analyze', async (req, res) => {
    try {
      const id = sanitizeId(req.params.id);
      const { mode, audio, concept, visualStyle, castCharacterIds, title } = req.body as {
        mode: 'ai' | 'local_grid';
        audio: AudioAsset;
        concept: string;
        visualStyle: string;
        castCharacterIds: string[];
        title: string;
      };

      if (!audio?.url) {
        return res.status(400).json({ error: 'Upload or load a nursery rhyme audio file first.' });
      }

      const characters = seedStarterCharacters();
      const cast = characters.filter((c) => (castCharacterIds || []).includes(c.id));
      const activeCast = cast.length > 0 ? cast : characters.slice(0, 3);

      // Local zero-credit beat grid builder (works even before API key is added)
      if (mode === 'local_grid') {
        const scenes = audio.isSample
          ? buildSampleTwinkleScenes(activeCast.map((c) => c.id))
          : buildLocalBeatGridScenes(audio.durationSec, concept, activeCast.map((c) => c.id));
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
      const castSummary = activeCast
        .map((c) => `- id: "${c.id}", name: "${c.name}", role: "${c.role}", style: "${c.styleDna}"`)
        .join('\n');

      const plannerResp = await ai.models.generateContent({
        model: 'gemini-4-hydrogen',
        contents: `You are a YouTube children's animation director planning a lip-synced nursery rhyme video.
Song Title: ${title || 'Nursery Rhyme'}
Total Audio Duration: ${totalDuration} seconds
Story Concept: ${concept || 'Cozy musical nursery rhyme adventure'}
Art Style: ${visualStyle || '3D Stop-Motion Felt Storybook'}
Available Reusable Cast Characters:
${castSummary}

Transcribed Lyrics:
${transcript || '(Instrumental or faint vocal track — segment musically across the duration)'}

Task:
1. Partition the entire ${totalDuration}s audio timeline into contiguous, non-overlapping scenes from 0 to ${totalDuration}s.
2. Each scene duration MUST be an integer between 4 and 14 seconds (prefer 8s–12s to minimize AI video calls and keep lip-sync continuous).
3. Map the exact lyric lines spoken/sung in each scene and assign which characterId is singing (lip-syncing) and which characterIds appear.
4. Detect repeated identical chorus scenes: if a later chorus repeats an earlier chorus verbatim, set reuseSourceSceneIndex to the 1-based index of the earlier scene to save credits (otherwise 0).
5. Recommend 1 to 3 highest-energy hook/chorus scenes (total ~15s–30s) as isRecommendedShort = true for 9:16 YouTube Shorts so the creator does not pay to render the full song vertically. Provide a crisp shortReason.`,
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
        const finalCast = mappedCast.length > 0 ? mappedCast : [activeCast[0].id];
        const singingId =
          typeof item.singingCharacterId === 'string' && validCastIds.has(item.singingCharacterId)
            ? item.singingCharacterId
            : finalCast[0];

        const reuseIdx = Number(item.reuseSourceSceneIndex) || 0;
        const reuseSourceSceneId = reuseIdx > 0 && reuseIdx <= idx ? `scene_${reuseIdx}` : null;

        const sectionRaw = String(item.sectionType || 'Verse');
        const sectionType: ScenePlan['sectionType'] = ['Intro', 'Verse', 'Chorus', 'Bridge', 'Outro'].includes(
          sectionRaw
        )
          ? (sectionRaw as ScenePlan['sectionType'])
          : 'Verse';

        const lipRaw = String(item.lipSyncIntensity || 'full_singing');
        const lipSyncIntensity: ScenePlan['lipSyncIntensity'] = [
          'full_singing',
          'gentle_hum',
          'reaction_only',
        ].includes(lipRaw)
          ? (lipRaw as ScenePlan['lipSyncIntensity'])
          : 'full_singing';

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

  // 7. Generate Single Scene AI Video Clip via Gemini Omni Flash (with Reusable Character Consistency)
  app.post('/api/projects/:id/generate-scene', async (req, res) => {
    try {
      const projectId = sanitizeId(req.params.id);
      const { scene, aspectRatio, resolution, visualStyle, projectTitle } = req.body as {
        scene: ScenePlan;
        aspectRatio: AspectRatioTarget;
        resolution: '720p' | '1080p';
        visualStyle: string;
        projectTitle: string;
      };

      if (!scene?.id) {
        return res.status(400).json({ error: 'Scene payload is required.' });
      }

      const videoAi = getGeminiBetaClient();
      const allCharacters = seedStarterCharacters();
      const sceneCharacters = allCharacters.filter((c) => scene.characterIds.includes(c.id));
      const singer = sceneCharacters.find((c) => c.id === scene.singingCharacterId) || sceneCharacters[0];

      // Build reference image parts (up to 6 images supported by gemini-omni-1.2-flash)
      const inputParts: Array<
        { type: 'image'; mime_type: string; data: string } | { type: 'text'; text: string }
      > = [];
      const refNotes: string[] = [];

      for (const ch of sceneCharacters) {
        for (const imgUrl of ch.referenceImages.slice(0, 2)) {
          if (inputParts.length >= 6) break;
          const localPath = resolveLocalAssetPath(imgUrl);
          if (localPath) {
            const bytes = fs.readFileSync(localPath).toString('base64');
            inputParts.push({
              type: 'image',
              mime_type: guessImageMime(localPath),
              data: bytes,
            });
            refNotes.push(`Reference image ${inputParts.length} is ${ch.name} (${ch.role}): ${ch.styleDna}`);
          }
        }
      }

      const clampedDuration = Math.max(3, Math.min(15, Math.round(scene.durationSec || 8)));
      const lipInstruction =
        scene.lipSyncIntensity === 'reaction_only'
          ? 'Characters react happily and rhythmically without singing.'
          : `${singer?.name || 'The main character'} clearly sings and lip-syncs naturally on-camera to the exact nursery rhyme lyrics over ${clampedDuration} seconds: "${scene.lyrics}". ${singer?.lipSyncStyle || ''}`;

      const framingInstruction =
        aspectRatio === '9:16'
          ? 'Vertical 9:16 YouTube Shorts framing: keep the singing character centered in the middle third with headroom for mobile UI.'
          : 'Widescreen 16:9 YouTube cinema framing with balanced storybook staging.';

      const videoPrompt = [
        `Children's nursery rhyme animation clip (${clampedDuration} seconds). Art Style: ${visualStyle || '3D Stop-Motion Felt Storybook'}.`,
        refNotes.length > 0 ? `Maintain strict visual identity with the provided character reference images:\n${refNotes.join('\n')}` : '',
        `Scene Action: ${scene.visualPrompt}`,
        `Lip-Sync & Performance: ${lipInstruction}`,
        `Camera Direction: ${scene.cameraMotion}. ${framingInstruction}`,
        'Consistent lighting, smooth 24fps animation, child-friendly joyful expression, no on-screen text or watermarks.',
      ]
        .filter(Boolean)
        .join('\n\n');

      inputParts.push({ type: 'text', text: videoPrompt });

      const interaction = await videoAi.interactions.create(
        {
          model: 'gemini-omni-1.2-flash',
          input: inputParts,
          background: false,
          store: false,
          stream: false,
          response_format: {
            type: 'video',
            aspect_ratio: aspectRatio,
            duration: `${clampedDuration}s`,
            resolution: resolution || '720p',
          },
        },
        { timeout: 300000 }
      );

      let videoBuffer: Buffer | null = null;
      const videoPart = interaction.output_video;
      if (videoPart?.data) {
        videoBuffer = Buffer.from(videoPart.data, 'base64');
      } else if (videoPart?.uri) {
        const dlRes = await fetch(videoPart.uri, {
          headers: { 'x-goog-api-key': requireGeminiApiKey() },
        });
        if (dlRes.ok) {
          videoBuffer = Buffer.from(await dlRes.arrayBuffer());
        }
      } else if (Array.isArray(interaction.steps)) {
        for (const step of interaction.steps) {
          if (step.type === 'model_output' && Array.isArray(step.content)) {
            const vidBlock = step.content.find(
              (c): c is { type: 'video'; data?: string; uri?: string } => c.type === 'video'
            );
            if (vidBlock?.data) {
              videoBuffer = Buffer.from(vidBlock.data, 'base64');
              break;
            }
          }
        }
      }

      if (!videoBuffer) {
        return res.status(502).json({ error: 'Video generation completed without video bytes.' });
      }

      const ratioSlug = aspectRatio === '9:16' ? '9x16' : '16x9';
      const filename = `${projectId}_${sanitizeId(scene.id)}_${ratioSlug}_${Date.now()}.mp4`;
      const outPath = path.join(OUTPUTS_DIR, filename);
      fs.writeFileSync(outPath, videoBuffer);

      const perSec =
        resolution === '1080p' ? CREDIT_RATES.videoPerSec1080p : CREDIT_RATES.videoPerSec720p;
      const credits = clampedDuration * perSec;

      appendLedger({
        projectId,
        projectTitle: projectTitle || 'Nursery Rhyme Project',
        action: `Scene ${scene.index} (${aspectRatio} · ${clampedDuration}s · ${resolution})`,
        model: 'gemini-omni-1.2-flash',
        credits,
        estimatedUsd: Number((credits * CREDIT_RATES.usdPerCredit).toFixed(2)),
      });

      // Increment reuse counter on used characters
      const updatedChars = allCharacters.map((c) =>
        scene.characterIds.includes(c.id) ? { ...c, usedInProjects: Math.max(1, c.usedInProjects) } : c
      );
      writeJsonFile(CHARACTERS_FILE, updatedChars);

      res.json({
        clipUrl: `/studio-files/outputs/${filename}`,
        creditsUsed: credits,
        durationSec: clampedDuration,
      });
    } catch (err) {
      const formatted = formatApiError(err);
      res.status(formatted.status).json({ error: formatted.message, code: formatted.code });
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
        burnSubtitles,
        upscale1080p,
        allowAnimaticFallback,
        shortsMode,
      } = req.body as {
        format: AspectRatioTarget;
        audio: AudioAsset;
        scenes: ScenePlan[];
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

      const characters = seedStarterCharacters();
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
          // Zero-credit synced storyboard animatic preview using real character/scene artwork
          isAnimaticPreview = true;
          const leadChar = characters.find((c) => c.id === (sc.singingCharacterId || sc.characterIds[0]));
          const fallbackImgUrl =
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
    const vite = await createViteServer({
      server: { middlewareMode: true },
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
