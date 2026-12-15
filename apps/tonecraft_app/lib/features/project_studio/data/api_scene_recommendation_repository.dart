import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../location_vault/data/location_wire.dart';

import '../../../core/network/api_client.dart';
import 'scene_dto.dart';

/// Calls the server-side AI director (`recommend_scenes` Function, which holds
/// the Gemini key). Returns scene plans + director memory the caller persists.
class ApiSceneRecommendationRepository
    implements SceneRecommendationRepository {
  ApiSceneRecommendationRepository(this._api, [this._locations = noLocations]);

  final ApiClient _api;
  final LocationSupplier _locations;

  @override
  Future<Result<SceneRecommendation>> recommend({
    required String projectId,
    required String productionFlow,
    required String audioUrl,
    required String audioMimeType,
    required double audioDurationSec,
    String scriptText = '',
    String transcriptText = '',
    String concept = '',
    String visualStyle = '3D Stop-Motion Felt Storybook',
    String targetAge = 'Toddlers 2–5 yrs',
    String vocalMode = 'mixed',
    String narrationMode = 'mixed',
    String title = 'ToneCraft Video',
    List<String> castCharacterIds = const [],
    String? agentModel,
  }) async {
    final res = await _api.postJson(
      'recommend_scenes',
      body: {
        'locations': locationsToWire(_locations()),
        'projectId': projectId,
        'productionFlow': productionFlow,
        'audio': {
          'url': audioUrl,
          'mimeType': audioMimeType,
          'durationSec': audioDurationSec,
        },
        'scriptText': scriptText,
        'transcriptText': transcriptText,
        'concept': concept,
        'visualStyle': visualStyle,
        'targetAge': targetAge,
        'vocalMode': vocalMode,
        'narrationMode': narrationMode,
        'title': title,
        'castCharacterIds': castCharacterIds,
        if (agentModel != null) 'agentModel': agentModel,
      },
    );

    return res.flatMap((json) {
      final rawScenes = json['scenes'];
      if (rawScenes is! List || rawScenes.isEmpty) {
        return const Result.err(
          ServerFailure('Director returned no scenes.', code: 'no_scenes'),
        );
      }
      final scenes = rawScenes
          .whereType<Map>()
          .map((m) => SceneDto.fromPlan(m.cast<String, dynamic>()))
          .toList(growable: false);
      final memMap =
          (json['agentMemory'] as Map?)?.cast<String, dynamic>() ?? const {};
      return Result.ok(
        SceneRecommendation(
          scenes: scenes,
          memory: ProjectMemory(
            worldBible: memMap['worldBible'] as String? ?? '',
            characterContinuity: memMap['characterContinuity'] as String? ?? '',
            storyArcSummary: memMap['storyArcSummary'] as String? ?? '',
            userDirectives: memMap['userDirectives'] as String? ?? '',
            sceneContinuityLog: memMap['sceneContinuityLog'] as String? ?? '',
            version: (memMap['version'] as num?)?.toInt() ?? 1,
          ),
          modelUsed: json['modelUsed'] as String? ?? 'unknown',
          creditsUsed: (json['creditsUsed'] as num?)?.toInt() ?? 0,
        ),
      );
    });
  }
}
