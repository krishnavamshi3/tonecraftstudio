import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

/// Maps a Firestore `/locations/{id}` document to/from the domain [Location].
/// Keys mirror firestore.rules `isValidLocation`.
class LocationDto {
  const LocationDto._();

  static Location fromFirestore(String id, Map<String, dynamic> data) {
    final name = data['name'] as String? ?? '';
    return Location(
      id: id,
      ownerId: data['ownerId'] as String? ?? '',
      projectId: data['projectId'] as String?,
      name: name,
      tag: data['tag'] as String? ?? Tag.make(name),
      description: data['description'] as String? ?? '',
      referenceImages:
          (data['referenceImages'] as List?)?.whereType<String>().toList() ??
          const [],
      createdAt: _ts(data['createdAt']),
      updatedAt: _ts(data['updatedAt']),
    );
  }

  static Map<String, dynamic> toCreateMap(Location l, String ownerUid) => {
    'id': l.id,
    'ownerId': ownerUid,
    'projectId': l.projectId,
    'name': l.name,
    'tag': l.tag,
    'description': l.description,
    'referenceImages': l.referenceImages,
    'createdAt': FieldValue.serverTimestamp(),
    'updatedAt': FieldValue.serverTimestamp(),
  };

  static Map<String, dynamic> toUpdateMap(Location l) => {
    'projectId': l.projectId,
    'name': l.name,
    'tag': l.tag,
    'description': l.description,
    'referenceImages': l.referenceImages,
    'updatedAt': FieldValue.serverTimestamp(),
  };

  static DateTime _ts(Object? v) => v is Timestamp
      ? v.toDate()
      : v is DateTime
      ? v
      : DateTime.fromMillisecondsSinceEpoch(0);
}
