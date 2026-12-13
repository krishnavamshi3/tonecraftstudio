import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../core/network/api_client.dart';

/// Calls the server-side `draft_music_prompt` Function: an AI model reads every
/// scene (mood, what happens, length) and the voice-overs and writes the music
/// brief. Text only — the server neither generates audio nor saves anything.
class ApiMusicPromptRepository implements MusicPromptWriterRepository {
  ApiMusicPromptRepository(this._api);

  final ApiClient _api;

  @override
  Future<Result<WrittenMusicPrompt>> write({
    required String projectId,
    required String title,
    required String concept,
    required String visualStyle,
    required String targetAge,
    required List<MusicSceneBrief> scenes,
  }) async {
    final res = await _api.postJson(
      'draft_music_prompt',
      body: {
        'projectId': projectId,
        'project': {
          'title': title,
          'concept': concept,
          'visualStyle': visualStyle,
          'targetAge': targetAge,
        },
        'scenes': [
          for (final s in scenes)
            {
              'index': s.index,
              'durationSec': s.durationSec,
              if (s.title.isNotEmpty) 'title': s.title,
              if (s.mood.isNotEmpty) 'mood': s.mood,
              if (s.action.isNotEmpty) 'action': s.action,
              if (s.voiceover.isNotEmpty) 'voiceover': s.voiceover,
            },
        ],
      },
      receiveTimeout: const Duration(seconds: 90),
    );
    return res.flatMap((json) {
      final prompt = (json['prompt'] as String? ?? '').trim();
      if (prompt.isEmpty) {
        return const Result.err(
          ServerFailure('The AI returned no music prompt.', code: 'no_prompt'),
        );
      }
      return Result.ok(
        WrittenMusicPrompt(
          prompt: prompt,
          creditsUsed: (json['creditsUsed'] as num?)?.toInt() ?? 0,
          modelUsed: json['modelUsed'] as String? ?? '',
        ),
      );
    });
  }
}
