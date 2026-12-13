import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../core/network/api_client.dart';

/// Calls the server-side `draft_youtube_metadata` Function: an AI model reads the
/// concept and every scene's spoken text and writes the YouTube title,
/// description, tags and thumbnail hook. Text only — nothing is saved.
class ApiYoutubeMetadataRepository implements YoutubeMetadataWriterRepository {
  ApiYoutubeMetadataRepository(this._api);

  final ApiClient _api;

  @override
  Future<Result<WrittenYoutubeMetadata>> write({
    required String projectId,
    required String title,
    required String concept,
    required String visualStyle,
    required String targetAge,
    required bool isShort,
    required int totalSeconds,
    required List<String> characters,
    required List<YoutubeSceneBrief> scenes,
  }) async {
    final res = await _api.postJson(
      'draft_youtube_metadata',
      body: {
        'projectId': projectId,
        'project': {
          'title': title,
          'concept': concept,
          'visualStyle': visualStyle,
          'targetAge': targetAge,
          'isShort': isShort,
          'totalSeconds': totalSeconds,
          'characters': characters,
        },
        'scenes': [
          for (final s in scenes)
            {
              'index': s.index,
              if (s.title.isNotEmpty) 'title': s.title,
              if (s.text.isNotEmpty) 'text': s.text,
            },
        ],
      },
      receiveTimeout: const Duration(seconds: 90),
    );
    return res.flatMap((json) {
      final title = (json['title'] as String? ?? '').trim();
      if (title.isEmpty) {
        return const Result.err(
          ServerFailure(
            'The AI returned no YouTube details.',
            code: 'no_metadata',
          ),
        );
      }
      List<String> strings(Object? v) => [
        if (v is List)
          for (final e in v)
            if (e is String && e.trim().isNotEmpty) e.trim(),
      ];
      return Result.ok(
        WrittenYoutubeMetadata(
          metadata: YoutubeMetadata(
            title: title,
            description: (json['description'] as String? ?? '').trim(),
            tags: strings(json['tags']),
            hashtags: strings(json['hashtags']),
            thumbnailText: (json['thumbnailText'] as String? ?? '').trim(),
          ),
          creditsUsed: (json['creditsUsed'] as num?)?.toInt() ?? 0,
          modelUsed: json['modelUsed'] as String? ?? '',
        ),
      );
    });
  }
}
