import 'package:tonecraft_core/tonecraft_core.dart';

import '../entities/youtube_publish.dart';

/// Port for linking a YouTube channel and publishing a finished video to it
/// (server functions `youtube_*` and `publish_youtube`). Google's tokens stay on
/// the server.
abstract interface class YoutubePublishRepository {
  Future<Result<YoutubeLinkStatus>> status();

  /// Google's consent-screen address, to open in the browser.
  Future<Result<String>> connect();

  Future<Result<void>> disconnect();

  Future<Result<PublishedVideo>> publish(YoutubePublishRequest request);
}
