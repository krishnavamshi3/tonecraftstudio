import 'character.dart';
import 'project.dart';
import 'scene.dart';

/// Builds a free, instant scene timeline from the audio duration alone — a
/// non-AI "beat grid" that chunks the track into 8–12s scenes with sensible
/// section/cast/performance defaults, so a creator can start a project with
/// **0 credits**, before (or instead of) calling the AI director.
///
/// Pure: no I/O, no AI, no key. The migrated equivalent of the legacy
/// `/analyze` `local_grid` path (`buildLocalBeatGridScenes`). The caller fills
/// in [projectId]/[ownerId] and persists the result via the scene repository,
/// exactly as it does with AI-recommended scenes.
List<Scene> buildLocalBeatGrid({
  required String projectId,
  required String ownerId,
  required num durationSec,
  String concept = '',
  List<Character> cast = const [],
  Map<String, CastRole> castRoles = const {},
  String vocalMode = 'mixed',
}) {
  final safeDuration = durationSec.round() < 6 ? 6 : durationSec.round();
  // Aim for 8–12s clips to minimise model calls and keep visual flow.
  final targetChunk = safeDuration <= 24
      ? 8
      : safeDuration <= 60
      ? 10
      : 12;
  final rawCount = (safeDuration / targetChunk).round();
  final count = rawCount < 1 ? 1 : rawCount;

  final castIds = cast.map((c) => c.id).toList(growable: false);
  final lead = castIds.isNotEmpty ? castIds.first : '';
  final coStar = castIds.length > 1 ? castIds[1] : lead;

  Character? leadSinger;
  for (final c in cast) {
    if (castRoles[c.id] == CastRole.leadSinger) {
      leadSinger = c;
      break;
    }
  }
  final useOffscreenAction =
      vocalMode == 'offscreen_singer' ||
      (vocalMode == 'mixed' && leadSinger == null);
  final String? activeSingerId = useOffscreenAction
      ? null
      : (leadSinger?.id ?? (lead.isNotEmpty ? lead : null));

  final defaultConcept = concept.trim().isEmpty
      ? 'Warm storybook nursery rhyme scene'
      : concept;

  final scenes = <Scene>[];
  var cursor = 0;
  for (var i = 0; i < count; i++) {
    final remaining = safeDuration - cursor;
    final scenesLeft = count - i;
    final rawDur = (remaining / scenesLeft).round();
    final dur = rawDur.clamp(3, 15);
    final end = i == count - 1
        ? (cursor + 15 < safeDuration ? cursor + 15 : safeDuration)
        : cursor + dur;
    final actualDur = (end - cursor).clamp(3, 15);
    final isHook = i == 0 || i == 1;
    final sectionType = i == 0
        ? 'Chorus'
        : i == count - 1
        ? 'Outro'
        : (i.isOdd ? 'Verse' : 'Chorus');

    final List<String> sceneCharIds = castIds.isEmpty
        ? const []
        : (i.isEven
              ? [lead, if (coStar.isNotEmpty && coStar != lead) coStar]
              : castIds.take(3).toList());

    scenes.add(
      Scene(
        id: 'scene_${i + 1}',
        projectId: projectId,
        ownerId: ownerId,
        index: i + 1,
        title: i == 0
            ? 'Opening Hook & Main Cast Intro'
            : i == count - 1
            ? 'Closing Chorus & Goodnight Wave'
            : '$sectionType Beat ${i + 1}',
        startSec: cursor,
        endSec: cursor + actualDur,
        durationSec: actualDur,
        lyrics:
            '[Enter or adjust nursery rhyme lyrics for ${cursor}s–${cursor + actualDur}s]',
        sectionType: sectionType,
        characterIds: sceneCharIds,
        singingCharacterId: activeSingerId,
        lipSyncIntensity: useOffscreenAction
            ? 'action_response'
            : (i == count - 1 ? 'gentle_hum' : 'full_singing'),
        visualPrompt: useOffscreenAction
            ? '$defaultConcept — Scene ${i + 1} with characters performing '
                  'playful physical actions and reacting expressively to the '
                  'off-screen rhyme.'
            : '$defaultConcept — Scene ${i + 1} featuring expressive '
                  'performance and playful movement synced to the beat.',
        cameraMotion: i.isEven
            ? 'Gentle push-in medium close-up'
            : 'Smooth storybook pan',
        isRecommendedShort: isHook,
        shortReason: isHook
            ? 'High-energy opening hook ideal for 9:16 YouTube Shorts retention'
            : 'Best kept for full 16:9 YouTube Long video',
        includeInShort: isHook,
      ),
    );
    cursor += actualDur;
  }
  return scenes;
}
