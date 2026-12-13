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
    List<Scene> scenes, {
    bool includeMedia = true,
  }) async {
    try {
      final col = _col(projectId);
      final existing = await col.where('ownerId', isEqualTo: ownerId).get();
      final batch = _db.batch();
      // Writing a scene over an id that exists is judged by the rules as an
      // UPDATE (even after a delete in the same batch), and an update may not
      // change `createdAt` — so a delete + re-create of the same id is denied.
      // Update the scenes that already exist in place, create the new ones and
      // delete the leftovers; still one atomic commit.
      final existingIds = {for (final d in existing.docs) d.id};
      final keepIds = {for (final s in scenes) s.id};
      for (final doc in existing.docs) {
        if (!keepIds.contains(doc.id)) batch.delete(doc.reference);
      }
      for (final scene in scenes) {
        final ref = col.doc(scene.id);
        if (existingIds.contains(scene.id)) {
          // A rebuild is a deliberate user action: the rebuilt scene replaces
          // the old one, frames and clips included.
          batch.update(
            ref,
            SceneDto.toUpdateMap(scene, includeMedia: includeMedia),
          );
        } else {
          batch.set(ref, SceneDto.toCreateMap(scene, ownerId, projectId));
        }
      }
      await batch.commit();
      return const Result.ok(null);
    } on FirebaseException catch (e) {
      return Result.err(_map(e));
    }
  }

  @override
  Future<Result<Scene>> updateScene(
    Scene scene, {
    bool includeMedia = false,
  }) async {
    try {
      final ref = _col(scene.projectId).doc(scene.id);
      await ref.update(SceneDto.toUpdateMap(scene, includeMedia: includeMedia));
      final saved = await ref.get();
      return Result.ok(
        SceneDto.fromFirestore(saved.id, saved.data() ?? const {}),
      );
    } on FirebaseException catch (e) {
      return Result.err(_map(e));
    }
  }

  @override
  Future<Result<Scene?>> getScene(String projectId, String sceneId) async {
    try {
      final snap = await _col(projectId).doc(sceneId).get();
      if (!snap.exists) return const Result.ok(null);
      return Result.ok(
        SceneDto.fromFirestore(snap.id, snap.data() ?? const {}),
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
