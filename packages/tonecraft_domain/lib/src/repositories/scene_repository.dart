import 'package:tonecraft_core/tonecraft_core.dart';

import '../entities/character.dart';
import '../entities/project.dart';
import '../entities/scene.dart';

/// Read/write access to a project's scene timeline
/// (`/projects/{id}/scenes`). CRUD is Firestore-direct, rules-enforced.
abstract interface class SceneRepository {
  Stream<List<Scene>> watchScenes(String projectId, String ownerId);

  /// Replace the whole timeline atomically (delete existing, write the new set).
  ///
  /// With [includeMedia] (the default — a rebuild is a deliberate, confirmed
  /// action) the new scenes' frames/clips replace the old ones. Pass `false` for
  /// edits that must leave generated media exactly as stored (e.g. refining
  /// prompts).
  Future<Result<void>> replaceScenes(
    String projectId,
    String ownerId,
    List<Scene> scenes, {
    bool includeMedia = true,
  });

  /// Update a scene's editable fields. Generated media (frames, clips, their
  /// status) is NOT written unless [includeMedia] — the server attaches media
  /// when it is generated, so only a deliberate user action (delete, rebuild)
  /// may pass it, never an ordinary edit from a possibly stale copy.
  Future<Result<Scene>> updateScene(Scene scene, {bool includeMedia = false});

  /// The scene's current stored state (server truth), or null when it does not
  /// exist. Used to pick up what the server persisted for a generation.
  Future<Result<Scene?>> getScene(String projectId, String sceneId);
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
    String narrationMode = 'mixed',
    String title = 'ToneCraft Video',
    List<String> castCharacterIds = const [],
    String? agentModel,
  });
}

/// A re-direction returned by the Project Director Agent (Function): patched
/// scenes, an updated (version-bumped) memory file, and the agent's notes.
class SceneDirection {
  const SceneDirection({
    required this.scenes,
    required this.memory,
    required this.agentNotes,
    required this.modelUsed,
    required this.creditsUsed,
  });

  final List<Scene> scenes;
  final ProjectMemory memory;
  final String agentNotes;
  final String modelUsed;
  final int creditsUsed;
}

/// Port for the server-side Project Director Agent (agent-direct). Refines an
/// existing timeline (one scene or all) without re-timing it.
abstract interface class SceneDirectionRepository {
  Future<Result<SceneDirection>> direct({
    required String projectId,
    required List<Scene> scenes,
    required Project project,
    List<Character> characters = const [],
    String scope = 'all',
    String? targetSceneId,
    String customInstruction = '',
    String? agentModel,
  });
}
