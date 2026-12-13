import 'package:tonecraft_core/tonecraft_core.dart';

import '../entities/audio_asset.dart';
import '../entities/project.dart';

/// A transcription draft returned by the server-side transcriber.
class GeneratedTranscript {
  const GeneratedTranscript({
    required this.transcriptText,
    required this.modelUsed,
    required this.creditsUsed,
    this.tctText = '',
  });

  final String transcriptText;
  final String modelUsed;
  final int creditsUsed;

  /// The transcript in the ToneCraft Transcript Format (docs/FORMATS.md);
  /// empty when the server predates it.
  final String tctText;
}

/// Port for server-side song transcription (needs the Gemini key, so it runs in
/// a Function). The caller persists `transcriptText` onto the project.
abstract interface class TranscriptionRepository {
  Future<Result<GeneratedTranscript>> transcribe({
    required AudioAsset audio,
    String? projectId,
    String? title,
    ProjectType? projectType,
  });
}
