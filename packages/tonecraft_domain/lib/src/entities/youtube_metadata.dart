import 'package:equatable/equatable.dart';

/// What a creator pastes into YouTube when uploading: an SEO-friendly title,
/// description and tags, plus the few words to put on the thumbnail.
class YoutubeMetadata extends Equatable {
  const YoutubeMetadata({
    required this.title,
    required this.description,
    this.tags = const [],
    this.hashtags = const [],
    this.thumbnailText = '',
  });

  final String title;
  final String description;
  final List<String> tags;

  /// `#word` tokens — YouTube shows the first three above the title.
  final List<String> hashtags;

  /// A punchy hook (a few words) for the thumbnail; different from the title.
  final String thumbnailText;

  /// YouTube's tag box takes one comma-separated line (max 500 characters).
  String get tagsLine => tags.join(', ');

  /// The description as pasted into YouTube: the body, then the hashtags.
  String get descriptionWithHashtags => [
    description.trim(),
    if (hashtags.isNotEmpty) hashtags.join(' '),
  ].where((p) => p.isNotEmpty).join('\n\n');

  YoutubeMetadata copyWith({
    String? title,
    String? description,
    List<String>? tags,
    List<String>? hashtags,
    String? thumbnailText,
  }) {
    return YoutubeMetadata(
      title: title ?? this.title,
      description: description ?? this.description,
      tags: tags ?? this.tags,
      hashtags: hashtags ?? this.hashtags,
      thumbnailText: thumbnailText ?? this.thumbnailText,
    );
  }

  /// The whole upload sheet as one text file the creator can keep.
  String toUploadSheet() => [
    'TITLE',
    title,
    '',
    'DESCRIPTION',
    descriptionWithHashtags,
    '',
    'TAGS',
    tagsLine,
    if (thumbnailText.trim().isNotEmpty) ...[
      '',
      'THUMBNAIL TEXT',
      thumbnailText,
    ],
    '',
  ].join('\n');

  @override
  List<Object?> get props => [
    title,
    description,
    tags,
    hashtags,
    thumbnailText,
  ];
}

/// One scene as the metadata writer sees it: its title and what is said in it.
class YoutubeSceneBrief extends Equatable {
  const YoutubeSceneBrief({
    required this.index,
    this.title = '',
    this.text = '',
  });

  final int index;
  final String title;
  final String text;

  @override
  List<Object?> get props => [index, title, text];
}
