import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../location_vault/data/location_wire.dart';

import '../../../core/network/api_client.dart';

/// Calls the server-side `generate_frame` Function (holds the Gemini key).
/// Returns the stored keyframe URL the caller persists onto the scene.
class ApiFrameGenerationRepository implements FrameGenerationRepository {
  ApiFrameGenerationRepository(this._api, [this._locations = noLocations]);

  final ApiClient _api;
  final LocationSupplier _locations;

  @override
  Future<Result<GeneratedFrame>> generate({
    required String tier,
    required Scene scene,
    required String aspectRatio,
    required String visualStyle,
    required String projectTitle,
    required String projectId,
    Scene? previousScene,
    String worldBible = '',
    List<Character> characters = const [],
    Map<String, CastRole> castRoles = const {},
    String? imageModel,
    String? imageSize,
    String? repromptInstruction,
    bool useCurrentFrameAsBase = false,
  }) async {
    final res = await _api.postJson(
      'generate_frame',
      body: {
        'locations': locationsToWire(_locations()),
        'tier': tier,
        'scene': _sceneBody(scene),
        if (previousScene != null) 'previousScene': _sceneBody(previousScene),
        'aspectRatio': aspectRatio,
        'visualStyle': visualStyle,
        'projectTitle': projectTitle,
        'projectId': projectId,
        'agentMemory': {'worldBible': worldBible},
        'characters': [
          for (final c in characters) _characterBody(c, castRoles),
        ],
        if (imageModel != null) 'imageModel': imageModel,
        if (imageSize != null) 'imageSize': imageSize,
        if (repromptInstruction != null)
          'repromptInstruction': repromptInstruction,
        'useCurrentFrameAsBase': useCurrentFrameAsBase,
      },
      receiveTimeout: const Duration(minutes: 5),
    );

    return res.flatMap((json) {
      final url = json['frameUrl'] as String?;
      if (url == null || url.isEmpty) {
        return const Result.err(
          ServerFailure(
            'Frame generation returned no image.',
            code: 'no_frame',
          ),
        );
      }
      return Result.ok(
        GeneratedFrame(
          frameUrl: url,
          tier: json['tier'] as String? ?? tier,
          modelUsed: json['modelUsed'] as String? ?? 'unknown',
          imageSize: json['imageSize'] as String? ?? '',
          creditsUsed: (json['creditsUsed'] as num?)?.toInt() ?? 0,
        ),
      );
    });
  }

  Map<String, dynamic> _sceneBody(Scene s) => {
    'id': s.id,
    'index': s.index,
    'title': s.title,
    'sectionType': s.sectionType,
    'visualPrompt': s.visualPrompt,
    'cameraMotion': s.cameraMotion,
    'ideationNotes': s.ideationNotes,
    'characterIds': s.characterIds,
    'singingCharacterId': s.singingCharacterId,
    if (s.locationTag != null) 'locationTag': s.locationTag,
    'draftFrameUrl': s.draftFrameUrl,
    'finalFrameUrl': s.finalFrameUrl,
  };

  Map<String, dynamic> _characterBody(
    Character c,
    Map<String, CastRole> castRoles,
  ) => {
    'id': c.id,
    'name': c.name,
    'role': castRoles[c.id]?.wire ?? '',
    'styleDna': c.styleDna,
    'referenceImages': c.referenceImages,
  };
}
