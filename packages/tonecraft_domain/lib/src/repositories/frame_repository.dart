import 'package:tonecraft_core/tonecraft_core.dart';

import '../entities/character.dart';
import '../entities/project.dart';
import '../entities/scene.dart';

/// A starting keyframe produced by the `generate_frame` Function.
class GeneratedFrame {
  const GeneratedFrame({
    required this.frameUrl,
    required this.tier,
    required this.modelUsed,
    required this.imageSize,
    required this.creditsUsed,
  });

  final String frameUrl;
  final String tier; // 'draft' | 'final'
  final String modelUsed;
  final String imageSize;
  final int creditsUsed;
}

/// Port for server-side starting-frame generation (needs the Gemini key, so it
/// runs in a Function). The caller persists the returned URL onto the [Scene].
abstract interface class FrameGenerationRepository {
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
  });
}
