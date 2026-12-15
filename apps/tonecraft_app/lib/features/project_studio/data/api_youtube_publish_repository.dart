import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../core/network/api_client.dart';

/// Calls the server's YouTube functions. The creator's Google token lives only on
/// the server; this only ever sees a yes/no and the finished video's link.
class ApiYoutubePublishRepository implements YoutubePublishRepository {
  ApiYoutubePublishRepository(this._api);

  final ApiClient _api;

  @override
  Future<Result<YoutubeLinkStatus>> status() async {
    final res = await _api.postJson('youtube_status', body: const {});
    return res.map(
      (json) => YoutubeLinkStatus(
        configured: json['configured'] == true,
        connected: json['connected'] == true,
      ),
    );
  }

  @override
  Future<Result<String>> connect() async {
    final res = await _api.postJson('youtube_connect', body: const {});
    return res.flatMap((json) {
      final url = (json['url'] as String? ?? '').trim();
      if (!url.startsWith('https://')) {
        return const Result.err(
          ServerFailure('YouTube did not return a sign-in link.'),
        );
      }
      return Result.ok(url);
    });
  }

  @override
  Future<Result<void>> disconnect() async {
    final res = await _api.postJson('youtube_disconnect', body: const {});
    return res.map((_) {});
  }

  @override
  Future<Result<PublishedVideo>> publish(YoutubePublishRequest request) async {
    final res = await _api.postJson(
      'publish_youtube',
      body: {
        'projectId': request.projectId,
        'videoUrl': request.videoUrl,
        'title': request.title,
        'description': request.description,
        'tags': request.tags,
        'privacy': request.privacy.wire,
        if (request.madeForKids != null) 'madeForKids': request.madeForKids,
        // A zone-qualified UTC time: the server refuses a time without a zone.
        if (request.publishAt != null)
          'publishAt': request.publishAt!.toUtc().toIso8601String(),
      },
      // The server downloads the video and uploads it to YouTube.
      receiveTimeout: const Duration(minutes: 9),
    );
    return res.flatMap((json) {
      final id = (json['videoId'] as String? ?? '').trim();
      if (id.isEmpty) {
        return const Result.err(
          ServerFailure('YouTube did not confirm the upload.'),
        );
      }
      return Result.ok(
        PublishedVideo(
          videoId: id,
          url: json['url'] as String? ?? 'https://youtu.be/$id',
          privacyStatus: json['privacyStatus'] as String? ?? '',
          publishAt: json['publishAt'] as String?,
          uploadStatus: json['uploadStatus'] as String? ?? '',
        ),
      );
    });
  }
}
