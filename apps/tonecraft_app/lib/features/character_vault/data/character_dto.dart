import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

/// Maps a Firestore `/characters/{id}` document to/from the domain [Character].
/// Keys and validation mirror firestore.rules `isValidCharacter`.
class CharacterDto {
  const CharacterDto._();

  static Character fromFirestore(String id, Map<String, dynamic> data) {
    return Character(
      id: id,
      ownerId: data['ownerId'] as String? ?? '',
      projectId: data['projectId'] as String?,
      parentCharacterId: data['parentCharacterId'] as String?,
      memberCharacterIds:
          (data['memberCharacterIds'] as List?)?.whereType<String>().toList() ??
          const [],
      name: data['name'] as String? ?? '',
      tag: data['tag'] as String? ?? '',
      source: CharacterSource.fromWire(data['source'] as String?),
      styleDna: data['styleDna'] as String? ?? '',
      lipSyncStyle: data['lipSyncStyle'] as String? ?? '',
      accentColor: data['accentColor'] as String? ?? '#2563EB',
      images: _imagesFromData(data),
      usedInProjects: (data['usedInProjects'] as num?)?.toInt() ?? 0,
      createdAt: _ts(data['createdAt']),
      updatedAt: _ts(data['updatedAt']),
    );
  }

  /// Full document for create. Owner + server timestamps satisfy the rules
  /// (`ownerId == auth.uid`, `createdAt == request.time`).
  static Map<String, dynamic> toCreateMap(Character c, String ownerUid) {
    return {
      'id': c.id,
      'ownerId': ownerUid,
      'projectId': c.projectId,
      if (c.parentCharacterId != null) 'parentCharacterId': c.parentCharacterId,
      if (c.memberCharacterIds.isNotEmpty)
        'memberCharacterIds': c.memberCharacterIds,
      'name': c.name,
      'tag': c.handle,
      'source': c.source.wire,
      'styleDna': c.styleDna,
      'lipSyncStyle': c.lipSyncStyle,
      'accentColor': c.accentColor,
      ..._imagesToMap(c.images),
      'usedInProjects': c.usedInProjects,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  /// Only the fields the rules allow to change on update (plus `updatedAt`).
  static Map<String, dynamic> toUpdateMap(Character c) {
    return {
      'projectId': c.projectId,
      'name': c.name,
      'tag': c.handle,
      // Role moved to the project (`castRoles`); drop it from legacy documents.
      'role': FieldValue.delete(),
      'styleDna': c.styleDna,
      'lipSyncStyle': c.lipSyncStyle,
      'accentColor': c.accentColor,
      ..._imagesToMap(c.images),
      'usedInProjects': c.usedInProjects,
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  /// `referenceImages` holds the URLs (main first) and `referenceImageViews`
  /// the parallel view tags. Legacy docs have no views: first image is main.
  static List<CharacterImage> _imagesFromData(Map<String, dynamic> data) {
    final urls =
        (data['referenceImages'] as List?)?.whereType<String>().toList() ??
        const <String>[];
    final views =
        (data['referenceImageViews'] as List?)?.whereType<String>().toList() ??
        const <String>[];
    return [
      for (var i = 0; i < urls.length; i++)
        CharacterImage(
          url: urls[i],
          view: i < views.length
              ? CharacterImageView.fromWire(views[i])
              : (i == 0 ? CharacterImageView.main : CharacterImageView.front),
        ),
    ];
  }

  static Map<String, dynamic> _imagesToMap(List<CharacterImage> images) {
    // Main image first so consumers that only read `referenceImages[0]` get it.
    final ordered = [
      ...images.where((i) => i.view == CharacterImageView.main),
      ...images.where((i) => i.view != CharacterImageView.main),
    ];
    return {
      'referenceImages': [for (final i in ordered) i.url],
      'referenceImageViews': [for (final i in ordered) i.view.wire],
    };
  }

  static DateTime _ts(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return DateTime.fromMillisecondsSinceEpoch(0);
  }
}
