import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../location_vault/data/location_wire.dart';

import '../../../core/network/api_client.dart';
import 'scene_dto.dart';

/// Calls the server-side Project Director Agent (`direct_scenes` Function, which
/// holds the Gemini key). Refines an existing timeline — one scene or all —
/// returning patched scenes + a version-bumped memory the caller persists.
class ApiSceneDirectionRepository implements SceneDirectionRepository {
  ApiSceneDirectionRepository(this._api, [this._locations = noLocations]);

  final ApiClient _api;
  final LocationSupplier _locations;

  @override
  Future<Result<SceneDirection>> direct({
    required String projectId,
    required List<Scene> scenes,
    required Project project,
    List<Character> characters = const [],
    String scope = 'all',
    String? targetSceneId,
    String customInstruction = '',
    String? agentModel,
  }) async {
    final res = await _api.postJson(
      'direct_scenes',
      body: {
        'locations': locationsToWire(_locations()),
        'projectId': projectId,
        'scope': scope,
        if (targetSceneId != null) 'targetSceneId': targetSceneId,
        if (customInstruction.trim().isNotEmpty)
          'customInstruction': customInstruction.trim(),
        if (agentModel != null) 'agentModel': agentModel,
        'scenes': scenes.map(_sceneBody).toList(growable: false),
        'project': {
          'title': project.title,
          'visualStyle': project.visualStyle,
          'targetAge': project.targetAge,
          'concept': project.concept,
          'vocalMode': project.vocalMode?.wire ?? 'mixed',
          'narrationMode': project.effectiveNarrationMode.wire,
          'castCharacterIds': project.castCharacterIds,
          if (project.agentMemory != null)
            'agentMemory': _memoryBody(project.agentMemory!),
        },
        'characters': [
          for (final c in characters) _characterBody(c, project.castRoles),
        ],
      },
    );

    return res.flatMap((json) {
      final rawScenes = json['scenes'];
      if (rawScenes is! List || rawScenes.isEmpty) {
        return const Result.err(
          ServerFailure('Director returned no scenes.', code: 'no_scenes'),
        );
      }
      final patched = rawScenes
          .whereType<Map>()
          .map((m) => SceneDto.fromPlan(m.cast<String, dynamic>()))
          .toList(growable: false);
      final memMap =
          (json['agentMemory'] as Map?)?.cast<String, dynamic>() ?? const {};
      return Result.ok(
        SceneDirection(
          scenes: patched,
          memory: ProjectMemory(
            worldBible: memMap['worldBible'] as String? ?? '',
            characterContinuity: memMap['characterContinuity'] as String? ?? '',
            storyArcSummary: memMap['storyArcSummary'] as String? ?? '',
            userDirectives: memMap['userDirectives'] as String? ?? '',
            sceneContinuityLog: memMap['sceneContinuityLog'] as String? ?? '',
            version: (memMap['version'] as num?)?.toInt() ?? 1,
          ),
          agentNotes: json['agentNotes'] as String? ?? '',
          modelUsed: json['modelUsed'] as String? ?? 'unknown',
          creditsUsed: (json['creditsUsed'] as num?)?.toInt() ?? 0,
        ),
      );
    });
  }

  Map<String, dynamic> _sceneBody(Scene s) => {
    'id': s.id,
    'index': s.index,
    'title': s.title,
    'startSec': s.startSec,
    'endSec': s.endSec,
    'durationSec': s.durationSec,
    'lyrics': s.lyrics,
    'ideationNotes': s.ideationNotes,
    'sectionType': s.sectionType,
    'characterIds': s.characterIds,
    'singingCharacterId': s.singingCharacterId,
    if (s.locationTag != null) 'locationTag': s.locationTag,
    'lipSyncIntensity': s.lipSyncIntensity,
    'visualPrompt': s.visualPrompt,
    'cameraMotion': s.cameraMotion,
    'extendPreviousScene': s.extendPreviousScene,
    'isRecommendedShort': s.isRecommendedShort,
    'shortReason': s.shortReason,
    'includeInShort': s.includeInShort,
    'reuseSourceSceneId': s.reuseSourceSceneId,
  };

  Map<String, dynamic> _characterBody(
    Character c,
    Map<String, CastRole> castRoles,
  ) => {
    'id': c.id,
    'name': c.name,
    'role': castRoles[c.id]?.wire ?? '',
    'styleDna': c.styleDna,
  };

  Map<String, dynamic> _memoryBody(ProjectMemory m) => {
    'worldBible': m.worldBible,
    'characterContinuity': m.characterContinuity,
    'storyArcSummary': m.storyArcSummary,
    'userDirectives': m.userDirectives,
    'sceneContinuityLog': m.sceneContinuityLog,
    'version': m.version,
  };
}
