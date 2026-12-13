import 'package:tonecraft_core/tonecraft_core.dart';

import '../entities/voiceover.dart';

/// Read/write access to a project's per-scene voice-overs
/// (`/projects/{id}/voiceovers/{sceneId}`). The creator writes only the script;
/// the audio fields are written by the server, so this port cannot forge them.
abstract interface class VoiceoverRepository {
  Stream<List<SceneVoiceover>> watchVoiceovers(
    String projectId,
    String ownerId,
  );

  /// Save the creator's script for a scene (creates the doc if needed).
  Future<Result<void>> saveScript(
    String projectId,
    String ownerId,
    String sceneId,
    String script,
  );

  /// Delete one scene's voice-over (script + audio). A deliberate user action.
  Future<Result<void>> deleteVoiceover(String projectId, String sceneId);

  /// Delete every voice-over in the project (timeline rebuild / clear all).
  Future<Result<void>> deleteAll(String projectId, String ownerId);
}

/// The audio the `generate_scene_voiceover` Function produced.
class GeneratedSceneVoiceover {
  const GeneratedSceneVoiceover({
    required this.url,
    required this.durationSec,
    required this.voices,
    required this.fitsScene,
    required this.creditsUsed,
    this.alreadyReady = false,
    this.modelUsed = '',
  });

  final String url;
  final double durationSec;

  /// speaker -> voice actually used in this scene.
  final Map<String, String> voices;

  /// False when the audio is longer than the scene's clip.
  final bool fitsScene;

  /// The same script was already voiced: nothing generated or billed.
  final bool alreadyReady;
  final int creditsUsed;
  final String modelUsed;
}

/// Port for the server-side per-scene voice-over (needs the Gemini key). The
/// server attaches the result to the scene's voice-over doc itself.
abstract interface class SceneVoiceoverGenerationRepository {
  Future<Result<GeneratedSceneVoiceover>> generate({
    required String projectId,
    required String sceneId,
    required String script,
    required List<String> cast,
    Map<String, String> voices = const {},
    int sceneDurationSec = 0,
    String? mood,
    String? title,
    String narrationMode = 'mixed',

    /// Re-render even if this script already has audio (costs credits).
    bool force = false,
  });
}
