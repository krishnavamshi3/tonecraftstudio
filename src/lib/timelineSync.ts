import type { CharacterProfile, ScenePlan } from '../types';

export const MIN_SCENE_SEC = 2;

const INSTRUMENTAL_REGEX =
  /\b(opening\s*music|intro\s*music|instrumental|music\s*only|bgm|title\s*card|outro\s*music|ending\s*music|interlude)\b/i;
const HOOK_REGEX = /\b(hook|main\s*hook|catchy|drop)\b/i;
const CHORUS_REGEX = /\b(chorus|refrain|sing[-\s]*along)\b/i;
const INTRO_REGEX = /\b(intro|opening)\b/i;
const BRIDGE_REGEX = /\b(bridge|breakdown)\b/i;
const OUTRO_REGEX = /\b(outro|ending|goodnight|finale|closing)\b/i;
const VERSE_REGEX = /\b(verse|stanza)\b/i;

function pickLeadSingerId(castCharacters: CharacterProfile[], fallbackId?: string | null): string | null {
  const lead =
    castCharacters.find((c) => c.role === 'Lead Singer') ||
    castCharacters[0] ||
    null;
  return lead?.id || fallbackId || null;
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
    if (firstWord && firstWord.length >= 3 && new RegExp(`\\b${firstWord.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}\\b`, 'i').test(lower)) {
      return true;
    }
    return false;
  });
}

/**
 * Ensures all following scenes have contiguous timelines, valid reuse references,
 * and sensible character involvement after any earlier scene is renamed, resized, or edited.
 */
export function normalizeFollowingScenes(
  scenes: ScenePlan[],
  changedIndex: number,
  castCharacters: CharacterProfile[]
): ScenePlan[] {
  const leadId = pickLeadSingerId(castCharacters, scenes[0]?.characterIds[0]);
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
    seenIds.add(next.id);

    // Ensure characterIds remain valid against available cast (if cast is loaded)
    if (validCastSet.size > 0) {
      const kept = next.characterIds.filter((id) => validCastSet.has(id));
      next.characterIds = kept.length > 0 ? kept : leadId ? [leadId] : [];
    }

    // Adjust following scenes' character involvement & lip-sync flow relative to preceding scene
    if (idx > changedIndex) {
      const isInstrumental =
        next.sectionType === 'Opening Music' ||
        next.lipSyncIntensity === 'reaction_only' ||
        INSTRUMENTAL_REGEX.test(next.title);

      if (isInstrumental) {
        next.lipSyncIntensity = 'reaction_only';
        next.singingCharacterId = null;
      } else {
        // If the preceding scene was Opening Music / instrumental, ensure the very next singing scene
        // leads cleanly with the Lead Singer & full cast involvement (e.g., Hook / Verse 1).
        const prevWasInstrumental =
          prev &&
          (prev.sectionType === 'Opening Music' ||
            prev.lipSyncIntensity === 'reaction_only' ||
            INSTRUMENTAL_REGEX.test(prev.title));

        if (prevWasInstrumental && leadId) {
          if (!next.characterIds.includes(leadId)) {
            next.characterIds = [leadId, ...next.characterIds].slice(0, Math.max(2, allCastIds.length));
          }
          next.singingCharacterId = leadId;
          next.lipSyncIntensity = 'full_singing';
        } else if (next.sectionType === 'Hook' || next.sectionType === 'Chorus') {
          // Hooks & Choruses bring the full cast together with the Lead Singer
          if (allCastIds.length > 0 && next.characterIds.length < Math.min(2, allCastIds.length)) {
            next.characterIds = allCastIds.slice(0, 3);
          }
          if (!next.singingCharacterId || !next.characterIds.includes(next.singingCharacterId)) {
            next.singingCharacterId = leadId || next.characterIds[0] || null;
          }
        } else if (castCharacters.length > 1 && idx === changedIndex + 1 && prev?.singingCharacterId) {
          // Rotate spotlight naturally on following verse if it doesn't explicitly mention a character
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

    // Final invariant: reaction_only has no active lip-sync singer; singing modes always have a valid singer
    if (next.lipSyncIntensity === 'reaction_only') {
      next.singingCharacterId = null;
    } else if (!next.singingCharacterId || !next.characterIds.includes(next.singingCharacterId)) {
      next.singingCharacterId = next.characterIds[0] || leadId;
    }

    return next;
  });
}

/**
 * Applies a scene rename (or sectionType change) and automatically adjusts the scene's
 * section type, lip-sync mode, character involvement, Shorts recommendation, and following scenes.
 */
export function applySceneRenameAndAdjust(
  scenes: ScenePlan[],
  sceneId: string,
  newTitle: string,
  castCharacters: CharacterProfile[]
): ScenePlan[] {
  const idx = scenes.findIndex((s) => s.id === sceneId);
  if (idx === -1) return scenes;

  const current = scenes[idx];
  const allCastIds = castCharacters.map((c) => c.id);
  const leadId = pickLeadSingerId(castCharacters, current.characterIds[0]);

  const updated: ScenePlan = { ...current, title: newTitle };

  // Infer section type, lip-sync intensity & cast involvement from scene name
  if (INSTRUMENTAL_REGEX.test(newTitle)) {
    updated.sectionType = OUTRO_REGEX.test(newTitle) ? 'Outro' : 'Opening Music';
    updated.lipSyncIntensity = 'reaction_only';
    updated.singingCharacterId = null;
    updated.includeInShort = false;
    updated.isRecommendedShort = false;
  } else if (HOOK_REGEX.test(newTitle)) {
    updated.sectionType = 'Hook';
    updated.lipSyncIntensity = 'full_singing';
    if (allCastIds.length > 0) {
      updated.characterIds = allCastIds.slice(0, 3);
    }
    updated.singingCharacterId = leadId;
    updated.isRecommendedShort = true;
    updated.includeInShort = true;
    updated.shortReason = 'Hook segment — ideal high-retention opening for 9:16 YouTube Shorts';
  } else if (CHORUS_REGEX.test(newTitle)) {
    updated.sectionType = 'Chorus';
    updated.lipSyncIntensity = 'full_singing';
    if (allCastIds.length > 0) {
      updated.characterIds = allCastIds.slice(0, 3);
    }
    updated.singingCharacterId = leadId;
    updated.isRecommendedShort = true;
    updated.includeInShort = true;
    updated.shortReason = 'Chorus highlight — high replayability for 9:16 YouTube Shorts';
  } else if (OUTRO_REGEX.test(newTitle)) {
    updated.sectionType = 'Outro';
    if (updated.lipSyncIntensity === 'reaction_only') {
      updated.lipSyncIntensity = 'gentle_hum';
    }
    updated.singingCharacterId = updated.singingCharacterId || leadId;
  } else if (BRIDGE_REGEX.test(newTitle)) {
    updated.sectionType = 'Bridge';
    updated.lipSyncIntensity = 'full_singing';
    updated.singingCharacterId = updated.singingCharacterId || leadId;
  } else if (VERSE_REGEX.test(newTitle)) {
    updated.sectionType = 'Verse';
    updated.lipSyncIntensity = 'full_singing';
    updated.singingCharacterId = updated.singingCharacterId || leadId;
  } else if (INTRO_REGEX.test(newTitle)) {
    updated.sectionType = 'Intro';
  }

  // If the user explicitly names character(s) in the scene title, involve those characters immediately
  const mentioned = detectMentionedCharacters(newTitle, castCharacters);
  if (mentioned.length > 0) {
    updated.characterIds = mentioned.map((c) => c.id);
    if (updated.lipSyncIntensity !== 'reaction_only') {
      updated.singingCharacterId = mentioned[0].id;
    }
  }

  const nextScenes = scenes.map((s, i) => (i === idx ? updated : s));
  return normalizeFollowingScenes(nextScenes, idx, castCharacters);
}

/**
 * Adjusts a scene's endSec and smoothly ripples ALL following scenes so there are
 * no overlaps, no gaps, every following scene stays >= MIN_SCENE_SEC, and the
 * timeline remains locked to the total audio duration.
 */
export function rippleAdjustSceneEnd(
  scenes: ScenePlan[],
  sceneIdx: number,
  requestedEndSec: number,
  audioDurationSec: number,
  castCharacters: CharacterProfile[]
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

  return normalizeFollowingScenes(nextScenes, sceneIdx, castCharacters);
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
  castCharacters: CharacterProfile[]
): ScenePlan[] {
  if (sceneIdx <= 0 || sceneIdx >= scenes.length) return scenes;
  // Moving sceneIdx's startSec is equivalent to moving sceneIdx - 1's endSec!
  return rippleAdjustSceneEnd(
    scenes,
    sceneIdx - 1,
    requestedStartSec,
    audioDurationSec,
    castCharacters
  );
}
