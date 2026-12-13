import 'package:tonecraft_core/tonecraft_core.dart';

import '../entities/youtube_metadata.dart';

/// The metadata an AI model wrote, with what it cost.
class WrittenYoutubeMetadata {
  const WrittenYoutubeMetadata({
    required this.metadata,
    required this.creditsUsed,
    this.modelUsed = '',
  });

  final YoutubeMetadata metadata;
  final int creditsUsed;
  final String modelUsed;
}

/// Port for the server-side AI writer of YouTube upload details
/// (`draft_youtube_metadata`). Text only — nothing is generated or saved.
abstract interface class YoutubeMetadataWriterRepository {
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
  });
}
