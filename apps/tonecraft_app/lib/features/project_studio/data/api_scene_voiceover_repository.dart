import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../core/network/api_client.dart';

/// Calls the server-side `generate_scene_voiceover` Function. It checks every
/// line's speaker against [cast] (+ Narrator), gives each speaker a distinct
/// voice, and attaches the audio to the scene's voice-over doc itself.
class ApiSceneVoiceoverRepository
    implements SceneVoiceoverGenerationRepository {
  ApiSceneVoiceoverRepository(this._api);

  final ApiClient _api;

  @override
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
    bool force = false,
  }) async {
    final res = await _api.postJson(
      'generate_scene_voiceover',
      body: {
        'projectId': projectId,
        'sceneId': sceneId,
        'script': script,
        'cast': cast,
        'voices': voices,
        'sceneDurationSec': sceneDurationSec,
        if (mood != null && mood.isNotEmpty) 'mood': mood,
        if (title != null && title.isNotEmpty) 'title': title,
        'narrationMode': narrationMode,
        if (force) 'force': true,
      },
      receiveTimeout: const Duration(minutes: 3),
    );
    return res.flatMap((json) {
      final audio = json['audio'];
      final url = audio is Map ? audio['url'] as String? : null;
      if (url == null || url.isEmpty) {
        return const Result.err(
          ServerFailure('Voice-over returned no audio.', code: 'no_audio'),
        );
      }
      final voicesRaw = json['voices'];
      return Result.ok(
        GeneratedSceneVoiceover(
          url: url,
          durationSec: (audio['durationSec'] as num?)?.toDouble() ?? 0,
          voices: {
            if (voicesRaw is Map)
              for (final e in voicesRaw.entries)
                if (e.value is String) e.key as String: e.value as String,
          },
          fitsScene: json['fitsScene'] as bool? ?? true,
          alreadyReady: json['alreadyReady'] as bool? ?? false,
          creditsUsed: (json['creditsUsed'] as num?)?.toInt() ?? 0,
          modelUsed: json['modelUsed'] as String? ?? '',
        ),
      );
    });
  }
}
