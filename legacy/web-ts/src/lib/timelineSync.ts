import type { CharacterProfile, ScenePlan, VocalMode } from '../types';

export const MIN_SCENE_SEC = 2;

const INSTRUMENTAL_REGEX =
  /\b(opening\s*music|intro\s*music|instrumental|music\s*only|bgm|title\s*card|outro\s*music|ending\s*music|interlude)\b/i;
const HOOK_REGEX = /\b(hook|main\s*hook|catchy|drop)\b/i;
const CHORUS_REGEX = /\b(chorus|refrain|sing[-\s]*along)\b/i;
const INTRO_REGEX = /\b(intro|opening)\b/i;
const BRIDGE_REGEX = /\b(bridge|breakdown)\b/i;
const OUTRO_REGEX = /\b(outro|ending|goodnight|finale|closing)\b/i;
const VERSE_REGEX = /\b(verse|stanza)\b/i;

function pickFeaturedCharacterId(
  castCharacters: CharacterProfile[],
  fallbackId?: string | null
): string | null {
  const featured =
    castCharacters.find((c) => c.role === 'Lead Character') ||
    castCharacters.find((c) => c.role === 'Action Performer') ||
    castCharacters.find((c) => c.role === 'Lead Singer') ||
    castCharacters[0] ||
    null;
  return featured?.id || fallbackId || null;
}

function pickOnScreenSingerId(
  castCharacters: CharacterProfile[],
  vocalMode: VocalMode,
  fallbackId?: string | null
): string | null {
  if (vocalMode === 'offscreen_singer') return null;
  const designatedSinger = castCharacters.find((c) => c.role === 'Lead Singer');
  if (designatedSinger) return designatedSinger.id;
  if (vocalMode === 'onscreen_characters') {
    return pickFeaturedCharacterId(castCharacters, fallbackId);
  }
  // In mixed mode, if no character is explicitly a Lead Singer, default to off-screen singer (characters act & respond)
  return null;
}

function isNonSingingMode(mode: ScenePlan['lipSyncIntensity']): boolean {
  return mode === 'action_response' || mode === 'reaction_only';
}

/**
 * Finds any cast characters explicitly mentioned by name in a scene title (e.g. "Milo & Pip Dance").
 */
function detectMentionedCharacters(
  title: string,
  castCharacters: CharacterProfile[]
): CharacterProfile[] {
  const lower = title.toLowerCase();
  return castCharacters.filter((ch) => {
    const fullName = ch.name.toLowerCase().trim();
    const firstWord = fullName.split(/\s+/)[0];
    if (fullName.length >= 3 && lower.includes(fullName)) return true;
    if (
      firstWord &&
      firstWord.length >= 3 &&
      new RegExp(`\\b${firstWord.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}\\b`, 'i').test(lower)
    ) {
      return true;
    }
    return false;
  });
}

/**
 * Ensures all following scenes have contiguous timelines, valid reuse references,
 * and sensible character involvement after any earlier scene is renamed, resized, or edited.
 * Respects off-screen singer / action_response scenes without forcing characters to lip-sync.
 */
export function normalizeFollowingScenes(
  scenes: ScenePlan[],
  changedIndex: number,
  castCharacters: CharacterProfile[],
  vocalMode: VocalMode = 'mixed'
): ScenePlan[] {
  const featuredId = pickFeaturedCharacterId(castCharacters, scenes[0]?.characterIds[0]);
  const defaultSingerId = pickOnScreenSingerId(castCharacters, vocalMode, featuredId);
  const allCastIds = castCharacters.map((c) => c.id);
  const validCastSet = new Set(allCastIds);
  const seenIds = new Set<string>();

  return scenes.map((sc, idx) => {
    const prev = idx > 0 ? scenes[idx - 1] : null;
    const next: ScenePlan = { ...sc, index: idx + 1 };

    // Validate reuse reference (must point to an earlier scene that exists)
    if (next.reuseSourceSceneId && !seenIds.has(next.reuseSourceSceneId)) {
      next.reuseSourceSceneId = null;
    }
    // Scene 1 cannot extend a previous scene; extension and chorus reuse are mutually exclusive
    if (idx === 0) {
      next.extendPreviousScene = false;
    } else if (next.extendPreviousScene && next.reuseSourceSceneId) {
      next.reuseSourceSceneId = null;
    }
    seenIds.add(next.id);

    // Ensure characterIds remain valid against available cast (if cast is loaded)
    if (validCastSet.size > 0) {
      const kept = next.characterIds.filter((id) => validCastSet.has(id));
      next.characterIds = kept.length > 0 ? kept : featuredId ? [featuredId] : [];
    }

    // Adjust following scenes' character involvement & performance flow relative to preceding scene
    if (idx > changedIndex) {
      const isInstrumental =
        next.sectionType === 'Opening Music' ||
        next.lipSyncIntensity === 'reaction_only' ||
        INSTRUMENTAL_REGEX.test(next.title);

      if (isInstrumental) {
        next.lipSyncIntensity = 'reaction_only';
        next.singingCharacterId = null;
      } else if (vocalMode === 'offscreen_singer' || next.lipSyncIntensity === 'action_response') {
        // Off-screen singer: characters act and respond to the rhyme without lip-syncing
        next.lipSyncIntensity = 'action_response';
        next.singingCharacterId = null;
        if (
          (next.sectionType === 'Hook' || next.sectionType === 'Chorus') &&
          allCastIds.length > 0 &&
          next.characterIds.length < Math.min(2, allCastIds.length)
        ) {
          next.characterIds = allCastIds.slice(0, 3);
        }
      } else {
        const prevWasInstrumental =
          prev &&
          (prev.sectionType === 'Opening Music' ||
            prev.lipSyncIntensity === 'reaction_only' ||
            INSTRUMENTAL_REGEX.test(prev.title));

        if (prevWasInstrumental && defaultSingerId) {
          if (!next.characterIds.includes(defaultSingerId)) {
            next.characterIds = [defaultSingerId, ...next.characterIds].slice(
              0,
              Math.max(2, allCastIds.length)
            );
          }
          next.singingCharacterId = defaultSingerId;
          next.lipSyncIntensity = 'full_singing';
        } else if (next.sectionType === 'Hook' || next.sectionType === 'Chorus') {
          if (allCastIds.length > 0 && next.characterIds.length < Math.min(2, allCastIds.length)) {
            next.characterIds = allCastIds.slice(0, 3);
          }
          if (!next.singingCharacterId || !next.characterIds.includes(next.singingCharacterId)) {
            next.singingCharacterId = defaultSingerId || next.characterIds[0] || null;
          }
        } else if (
          castCharacters.length > 1 &&
          idx === changedIndex + 1 &&
          prev?.singingCharacterId &&
          !isNonSingingMode(next.lipSyncIntensity)
        ) {
          const explicit = detectMentionedCharacters(next.title, castCharacters);
          if (explicit.length === 0) {
            if (!next.singingCharacterId || !next.characterIds.includes(next.singingCharacterId)) {
              const alt =
                castCharacters.find((c) => c.id !== prev.singingCharacterId) || castCharacters[0];
              if (alt) {
                if (!next.characterIds.includes(alt.id)) {
                  next.characterIds = [...next.characterIds, alt.id];
                }
                next.singingCharacterId = alt.id;
              }
            }
          }
        }
      }
    }

    // Final invariant: action_response & reaction_only have NO on-screen singer;
    // singing modes must reference an on-screen character in the scene
    if (isNonSingingMode(next.lipSyncIntensity)) {
      next.singingCharacterId = null;
    } else if (!next.singingCharacterId || !next.characterIds.includes(next.singingCharacterId)) {
      if (vocalMode === 'offscreen_singer') {
        next.lipSyncIntensity = 'action_response';
        next.singingCharacterId = null;
      } else {
        next.singingCharacterId = next.characterIds[0] || defaultSingerId;
      }
    }

    return next;
  });
}

/**
 * Applies a scene rename (or sectionType change) and automatically adjusts the scene's
 * section type, performance mode, character involvement, Shorts recommendation, and following scenes.
 */
export function applySceneRenameAndAdjust(
  scenes: ScenePlan[],
  sceneId: string,
  newTitle: string,
  castCharacters: CharacterProfile[],
  vocalMode: VocalMode = 'mixed'
): ScenePlan[] {
  const idx = scenes.findIndex((s) => s.id === sceneId);
  if (idx === -1) return scenes;

  const current = scenes[idx];
  const allCastIds = castCharacters.map((c) => c.id);
  const defaultSingerId = pickOnScreenSingerId(castCharacters, vocalMode, current.characterIds[0]);
  const preferActionResponse =
    vocalMode === 'offscreen_singer' ||
    current.lipSyncIntensity === 'action_response' ||
    !defaultSingerId;

  const updated: ScenePlan = { ...current, title: newTitle };

  // Infer section type, performance mode & cast involvement from scene name
  if (INSTRUMENTAL_REGEX.test(newTitle)) {
    updated.sectionType = OUTRO_REGEX.test(newTitle) ? 'Outro' : 'Opening Music';
    updated.lipSyncIntensity = 'reaction_only';
    updated.singingCharacterId = null;
    updated.includeInShort = false;
    updated.isRecommendedShort = false;
  } else if (HOOK_REGEX.test(newTitle)) {
    updated.sectionType = 'Hook';
    if (allCastIds.length > 0) {
      updated.characterIds = allCastIds.slice(0, 3);
    }
    if (preferActionResponse) {
      updated.lipSyncIntensity = 'action_response';
      updated.singingCharacterId = null;
    } else {
      updated.lipSyncIntensity = 'full_singing';
      updated.singingCharacterId = defaultSingerId;
    }
    updated.isRecommendedShort = true;
    updated.includeInShort = true;
    updated.shortReason = 'Hook segment — ideal high-retention opening for 9:16 YouTube Shorts';
  } else if (CHORUS_REGEX.test(newTitle)) {
    updated.sectionType = 'Chorus';
    if (allCastIds.length > 0) {
      updated.characterIds = allCastIds.slice(0, 3);
    }
    if (preferActionResponse) {
      updated.lipSyncIntensity = 'action_response';
      updated.singingCharacterId = null;
    } else {
      updated.lipSyncIntensity = 'full_singing';
      updated.singingCharacterId = defaultSingerId;
    }
    updated.isRecommendedShort = true;
    updated.includeInShort = true;
    updated.shortReason = 'Chorus highlight — high replayability for 9:16 YouTube Shorts';
  } else if (OUTRO_REGEX.test(newTitle)) {
    updated.sectionType = 'Outro';
    if (updated.lipSyncIntensity === 'reaction_only') {
      updated.lipSyncIntensity = preferActionResponse ? 'action_response' : 'gentle_hum';
    }
    updated.singingCharacterId = isNonSingingMode(updated.lipSyncIntensity)
      ? null
      : updated.singingCharacterId || defaultSingerId;
  } else if (BRIDGE_REGEX.test(newTitle)) {
    updated.sectionType = 'Bridge';
    if (preferActionResponse) {
      updated.lipSyncIntensity = 'action_response';
      updated.singingCharacterId = null;
    } else {
      updated.lipSyncIntensity = 'full_singing';
      updated.singingCharacterId = updated.singingCharacterId || defaultSingerId;
    }
  } else if (VERSE_REGEX.test(newTitle)) {
    updated.sectionType = 'Verse';
    if (preferActionResponse) {
      updated.lipSyncIntensity = 'action_response';
      updated.singingCharacterId = null;
    } else {
      updated.lipSyncIntensity = 'full_singing';
      updated.singingCharacterId = updated.singingCharacterId || defaultSingerId;
    }
  } else if (INTRO_REGEX.test(newTitle)) {
    updated.sectionType = 'Intro';
  }

  // If the user explicitly names character(s) in the scene title, involve those characters immediately
  const mentioned = detectMentionedCharacters(newTitle, castCharacters);
  if (mentioned.length > 0) {
    updated.characterIds = mentioned.map((c) => c.id);
    if (!isNonSingingMode(updated.lipSyncIntensity)) {
      updated.singingCharacterId = mentioned[0].id;
    }
  }

  const nextScenes = scenes.map((s, i) => (i === idx ? updated : s));
  return normalizeFollowingScenes(nextScenes, idx, castCharacters, vocalMode);
}

function formatMmSs(sec: number): string {
  const safe = Math.max(0, Math.round(sec));
  const m = Math.floor(safe / 60);
  const s = safe % 60;
  return `${String(m).padStart(2, '0')}:${String(s).padStart(2, '0')}`;
}

function buildDurationAnimationPrompt(
  durationSec: number,
  sectionType: ScenePlan['sectionType'],
  extendPrevious?: boolean
): string {
  const dur = Math.max(2, Math.round(durationSec));
  if (extendPrevious) {
    if (dur <= 4) {
      return `Seamless ${dur}s continuous extension from previous frame, brisk expressive gesture and gentle push-in`;
    }
    if (dur <= 8) {
      return `Seamless ${dur}s continuous shot extension, fluid character motion and steady horizontal drift`;
    }
    return `Seamless ${dur}s continuous extension, unhurried multi-beat choreography with smooth cinematic tracking`;
  }
  if (sectionType === 'Opening Music') {
    return dur <= 5
      ? `Crisp ${dur}s establishing reveal, slow gentle zoom into the storybook world`
      : `Unhurried ${dur}s wide establishing pan across the storybook setting with warm light drift`;
  }
  if (sectionType === 'Hook' || sectionType === 'Chorus') {
    return dur <= 5
      ? `Snappy ${dur}s upbeat medium shot, lively character bounce synced to the rhythm`
      : dur <= 10
        ? `Energetic ${dur}s tracking medium shot, rhythmic group choreography and playful camera sway`
        : `Extended ${dur}s dynamic musical sequence, sweeping arc movement across full chorus action`;
  }
  if (dur <= 4) {
    return `Quick ${dur}s tight framing, single crisp character action beat with gentle push-in`;
  }
  if (dur <= 9) {
    return `Balanced ${dur}s medium storybook shot, fluid character action and smooth camera glide`;
  }
  return `Extended ${dur}s multi-beat storytelling shot, steady cinematic pan following continuous character movement`;
}

function stripPacingClause(prompt: string): string {
  return prompt
    .replace(/\s*\[Timeline\s+\d{2}:\d{2}–\d{2}:\d{2}\s*·\s*\d+s[^\]]*\]\s*$/i, '')
    .trim();
}

function stripDurationPrefix(motion: string): string {
  return motion
    .replace(/\s*\(\d+s\s+window,\s*[^)]+\)\s*$/i, '')
    .trim();
}

/**
 * Whenever scene start/end/duration changes, readjusts the affected scenes'
 * visualPrompt pacing clause and cameraMotion (animation prompt) so timing,
 * choreography density, and motion tempo stay aligned with the new window.
 */
export function readjustPromptsForTimelineChange(
  prevScenes: ScenePlan[],
  nextScenes: ScenePlan[]
): ScenePlan[] {
  const prevById = new Map(prevScenes.map((s) => [s.id, s]));

  return nextScenes.map((sc) => {
    const prev = prevById.get(sc.id);
    const timingChanged =
      !prev ||
      prev.startSec !== sc.startSec ||
      prev.endSec !== sc.endSec ||
      prev.durationSec !== sc.durationSec;

    if (!timingChanged) return sc;

    const dur = Math.max(MIN_SCENE_SEC, Math.round(sc.durationSec || sc.endSec - sc.startSec));
    const windowLabel = `${formatMmSs(sc.startSec)}–${formatMmSs(sc.endSec)}`;
    const pacingCue =
      dur <= 4
        ? 'single crisp visual beat & immediate reaction'
        : dur <= 9
          ? 'balanced setup-to-action visual progression'
          : 'multi-beat unfolding action & rich environmental detail';

    const baseVisual = stripPacingClause(
      sc.visualPrompt || `Warm storybook scene for ${sc.title}`
    );
    const nextVisualPrompt = `${baseVisual} [Timeline ${windowLabel} · ${dur}s: ${pacingCue}]`.slice(
      0,
      2000
    );

    const existingMotion = stripDurationPrefix(sc.cameraMotion || '');
    const isGenericMotion =
      !existingMotion ||
      /^(smooth medium shot|smooth cinematic animation camera|gentle tracking camera|establishing|seamless \d+s|crisp \d+s|unhurried \d+s|snappy \d+s|energetic \d+s|extended \d+s|quick \d+s|balanced \d+s)/i.test(
        existingMotion
      );

    const nextCameraMotion = isGenericMotion
      ? buildDurationAnimationPrompt(dur, sc.sectionType, sc.extendPreviousScene)
      : `${existingMotion} (${dur}s window, ${
          dur <= 4 ? 'brisk motion beat' : dur <= 9 ? 'fluid mid-tempo motion' : 'multi-beat sustained motion'
        })`.slice(0, 400);

    return {
      ...sc,
      visualPrompt: nextVisualPrompt,
      cameraMotion: nextCameraMotion,
    };
  });
}

/**
 * Adjusts a scene's endSec and smoothly ripples ALL following scenes so there are
 * no overlaps, no gaps, every following scene stays >= MIN_SCENE_SEC, and the
 * timeline remains locked to the total audio duration.
 * Automatically readjusts visual & animation prompts for scenes whose timing changed.
 */
export function rippleAdjustSceneEnd(
  scenes: ScenePlan[],
  sceneIdx: number,
  requestedEndSec: number,
  audioDurationSec: number,
  castCharacters: CharacterProfile[],
  vocalMode: VocalMode = 'mixed'
): ScenePlan[] {
  const target = scenes[sceneIdx];
  if (!target) return scenes;

  const totalAudioSec = Math.max(
    Math.round(audioDurationSec || 32),
    scenes[scenes.length - 1]?.endSec || 32,
    scenes.length * MIN_SCENE_SEC
  );

  const trailingCount = scenes.length - 1 - sceneIdx;
  const minEnd = target.startSec + MIN_SCENE_SEC;
  const maxEnd = totalAudioSec - trailingCount * MIN_SCENE_SEC;
  const clampedEnd = Math.max(minEnd, Math.min(maxEnd, Math.round(requestedEndSec)));

  if (clampedEnd === target.endSec) return scenes;

  const nextScenes = scenes.map((sc) => ({ ...sc }));
  nextScenes[sceneIdx].endSec = clampedEnd;
  nextScenes[sceneIdx].durationSec = clampedEnd - nextScenes[sceneIdx].startSec;

  if (trailingCount > 0) {
    const remainingTime = totalAudioSec - clampedEnd;
    const oldTrailingDurations = nextScenes
      .slice(sceneIdx + 1)
      .map((sc) => Math.max(MIN_SCENE_SEC, sc.durationSec || sc.endSec - sc.startSec));
    const oldTrailingSum = oldTrailingDurations.reduce((a, b) => a + b, 0);

    // Redistribute remaining audio duration proportionally across all following scenes
    const minPool = trailingCount * MIN_SCENE_SEC;
    const extraPool = Math.max(0, remainingTime - minPool);
    const oldExtraWeights = oldTrailingDurations.map((d) => Math.max(0, d - MIN_SCENE_SEC));
    const oldExtraSum = oldExtraWeights.reduce((a, b) => a + b, 0);

    let allocatedExtra = 0;
    const newDurations = oldTrailingDurations.map((d, offset) => {
      if (offset === trailingCount - 1) {
        return MIN_SCENE_SEC + Math.max(0, extraPool - allocatedExtra);
      }
      const weight =
        oldExtraSum > 0
          ? oldExtraWeights[offset] / oldExtraSum
          : oldTrailingSum > 0
            ? d / oldTrailingSum
            : 1 / trailingCount;
      const share = Math.round(extraPool * weight);
      const boundedShare = Math.min(share, extraPool - allocatedExtra);
      allocatedExtra += boundedShare;
      return MIN_SCENE_SEC + boundedShare;
    });

    let cursor = clampedEnd;
    for (let offset = 0; offset < trailingCount; offset++) {
      const sc = nextScenes[sceneIdx + 1 + offset];
      const dur = newDurations[offset];
      sc.startSec = cursor;
      sc.endSec = offset === trailingCount - 1 ? totalAudioSec : cursor + dur;
      sc.durationSec = Math.max(MIN_SCENE_SEC, sc.endSec - sc.startSec);
      cursor = sc.endSec;
    }
  }

  const normalized = normalizeFollowingScenes(nextScenes, sceneIdx, castCharacters, vocalMode);
  return readjustPromptsForTimelineChange(scenes, normalized);
}

/**
 * Adjusts a scene's startSec (updating the previous scene's endSec and keeping
 * this scene + following scenes contiguous).
 */
export function rippleAdjustSceneStart(
  scenes: ScenePlan[],
  sceneIdx: number,
  requestedStartSec: number,
  audioDurationSec: number,
  castCharacters: CharacterProfile[],
  vocalMode: VocalMode = 'mixed'
): ScenePlan[] {
  if (sceneIdx <= 0 || sceneIdx >= scenes.length) return scenes;
  return rippleAdjustSceneEnd(
    scenes,
    sceneIdx - 1,
    requestedStartSec,
    audioDurationSec,
    castCharacters,
    vocalMode
  );
}
