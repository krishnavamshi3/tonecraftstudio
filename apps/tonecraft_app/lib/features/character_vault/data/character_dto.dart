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
      name: data['name'] as String? ?? '',
      role: CharacterRole.fromWire(data['role'] as String?),
      source: CharacterSource.fromWire(data['source'] as String?),
      styleDna: data['styleDna'] as String? ?? '',
      lipSyncStyle: data['lipSyncStyle'] as String? ?? '',
      accentColor: data['accentColor'] as String? ?? '#2563EB',
      referenceImages:
          (data['referenceImages'] as List?)?.whereType<String>().toList(
            growable: false,
          ) ??
          const [],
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
      'name': c.name,
      'role': c.role.wire,
      'source': c.source.wire,
      'styleDna': c.styleDna,
      'lipSyncStyle': c.lipSyncStyle,
      'accentColor': c.accentColor,
      'referenceImages': c.referenceImages,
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
      'role': c.role.wire,
      'styleDna': c.styleDna,
      'lipSyncStyle': c.lipSyncStyle,
      'accentColor': c.accentColor,
      'referenceImages': c.referenceImages,
      'usedInProjects': c.usedInProjects,
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  static DateTime _ts(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return DateTime.fromMillisecondsSinceEpoch(0);
  }
}
