import 'package:tonecraft_core/tonecraft_core.dart';

import '../entities/character.dart';
import '../entities/scene.dart';

/// A finished render returned by the `assemble_video` Function.
class AssembledVideo {
  const AssembledVideo({
    required this.format,
    required this.mode,
    required this.url,
    required this.filename,
    required this.durationSec,
    required this.sceneCount,
    required this.renderedAt,
    this.isAnimaticPreview = false,
  });

  final String format; // '16:9' | '9:16'
  final String mode;
  final String url;
  final String filename;
  final int durationSec;
  final int sceneCount;
  final String renderedAt;
  final bool isAnimaticPreview;
}

/// Port for server-side video assembly (ffmpeg on Cloud Run, holds no key but
/// needs the render image). The caller persists the result onto the project's
/// `outputs` slot for the exported aspect ratio.
abstract interface class AssemblyRepository {
  Future<Result<AssembledVideo>> assemble({
    required String projectId,
    required String projectTitle,
    required String audioUrl,
    required String aspectRatio, // '16:9' | '9:16'
    required List<Scene> scenes,
    List<Character> characters = const [],
    bool burnSubtitles = false,
    bool upscale1080p = false,
    bool allowAnimaticFallback = false,
    String shortsMode = 'reframe_highlights',
    // Story flow: keep each clip's generated speech; no master track needed.
    bool useClipAudio = false,
  });
}
