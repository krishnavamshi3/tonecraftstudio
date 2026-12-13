import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../core/network/api_client.dart';

/// Calls the server-side `generate_background_music` Function. It makes an
/// instrumental, loopable bed with Lyria and attaches the audio to the project's
/// music doc itself.
class ApiBackgroundMusicRepository
    implements BackgroundMusicGenerationRepository {
  ApiBackgroundMusicRepository(this._api);

  final ApiClient _api;

  @override
  Future<Result<GeneratedBackgroundMusic>> generate({
    required String projectId,
    required String prompt,
    String? title,
    bool force = false,
  }) async {
    final res = await _api.postJson(
      'generate_background_music',
      body: {
        'projectId': projectId,
        'prompt': prompt,
        if (title != null && title.isNotEmpty) 'title': title,
        if (force) 'force': true,
      },
      receiveTimeout: const Duration(minutes: 5),
    );
    return res.flatMap((json) {
      final audio = json['audio'];
      final url = audio is Map ? audio['url'] as String? : null;
      if (url == null || url.isEmpty) {
        return const Result.err(
          ServerFailure('Music returned no audio.', code: 'no_audio'),
        );
      }
      return Result.ok(
        GeneratedBackgroundMusic(
          url: url,
          durationSec: (audio['durationSec'] as num?)?.toDouble() ?? 0,
          alreadyReady: json['alreadyReady'] as bool? ?? false,
          creditsUsed: (json['creditsUsed'] as num?)?.toInt() ?? 0,
          modelUsed: json['modelUsed'] as String? ?? '',
        ),
      );
    });
  }
}
