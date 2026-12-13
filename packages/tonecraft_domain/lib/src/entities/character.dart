import 'package:equatable/equatable.dart';

import 'tag.dart';

/// Which side/angle of the character an image shows. [main] is the hero image
/// shown on cards and used first as the identity reference.
enum CharacterImageView {
  main('main', 'Main'),
  back('back', 'Back'),
  left('left', 'Left side'),
  right('right', 'Right side'),
  front('front', 'Front');

  const CharacterImageView(this.wire, this.label);

  /// The Firestore string.
  final String wire;

  /// Human label for the UI.
  final String label;

  static CharacterImageView fromWire(String? value) =>
      CharacterImageView.values.firstWhere(
        (v) => v.wire == value,
        orElse: () => CharacterImageView.main,
      );
}

/// One image of a character, tagged with the angle it shows.
class CharacterImage extends Equatable {
  const CharacterImage({required this.url, required this.view});

  final String url;
  final CharacterImageView view;

  @override
  List<Object?> get props => [url, view];
}

/// Where a character came from.
enum CharacterSource {
  uploaded('uploaded'),
  aiGenerated('ai_generated'),
  starterVault('starter_vault'),
  googleFlow('google_flow');

  const CharacterSource(this.wire);

  final String wire;

  static CharacterSource fromWire(String? value) =>
      CharacterSource.values.firstWhere(
        (s) => s.wire == value,
        orElse: () => CharacterSource.uploaded,
      );
}

/// A reusable character in the Global Vault (projectId == null) or scoped to a
/// project. Mirrors legacy `CharacterProfile` + firestore.rules `isValidCharacter`.
class Character extends Equatable {
  const Character({
    required this.id,
    required this.ownerId,
    required this.name,
    required this.source,
    required this.styleDna,
    required this.lipSyncStyle,
    required this.accentColor,
    required this.images,
    required this.usedInProjects,
    required this.createdAt,
    required this.updatedAt,
    this.projectId,
    this.parentCharacterId,
    this.memberCharacterIds = const [],
    this.tag = '',
  });

  final String id;
  final String ownerId;
  final String? projectId; // null => Global Vault

  /// Set when this character was developed from another one (same character,
  /// different outfit/look). Fixed at creation; the parent may be deleted later.
  final String? parentCharacterId;

  /// For a group character: the characters drawn together in it. Fixed at
  /// creation. Empty for an ordinary character.
  final List<String> memberCharacterIds;
  final String name;

  /// Stored '@Tag' (empty on legacy docs; see [handle]).
  final String tag;
  final CharacterSource source;
  final String styleDna;
  final String lipSyncStyle;
  final String accentColor;

  /// Ordered gallery; the [CharacterImageView.main] image is always first.
  /// Max [maxImages] (firestore.rules).
  final List<CharacterImage> images;
  final int usedInProjects;
  final DateTime createdAt;
  final DateTime updatedAt;

  static const maxImages = 5;

  bool get isGlobal => projectId == null;

  /// A look (outfit, age…) of another character rather than a standalone one.
  bool get isVariant => parentCharacterId != null;

  /// A group image of several other characters (see [memberCharacterIds]).
  bool get isGroup => memberCharacterIds.isNotEmpty;

  /// The '@Tag' used in scripts: stored tag, else derived from the name.
  String get handle => tag.isNotEmpty ? tag : Tag.make(name);

  /// The hero image (first image tagged main, else the first image), if any.
  CharacterImage? get mainImage {
    for (final i in images) {
      if (i.view == CharacterImageView.main) return i;
    }
    return images.isEmpty ? null : images.first;
  }

  /// Image URLs, main first — the shape the generation APIs consume.
  List<String> get referenceImages => [for (final i in images) i.url];

  Character copyWith({
    String? name,
    String? tag,
    String? styleDna,
    String? lipSyncStyle,
    String? accentColor,
    List<CharacterImage>? images,
    int? usedInProjects,
    String? projectId,
    bool makeGlobal = false,
    DateTime? updatedAt,
  }) {
    return Character(
      id: id,
      ownerId: ownerId,
      projectId: makeGlobal ? null : (projectId ?? this.projectId),
      parentCharacterId: parentCharacterId,
      memberCharacterIds: memberCharacterIds,
      name: name ?? this.name,
      tag: tag ?? this.tag,
      source: source,
      styleDna: styleDna ?? this.styleDna,
      lipSyncStyle: lipSyncStyle ?? this.lipSyncStyle,
      accentColor: accentColor ?? this.accentColor,
      images: images ?? this.images,
      usedInProjects: usedInProjects ?? this.usedInProjects,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  List<Object?> get props => [
    id,
    ownerId,
    projectId,
    parentCharacterId,
    memberCharacterIds,
    name,
    tag,
    source,
    styleDna,
    lipSyncStyle,
    accentColor,
    images,
    usedInProjects,
    createdAt,
    updatedAt,
  ];
}
