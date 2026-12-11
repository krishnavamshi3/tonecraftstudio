import 'package:tonecraft_core/tonecraft_core.dart';

import '../entities/scene.dart';

/// Read/write access to a project's scene timeline
/// (`/projects/{id}/scenes`). CRUD is Firestore-direct, rules-enforced.
abstract interface class SceneRepository {
  Stream<List<Scene>> watchScenes(String projectId, String ownerId);

  /// Replace the whole timeline atomically (delete existing, write the new set).
  Future<Result<void>> replaceScenes(
    String projectId,
    String ownerId,
    List<Scene> scenes,
  );

  Future<Result<Scene>> updateScene(Scene scene);
}

/// A scene recommendation returned by the AI director (Function).
class SceneRecommendation {
  const SceneRecommendation({
    required this.scenes,
    required this.memory,
    required this.modelUsed,
    required this.creditsUsed,
  });

  final List<Scene> scenes;
  final ProjectMemory memory;
  final String modelUsed;
  final int creditsUsed;
}

/// Port for the server-side AI director (needs the Gemini key, so it runs in a
/// Function). Returns scene plans the caller persists via [SceneRepository].
abstract interface class SceneRecommendationRepository {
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
    String title = 'ToneCraft Video',
    List<String> castCharacterIds = const [],
    String? agentModel,
  });
}
