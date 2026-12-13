import 'package:tonecraft_core/tonecraft_core.dart';

import '../entities/project_music.dart';

/// Read/write access to a project's background-music doc
/// (`/projects/{id}/music/track`). The creator writes only the prompt; the audio
/// fields are written by the server, so this port cannot forge them.
abstract interface class MusicRepository {
  /// The project's music, or null when none has been started.
  Stream<ProjectMusic?> watchMusic(String projectId, String ownerId);

  /// Save the creator's music prompt (creates the doc if needed).
  Future<Result<void>> savePrompt(
    String projectId,
    String ownerId,
    String prompt,
  );

  /// Delete the track (prompt + audio). A deliberate user action.
  Future<Result<void>> deleteMusic(String projectId);
}

/// The audio the `generate_background_music` Function produced.
class GeneratedBackgroundMusic {
  const GeneratedBackgroundMusic({
    required this.url,
    required this.durationSec,
    required this.creditsUsed,
    this.alreadyReady = false,
    this.modelUsed = '',
  });

  final String url;
  final double durationSec;

  /// The same prompt was already made: nothing generated or billed.
  final bool alreadyReady;
  final int creditsUsed;
  final String modelUsed;
}

/// Port for the server-side music generation (needs the Gemini key). The server
/// attaches the result to the project's music doc itself.
abstract interface class BackgroundMusicGenerationRepository {
  Future<Result<GeneratedBackgroundMusic>> generate({
    required String projectId,
    required String prompt,
    String? title,

    /// Re-make even if this prompt already has audio (costs credits).
    bool force = false,
  });
}

/// A music prompt an AI model wrote from the whole project.
class WrittenMusicPrompt {
  const WrittenMusicPrompt({
    required this.prompt,
    required this.creditsUsed,
    this.modelUsed = '',
  });

  final String prompt;
  final int creditsUsed;
  final String modelUsed;
}

/// Port for the server-side AI music-prompt writer (`draft_music_prompt`). It reads
/// every scene and voice-over and returns text only — nothing is generated or saved.
abstract interface class MusicPromptWriterRepository {
  Future<Result<WrittenMusicPrompt>> write({
    required String projectId,
    required String title,
    required String concept,
    required String visualStyle,
    required String targetAge,
    required List<MusicSceneBrief> scenes,
  });
}
