import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import 'scene_dto.dart';

/// Firestore implementation of [SceneRepository] over
/// `/projects/{id}/scenes`. Ownership + validation are enforced by
/// firestore.rules `isValidScene`. Scenes are sorted by `index` in memory.
class FirestoreSceneRepository implements SceneRepository {
  FirestoreSceneRepository(this._db);

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> _col(String projectId) =>
      _db.collection('projects').doc(projectId).collection('scenes');

  List<Scene> _mapDocs(
    Iterable<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    final list = docs
        .map((d) => SceneDto.fromFirestore(d.id, d.data()))
        .toList();
    list.sort((a, b) => a.index.compareTo(b.index));
    return list;
  }

  @override
  Stream<List<Scene>> watchScenes(String projectId, String ownerId) {
    // firestore.rules `list` checks `resource.data.ownerId`, so the query must
    // constrain ownerId or Firestore rejects it (permission-denied).
    return _col(projectId)
        .where('ownerId', isEqualTo: ownerId)
        .snapshots()
        .map((qs) => _mapDocs(qs.docs));
  }

  @override
  Future<Result<void>> replaceScenes(
    String projectId,
    String ownerId,
    List<Scene> scenes,
  ) async {
    try {
      final col = _col(projectId);
      final existing = await col.where('ownerId', isEqualTo: ownerId).get();
      final batch = _db.batch();
      for (final doc in existing.docs) {
        batch.delete(doc.reference);
      }
      for (final scene in scenes) {
        batch.set(
          col.doc(scene.id),
          SceneDto.toCreateMap(scene, ownerId, projectId),
        );
      }
      await batch.commit();
      return const Result.ok(null);
    } on FirebaseException catch (e) {
      return Result.err(_map(e));
    }
  }

  @override
  Future<Result<Scene>> updateScene(Scene scene) async {
    try {
      final ref = _col(scene.projectId).doc(scene.id);
      await ref.update(SceneDto.toUpdateMap(scene));
      final saved = await ref.get();
      return Result.ok(
        SceneDto.fromFirestore(saved.id, saved.data() ?? const {}),
      );
    } on FirebaseException catch (e) {
      return Result.err(_map(e));
    }
  }

  Failure _map(FirebaseException e) {
    if (e.code == 'permission-denied') {
      return PermissionFailure(
        'You do not have access to these scenes.',
        code: e.code,
        cause: e,
      );
    }
    return ServerFailure(
      e.message ?? 'Scene store error.',
      code: e.code,
      cause: e,
    );
  }
}
