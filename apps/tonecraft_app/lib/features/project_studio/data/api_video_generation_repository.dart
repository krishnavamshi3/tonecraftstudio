import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../location_vault/data/location_wire.dart';

import '../../../core/network/api_client.dart';

/// Calls the server-side `generate_scene` Function (holds the Gemini key).
/// Renders one aspect-ratio clip, chaining from the previous scene's
/// interaction id when continuing. Returns the stored clip URL + interaction
/// id the caller persists onto the scene.
class ApiVideoGenerationRepository implements VideoGenerationRepository {
  ApiVideoGenerationRepository(this._api, [this._locations = noLocations]);

  final ApiClient _api;
  final LocationSupplier _locations;

  @override
  Future<Result<GeneratedSceneVideo>> generate({
    required Scene scene,
    required String aspectRatio,
    required String visualStyle,
    required String projectTitle,
    required String projectId,
    Scene? previousScene,
    String worldBible = '',
    List<Character> characters = const [],
    Map<String, CastRole> castRoles = const {},
    String? videoModel,
    String? resolution,
    String narrationMode = 'mixed',
    bool force = false,
  }) async {
    final res = await _api.postJson(
      'generate_scene',
      body: {
        'locations': locationsToWire(_locations()),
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
        if (videoModel != null) 'videoModel': videoModel,
        if (resolution != null) 'resolution': resolution,
        'narrationMode': narrationMode,
        if (force) 'force': true,
      },
      receiveTimeout: const Duration(minutes: 9),
    );

    return res.flatMap((json) {
      final url = json['clipUrl'] as String?;
      if (url == null || url.isEmpty) {
        return const Result.err(
          ServerFailure('Video generation returned no clip.', code: 'no_clip'),
        );
      }
      return Result.ok(
        GeneratedSceneVideo(
          clipUrl: url,
          interactionId: json['interactionId'] as String?,
          extendedFromPrevious: json['extendedFromPrevious'] as bool? ?? false,
          alreadyReady: json['alreadyReady'] as bool? ?? false,
          creditsUsed: (json['creditsUsed'] as num?)?.toInt() ?? 0,
          durationSec: (json['durationSec'] as num?)?.toInt() ?? 0,
          modelUsed: json['modelUsed'] as String? ?? 'unknown',
          resolutionUsed: json['resolutionUsed'] as String? ?? '',
        ),
      );
    });
  }

  /// The scene fields the director Function reads, including the per-aspect
  /// interaction ids so a continuation scene chains from the previous clip.
  Map<String, dynamic> _sceneBody(Scene s) => {
    'id': s.id,
    'index': s.index,
    'title': s.title,
    'sectionType': s.sectionType,
    'lyrics': s.lyrics,
    'visualPrompt': s.visualPrompt,
    'cameraMotion': s.cameraMotion,
    'animationPrompt': s.animationPrompt,
    'ideationNotes': s.ideationNotes,
    'lipSyncIntensity': s.lipSyncIntensity,
    'characterIds': s.characterIds,
    'singingCharacterId': s.singingCharacterId,
    if (s.locationTag != null) 'locationTag': s.locationTag,
    'extendPreviousScene': s.extendPreviousScene,
    'durationSec': s.durationSec,
    'draftFrameUrl': s.draftFrameUrl,
    'finalFrameUrl': s.finalFrameUrl,
    'videoInteractionId16x9': s.videoInteractionId16x9,
    'videoInteractionId9x16': s.videoInteractionId9x16,
    // Clip URLs let the server fall back to last-frame extension when the
    // native interaction id is unavailable (Phase G continuity fallback).
    'clip16x9Url': s.clip16x9Url,
    'clip9x16Url': s.clip9x16Url,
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
