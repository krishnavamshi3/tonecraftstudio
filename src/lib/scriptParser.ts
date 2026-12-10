import type {
  CharacterProfile,
  ProductionFlow,
  ScenePlan,
  ScriptDocType,
  VocalMode,
} from '../types';
import { MIN_SCENE_SEC, normalizeFollowingScenes, readjustPromptsForTimelineChange } from './timelineSync';

export const SAMPLE_LYRICS_SCRIPT = `Type: lyric
Title: Sunny Meadow Dance
Style: Cheerful toddler nursery rhyme, bright acoustic xylophone, soft ukulele & gentle handclaps

[Opening Music]
Characters: Luna, Milo
Singer: Off-Screen
Action: Wide sunlit storybook meadow with cozy wooden cottage and swaying lanterns as Luna and Milo wave excitedly.

[Hook]
Characters: Luna, Milo
Singer: Off-Screen
Lyrics:
Clap your hands and spin around,
Listen to the happy sound!
Action: Luna claps high overhead while Milo does a joyful twirl beside blooming daisies.

[Verse 1]
Characters: Luna, Milo
Singer: Luna
Lyrics:
Step by step along the lane,
Smiling through the golden grain!
Action: Luna leads along the cobblestone garden path with a tiny basket while Milo hops beside butterflies.

[Outro]
Characters: Luna, Milo
Singer: Off-Screen
Lyrics:
Wave goodbye and give a cheer,
See you next time right back here!
Action: Warm sunset glow over the cottage porch as Luna and Milo wave warmly with twinkling fireflies.
`;

export const SAMPLE_STORY_SCRIPT = `Type: storyscript
Title: Luna and the Lost Firefly
Style: Warm cozy bedtime storybook narration, gentle wonder, soft pacing

[Scene 1: Twilight Meadow]
Characters: Luna, Milo
Speaker: Narrator
Dialogue:
Once upon a warm twilight in the cozy meadow, Luna noticed a tiny golden firefly sitting all alone on a clover leaf.
Action: Soft twilight blue sky with glowing paper lanterns as Luna kneels gently beside the glowing firefly while Milo peeks curiously over her shoulder.

[Scene 2: A Gentle Promise]
Characters: Luna, Milo
Speaker: Luna
Dialogue:
Don't worry, little glow-bug! Milo and I will help you find your family before bedtime.
Action: Luna smiles reassuringly and cups her hands softly near the firefly while Milo nods eagerly holding a tiny wooden lantern.

[Scene 3: Glowing Reunion]
Characters: Luna, Milo
Speaker: Narrator
Dialogue:
Together they tiptoed across the mossy garden bridge until dozens of golden fireflies danced into the sky like twinkling stars.
Action: The tiny firefly flutters up to join a joyful swirl of fireflies above the bridge as Luna and Milo watch in delight.
`;

export const SAMPLE_SCRIPT_EXAMPLE = SAMPLE_LYRICS_SCRIPT;

export interface ParsedDurationFreeBlock {
  title: string;
  sectionType: ScenePlan['sectionType'];
  characters: string[];
  performer: string; // Singer (for lyric) or Speaker (for storyscript), e.g. "Off-Screen", "Narrator", "Luna"
  text: string; // Lyrics or spoken Dialogue
  action: string; // Optional visual/action direction
  startSec?: number;
  endSec?: number;
}

export interface ParsedDurationFreeScript {
  docType: ScriptDocType | null;
  title: string;
  style: string;
  blocks: ParsedDurationFreeBlock[];
}

export function detectScriptDocType(rawText: string): ScriptDocType | null {
  const text = rawText.trim();
  if (!text) return null;

  // 1. Explicit "Type: lyric" or "Type: storyscript" header (first 12 lines)
  const topLines = text.split(/\r?\n/).slice(0, 12);
  for (const line of topLines) {
    const match = line.match(/^\s*(?:type|format|kind)\s*[:=]\s*(.+)$/i);
    if (match) {
      const val = match[1].trim().toLowerCase().replace(/[\s_-]+/g, '');
      if (
        val === 'storyscript' ||
        val === 'story' ||
        val === 'narration' ||
        val === 'voiceover' ||
        val === 'dialogue'
      ) {
        return 'storyscript';
      }
      if (val === 'lyric' || val === 'lyrics' || val === 'song' || val === 'songlyrics') {
        return 'lyric';
      }
    }
  }

  // 2. Heuristic fallback from field labels
  const hasStoryMarkers = /(?:^|\n)\s*(?:speaker|narrator|dialogue)\s*:/i.test(text);
  const hasLyricMarkers =
    /(?:^|\n)\s*(?:singer|lyrics)\s*:/i.test(text) ||
    /(?:^|\n)\s*\[(?:opening music|hook|chorus|verse\s*\d*|bridge|outro)\b/i.test(text);

  if (hasStoryMarkers && !hasLyricMarkers) return 'storyscript';
  if (hasLyricMarkers) return 'lyric';
  return null;
}

export function flowFromDocType(docType: ScriptDocType): ProductionFlow {
  return docType === 'storyscript' ? 'story_voiceover' : 'song_lyrics';
}

export function docTypeFromFlow(flow: ProductionFlow): ScriptDocType {
  return flow === 'story_voiceover' ? 'storyscript' : 'lyric';
}

function normalizeSectionType(raw: string | undefined, fallback: ScenePlan['sectionType'] = 'Verse'): ScenePlan['sectionType'] {
  if (!raw) return fallback;
  const s = raw.trim().toLowerCase();
  if (s.includes('opening') || s.includes('instrumental')) return 'Opening Music';
  if (s.includes('hook')) return 'Hook';
  if (s.includes('intro') || s.includes('scene 1') || s.includes('opening')) return 'Intro';
  if (s.includes('chorus') || s.includes('refrain')) return 'Chorus';
  if (s.includes('bridge')) return 'Bridge';
  if (s.includes('outro') || s.includes('ending') || s.includes('finale')) return 'Outro';
  if (s.includes('verse')) return 'Verse';
  return fallback;
}

function parseTimestampSec(raw: string): number | null {
  const clean = raw.trim().replace(',', '.');
  const parts = clean.split(':').map((p) => Number(p));
  if (parts.some((n) => !Number.isFinite(n) || n < 0)) return null;
  if (parts.length === 2) return Math.round(parts[0] * 60 + parts[1]);
  if (parts.length === 3) return Math.round(parts[0] * 3600 + parts[1] * 60 + parts[2]);
  if (parts.length === 1) return Math.round(parts[0]);
  return null;
}

export function parseDurationFreeScript(rawText: string): ParsedDurationFreeScript {
  const docType = detectScriptDocType(rawText);
  const lines = rawText.replace(/\r\n/g, '\n').split('\n');

  let title = '';
  let style = '';
  const blocks: ParsedDurationFreeBlock[] = [];
  let current: ParsedDurationFreeBlock | null = null;
  let activeField: 'text' | 'action' | null = null;

  const pushCurrent = () => {
    if (!current) return;
    current.text = current.text.trim();
    current.action = current.action.trim();
    if (current.title || current.text || current.action) {
      blocks.push(current);
    }
    current = null;
    activeField = null;
  };

  for (const rawLine of lines) {
    const trimmed = rawLine.trim();
    if (!trimmed) {
      activeField = null;
      continue;
    }
    if (trimmed.startsWith('#') || trimmed.startsWith('//')) continue;

    // Document-level headers before first block
    if (!current) {
      if (/^(?:type|format|kind)\s*:/i.test(trimmed)) continue;
      const titleMatch = trimmed.match(/^title\s*:\s*(.+)$/i);
      if (titleMatch) {
        title = titleMatch[1].trim();
        continue;
      }
      const styleMatch = trimmed.match(/^(?:style|mood|music\s*style|voice\s*style|tone)\s*:\s*(.+)$/i);
      if (styleMatch) {
        style = styleMatch[1].trim();
        continue;
      }
    }

    // Optional timecoded header: [00:00 - 00:05] Scene Title | Section: Verse
    const timedHeader = trimmed.match(
      /^\[(\d{1,2}:\d{2}(?:\.\d+)?)\s*[-–to]+\s*(\d{1,2}:\d{2}(?:\.\d+)?)\]\s*(.*)$/i
    );
    if (timedHeader) {
      pushCurrent();
      const startSec = parseTimestampSec(timedHeader[1]) ?? undefined;
      const endSec = parseTimestampSec(timedHeader[2]) ?? undefined;
      const rest = timedHeader[3].trim();
      const [rawTitle, sectionPart] = rest.split('|').map((s) => s.trim());
      const secMatch = sectionPart?.match(/section\s*:\s*(.+)/i);
      const label = rawTitle || `Scene ${blocks.length + 1}`;
      current = {
        title: label,
        sectionType: normalizeSectionType(secMatch?.[1] || label),
        characters: [],
        performer: docType === 'storyscript' ? 'Narrator' : 'Off-Screen',
        text: '',
        action: '',
        startSec,
        endSec,
      };
      continue;
    }

    // Duration-free section/scene header: [Hook], [Verse 1], [Scene 1: Evening Meadow]
    const bracketHeader = trimmed.match(/^\[([^\]]+)\]\s*(.*)$/);
    if (bracketHeader) {
      pushCurrent();
      const inside = bracketHeader[1].trim();
      const trailing = bracketHeader[2].trim();
      const label = trailing ? `${inside} — ${trailing}` : inside;
      current = {
        title: label,
        sectionType: normalizeSectionType(inside, blocks.length === 0 ? 'Intro' : 'Verse'),
        characters: [],
        performer: docType === 'storyscript' ? 'Narrator' : 'Off-Screen',
        text: '',
        action: '',
      };
      continue;
    }

    // Field lines inside a block
    const fieldMatch = trimmed.match(/^([a-zA-Z][a-zA-Z\s/_-]{1,24})\s*:\s*(.*)$/);
    if (fieldMatch) {
      const key = fieldMatch[1].trim().toLowerCase();
      const val = fieldMatch[2].trim();

      if (!current) {
        if (key === 'type' || key === 'format' || key === 'kind') continue;
        if (key === 'title') {
          title = val;
          continue;
        }
        if (key === 'style' || key === 'mood' || key === 'tone') {
          style = val;
          continue;
        }
        current = {
          title: `Scene ${blocks.length + 1}`,
          sectionType: blocks.length === 0 ? 'Intro' : 'Verse',
          characters: [],
          performer: docType === 'storyscript' ? 'Narrator' : 'Off-Screen',
          text: '',
          action: '',
        };
      }

      if (key.startsWith('character') || key === 'cast' || key === 'present') {
        current.characters = val
          .split(/[,;&+]/)
          .map((n) => n.trim())
          .filter(Boolean);
        activeField = null;
        continue;
      }
      if (key === 'singer' || key === 'speaker' || key === 'voice' || key === 'vocal' || key === 'talking') {
        current.performer = val || (docType === 'storyscript' ? 'Narrator' : 'Off-Screen');
        activeField = null;
        continue;
      }
      if (key === 'section') {
        current.sectionType = normalizeSectionType(val, current.sectionType);
        activeField = null;
        continue;
      }
      if (key === 'lyrics' || key === 'lyric' || key === 'dialogue' || key === 'narration' || key === 'spoken' || key === 'line' || key === 'lines') {
        current.text = current.text ? `${current.text}\n${val}` : val;
        activeField = 'text';
        continue;
      }
      if (key === 'action' || key === 'visual' || key === 'visual prompt' || key === 'scene' || key === 'notes' || key === 'animation') {
        current.action = current.action ? `${current.action} ${val}` : val;
        activeField = 'action';
        continue;
      }
    }

    // Continuation line (plain lyric line or dialogue line)
    if (!current) {
      current = {
        title: docType === 'storyscript' ? `Scene ${blocks.length + 1}` : `Section ${blocks.length + 1}`,
        sectionType: blocks.length === 0 ? 'Intro' : 'Verse',
        characters: [],
        performer: docType === 'storyscript' ? 'Narrator' : 'Off-Screen',
        text: trimmed,
        action: '',
      };
      activeField = 'text';
    } else if (activeField === 'action') {
      current.action = current.action ? `${current.action} ${trimmed}` : trimmed;
    } else {
      current.text = current.text ? `${current.text}\n${trimmed}` : trimmed;
    }
  }

  pushCurrent();

  return {
    docType,
    title,
    style,
    blocks,
  };
}

/**
 * Extracts clean lyrics lines for Lyria song generation (strips metadata like Characters/Action).
 */
export function extractLyriaLyricsFromScript(rawText: string): {
  title: string;
  style: string;
  sungLyrics: string;
} {
  const parsed = parseDurationFreeScript(rawText);
  const sungSections = parsed.blocks
    .filter((b) => b.text.trim().length > 0)
    .map((b) => `[${b.title}]\n${b.text.trim()}`);
  return {
    title: parsed.title,
    style: parsed.style,
    sungLyrics: sungSections.length > 0 ? sungSections.join('\n\n') : rawText.trim(),
  };
}

/**
 * Extracts clean ordered speaker turns for Gemini 3.8 TTS Story Voice-Over generation.
 */
export function extractStoryTurnsFromScript(rawText: string): {
  title: string;
  style: string;
  turns: Array<{ speaker: string; text: string }>;
  uniqueSpeakers: string[];
} {
  const parsed = parseDurationFreeScript(rawText);
  const turns: Array<{ speaker: string; text: string }> = [];

  for (const b of parsed.blocks) {
    const cleanText = b.text.replace(/^["“]|["”]$/g, '').trim();
    if (!cleanText) continue;
    const speaker = (b.performer || 'Narrator').trim() || 'Narrator';
    turns.push({ speaker, text: cleanText });
  }

  if (turns.length === 0 && rawText.trim()) {
    turns.push({ speaker: 'Narrator', text: rawText.trim() });
  }

  const uniqueSpeakers = Array.from(new Set(turns.map((t) => t.speaker)));
  return {
    title: parsed.title,
    style: parsed.style,
    turns,
    uniqueSpeakers,
  };
}

export function buildSampleScriptForProject(
  projectTitle: string,
  scenes: ScenePlan[],
  castCharacters: CharacterProfile[],
  vocalMode: VocalMode = 'mixed',
  flow: ProductionFlow = 'song_lyrics'
): string {
  const isStory = flow === 'story_voiceover';
  if (scenes.length === 0) {
    return isStory ? SAMPLE_STORY_SCRIPT : SAMPLE_LYRICS_SCRIPT;
  }

  const charMap = new Map(castCharacters.map((c) => [c.id, c]));
  const fallbackNames =
    castCharacters.length > 0
      ? castCharacters.slice(0, 2).map((c) => c.name)
      : ['Luna', 'Milo'];

  const header = [
    `Type: ${isStory ? 'storyscript' : 'lyric'}`,
    `Title: ${projectTitle || (isStory ? 'Storybook Tale' : 'Nursery Rhyme')}`,
    `Style: ${
      isStory
        ? 'Warm storybook narration, friendly expressive pacing'
        : 'Cheerful kids nursery rhyme, warm acoustic instruments'
    }`,
    '',
  ].join('\n');

  const blocks = scenes.map((sc, idx) => {
    const names = sc.characterIds
      .map((id) => charMap.get(id)?.name)
      .filter((n): n is string => Boolean(n));
    const displayNames = names.length > 0 ? names : fallbackNames;
    const performerName =
      sc.singingCharacterId && charMap.get(sc.singingCharacterId)
        ? charMap.get(sc.singingCharacterId)!.name
        : vocalMode === 'onscreen_characters' && sc.sectionType !== 'Opening Music'
          ? displayNames[0]
          : isStory
            ? 'Narrator'
            : 'Off-Screen';

    const cleanText =
      sc.lyrics && !sc.lyrics.startsWith('[Enter or transcribe') ? sc.lyrics.trim() : '';

    return [
      `[${sc.title || (isStory ? `Scene ${idx + 1}` : sc.sectionType)}]`,
      `Characters: ${displayNames.join(', ')}`,
      `${isStory ? 'Speaker' : 'Singer'}: ${performerName}`,
      `${isStory ? 'Dialogue' : 'Lyrics'}: ${cleanText}`,
      `Action: ${sc.visualPrompt || `Warm storybook moment featuring ${displayNames.join(' and ')}.`}`,
    ].join('\n');
  });

  return `${header}\n${blocks.join('\n\n')}\n`;
}

function resolveCharacterIdsByName(
  names: string[],
  castCharacters: CharacterProfile[]
): string[] {
  const matched: string[] = [];
  for (const name of names) {
    const lower = name.toLowerCase();
    const found = castCharacters.find(
      (c) =>
        c.name.toLowerCase() === lower ||
        c.name.toLowerCase().includes(lower) ||
        lower.includes(c.name.toLowerCase())
    );
    if (found && !matched.includes(found.id)) {
      matched.push(found.id);
    }
  }
  return matched;
}

export interface ApplyScriptResult {
  scenes: ScenePlan[];
  appliedCount: number;
  formatDetected: 'structured_script' | 'lrc_lyrics' | 'plain_lyrics';
}

export function parseAndApplyScriptToScenes(
  rawScript: string,
  currentScenes: ScenePlan[],
  audioDurationSec: number,
  castCharacters: CharacterProfile[],
  vocalMode: VocalMode = 'mixed'
): ApplyScriptResult {
  const trimmed = rawScript.trim();
  if (!trimmed || currentScenes.length === 0) {
    return { scenes: currentScenes, appliedCount: 0, formatDetected: 'plain_lyrics' };
  }

  const totalDuration = Math.max(
    Math.round(audioDurationSec || 32),
    currentScenes[currentScenes.length - 1]?.endSec || 32
  );

  const parsed = parseDurationFreeScript(trimmed);
  if (parsed.blocks.length === 0) {
    return { scenes: currentScenes, appliedCount: 0, formatDetected: 'plain_lyrics' };
  }

  const defaultCharId = castCharacters[0]?.id ? [castCharacters[0].id] : [];
  let cursor = 0;

  const built: ScenePlan[] = parsed.blocks.map((block, idx) => {
    const base = currentScenes[idx];
    const hasTimes =
      typeof block.startSec === 'number' &&
      typeof block.endSec === 'number' &&
      block.endSec > block.startSec;

    let startSec = cursor;
    let endSec = totalDuration;

    if (hasTimes) {
      startSec = idx === 0 ? Math.max(0, block.startSec!) : cursor;
      const desiredDur = Math.max(MIN_SCENE_SEC, block.endSec! - block.startSec!);
      endSec =
        idx === parsed.blocks.length - 1
          ? Math.max(startSec + MIN_SCENE_SEC, Math.min(totalDuration, block.endSec!))
          : Math.min(
              totalDuration - (parsed.blocks.length - 1 - idx) * MIN_SCENE_SEC,
              startSec + desiredDur
            );
    } else if (base && parsed.blocks.length === currentScenes.length) {
      startSec = base.startSec;
      endSec = base.endSec;
    } else {
      const remaining = Math.max(MIN_SCENE_SEC, totalDuration - cursor);
      const remainingCount = parsed.blocks.length - idx;
      const dur = Math.max(MIN_SCENE_SEC, Math.round(remaining / remainingCount));
      startSec = cursor;
      endSec = idx === parsed.blocks.length - 1 ? totalDuration : Math.min(totalDuration, cursor + dur);
    }

    if (endSec <= startSec) endSec = startSec + MIN_SCENE_SEC;
    cursor = endSec;
    const durationSec = Math.max(MIN_SCENE_SEC, endSec - startSec);

    const matchedCharIds = resolveCharacterIdsByName(block.characters, castCharacters);
    const characterIds =
      matchedCharIds.length > 0
        ? matchedCharIds
        : base?.characterIds?.length
          ? base.characterIds
          : defaultCharId;

    let singingCharacterId: string | null = null;
    let lipSyncIntensity: ScenePlan['lipSyncIntensity'] =
      block.sectionType === 'Opening Music' ? 'reaction_only' : 'action_response';

    const pLower = (block.performer || '').toLowerCase();
    if (
      pLower &&
      !pLower.includes('off-screen') &&
      !pLower.includes('offscreen') &&
      !pLower.includes('narrator') &&
      !pLower.includes('none')
    ) {
      const perfIds = resolveCharacterIdsByName([block.performer], castCharacters);
      if (perfIds.length > 0) {
        singingCharacterId = perfIds[0];
        if (!characterIds.includes(perfIds[0])) characterIds.unshift(perfIds[0]);
        lipSyncIntensity = 'full_singing';
      }
    }

    return {
      id: base?.id || `scene_${idx + 1}_${Date.now().toString(36).slice(-3)}`,
      index: idx + 1,
      title: block.title || base?.title || `Scene ${idx + 1}`,
      startSec,
      endSec,
      durationSec,
      lyrics: block.text || base?.lyrics || '',
      ideationNotes: block.action || base?.ideationNotes || '',
      sectionType: block.sectionType,
      characterIds,
      singingCharacterId,
      lipSyncIntensity,
      visualPrompt:
        block.action ||
        base?.visualPrompt ||
        `Warm storybook scene for ${block.title || `Scene ${idx + 1}`}.`,
      cameraMotion:
        base?.cameraMotion || `Smooth ${durationSec}s storybook motion synced to the audio.`,
      extendPreviousScene: idx === 0 ? false : Boolean(base?.extendPreviousScene),
      draftFrameUrl: base?.draftFrameUrl ?? null,
      draftFrameStatus: base?.draftFrameStatus ?? 'idle',
      draftFrameModel: base?.draftFrameModel ?? null,
      finalFrameUrl: base?.finalFrameUrl ?? null,
      finalFrameStatus: base?.finalFrameStatus ?? 'idle',
      finalFrameModel: base?.finalFrameModel ?? null,
      finalFrameSize: base?.finalFrameSize ?? null,
      repromptHistoryCount: base?.repromptHistoryCount ?? 0,
      videoInteractionId16x9: base?.videoInteractionId16x9 ?? null,
      videoInteractionId9x16: base?.videoInteractionId9x16 ?? null,
      isRecommendedShort: block.sectionType === 'Hook' || block.sectionType === 'Chorus',
      shortReason:
        block.sectionType === 'Hook' || block.sectionType === 'Chorus'
          ? 'High-energy highlight moment'
          : 'Core story moment',
      includeInShort: block.sectionType === 'Hook' || block.sectionType === 'Chorus',
      reuseSourceSceneId: null,
      sceneApproved: false,
      clip16x9Url: base?.clip16x9Url ?? null,
      clip9x16Url: base?.clip9x16Url ?? null,
      status16x9: base?.status16x9 ?? 'pending',
      status9x16: base?.status9x16 ?? 'pending',
    };
  });

  const normalized = normalizeFollowingScenes(built, 0, castCharacters, vocalMode);
  const readjusted = readjustPromptsForTimelineChange(currentScenes, normalized);

  return {
    scenes: readjusted,
    appliedCount: readjusted.length,
    formatDetected: 'structured_script',
  };
}
