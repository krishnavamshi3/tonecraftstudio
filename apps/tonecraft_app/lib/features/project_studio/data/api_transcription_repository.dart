import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../core/network/api_client.dart';

/// Calls the server-side `transcribe_song` Function (holds the Gemini key).
/// Returns the transcript text the caller persists onto the project.
class ApiTranscriptionRepository implements TranscriptionRepository {
  ApiTranscriptionRepository(this._api);

  final ApiClient _api;

  @override
  Future<Result<GeneratedTranscript>> transcribe({
    required AudioAsset audio,
    String? projectId,
    String? title,
    ProjectType? projectType,
  }) async {
    final res = await _api.postJson(
      'transcribe_song',
      body: {
        'audio': {
          'url': audio.url,
          'mimeType': audio.mimeType,
          'durationSec': audio.durationSec,
          'originalName': audio.originalName,
        },
        if (projectId != null) 'projectId': projectId,
        if (title != null) 'title': title,
        if (projectType != null) 'projectType': projectType.wire,
      },
    );

    return res.flatMap((json) {
      final text = json['transcriptText'] as String?;
      if (text == null || text.isEmpty) {
        return const Result.err(
          ServerFailure(
            'Transcription returned no text.',
            code: 'no_transcript',
          ),
        );
      }
      return Result.ok(
        GeneratedTranscript(
          transcriptText: text,
          modelUsed: json['modelUsed'] as String? ?? 'unknown',
          creditsUsed: (json['creditsUsed'] as num?)?.toInt() ?? 0,
          tctText: json['tctText'] as String? ?? '',
        ),
      );
    });
  }
}
