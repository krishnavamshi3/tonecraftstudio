import 'package:equatable/equatable.dart';

/// Whether the server can publish to YouTube and whether this creator has linked a
/// channel. The channel's token never reaches the app — only this yes/no.
class YoutubeLinkStatus extends Equatable {
  const YoutubeLinkStatus({required this.configured, required this.connected});

  /// The server has its Google credentials set up.
  final bool configured;

  /// This creator has linked a channel.
  final bool connected;

  @override
  List<Object?> get props => [configured, connected];
}

/// Who the video is visible to. Scheduling needs [private] — YouTube then makes it
/// public at the chosen time.
enum YoutubePrivacy {
  private('private', 'Private'),
  unlisted('unlisted', 'Unlisted'),
  public('public', 'Public');

  const YoutubePrivacy(this.wire, this.label);

  final String wire;
  final String label;
}

/// What the creator asked to publish. [madeForKids] is nullable on purpose: it
/// must be answered explicitly, never assumed.
class YoutubePublishRequest extends Equatable {
  const YoutubePublishRequest({
    required this.projectId,
    required this.videoUrl,
    required this.title,
    this.description = '',
    this.tags = const [],
    this.privacy = YoutubePrivacy.private,
    this.madeForKids,
    this.publishAt,
  });

  final String projectId;
  final String videoUrl;
  final String title;
  final String description;
  final List<String> tags;
  final YoutubePrivacy privacy;
  final bool? madeForKids;

  /// When YouTube should make it public. Null publishes now (at [privacy]).
  final DateTime? publishAt;

  @override
  List<Object?> get props => [
    projectId,
    videoUrl,
    title,
    description,
    tags,
    privacy,
    madeForKids,
    publishAt,
  ];
}

/// What YouTube actually did. [privacyStatus] is what YouTube set, which can differ
/// from what was asked: an API project that hasn't passed YouTube's audit is forced
/// to private.
class PublishedVideo extends Equatable {
  const PublishedVideo({
    required this.videoId,
    required this.url,
    required this.privacyStatus,
    this.publishAt,
    this.uploadStatus = '',
  });

  final String videoId;
  final String url;
  final String privacyStatus;
  final String? publishAt;
  final String uploadStatus;

  @override
  List<Object?> get props => [
    videoId,
    url,
    privacyStatus,
    publishAt,
    uploadStatus,
  ];
}
