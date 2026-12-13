import 'package:tonecraft_core/tonecraft_core.dart';

import '../entities/character.dart';
import '../entities/project.dart';
import '../entities/scene.dart';

/// A per-scene video clip produced by the `generate_scene` Function.
class GeneratedSceneVideo {
  const GeneratedSceneVideo({
    required this.clipUrl,
    required this.creditsUsed,
    required this.durationSec,
    required this.modelUsed,
    required this.resolutionUsed,
    this.interactionId,
    this.extendedFromPrevious = false,
    this.alreadyReady = false,
  });

  final String clipUrl;

  /// Native extension handle to chain the next scene seamlessly from this one.
  final String? interactionId;
  final bool extendedFromPrevious;

  /// The scene already had this clip, so nothing was generated or billed.
  final bool alreadyReady;
  final int creditsUsed;
  final int durationSec;
  final String modelUsed;
  final String resolutionUsed;
}

/// Port for server-side per-scene video rendering (needs the Gemini key, so it
/// runs in a Function). The caller persists the clip URL + interaction id +
/// status onto the [Scene], per aspect ratio.
abstract interface class VideoGenerationRepository {
  Future<Result<GeneratedSceneVideo>> generate({
    required Scene scene,
    required String aspectRatio, // '16:9' | '9:16'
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

    /// Re-render even if a ready clip exists (replaces it; costs credits).
    bool force = false,
  });
}
