import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

/// Firestore implementation of [VoiceoverRepository] over
/// `/projects/{id}/voiceovers/{sceneId}`. firestore.rules let the owner write
/// ONLY `script` there; url / status / duration / text are server-written, so
/// this class can neither forge nor overwrite generated audio.
class FirestoreVoiceoverRepository implements VoiceoverRepository {
  FirestoreVoiceoverRepository(this._db);

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> _col(String projectId) =>
      _db.collection('projects').doc(projectId).collection('voiceovers');

  static SceneVoiceover fromData(String sceneId, Map<String, dynamic> d) {
    final updated = d['updatedAt'];
    return SceneVoiceover(
      sceneId: sceneId,
      script: d['script'] as String? ?? '',
      url: d['url'] as String?,
      status: d['status'] as String? ?? 'idle',
      durationSec: (d['durationSec'] as num?)?.toDouble(),
      text: d['text'] as String? ?? '',
      errorMessage: d['errorMessage'] as String?,
      updatedAt: updated is Timestamp ? updated.toDate() : null,
    );
  }

  @override
  Stream<List<SceneVoiceover>> watchVoiceovers(
    String projectId,
    String ownerId,
  ) {
    // The `list` rule checks resource.data.ownerId, so constrain the query.
    return _col(projectId)
        .where('ownerId', isEqualTo: ownerId)
        .snapshots()
        .map((qs) => [for (final d in qs.docs) fromData(d.id, d.data())]);
  }

  @override
  Future<Result<void>> saveScript(
    String projectId,
    String ownerId,
    String sceneId,
    String script,
  ) async {
    try {
      // One path for create + edit: merging keeps the server's audio fields and
      // changes only `script` (+ updatedAt), which is all the rules allow.
      await _col(projectId).doc(sceneId).set({
        'ownerId': ownerId,
        'projectId': projectId,
        'sceneId': sceneId,
        'script': script,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      return const Result.ok(null);
    } on FirebaseException catch (e) {
      return Result.err(_map(e));
    }
  }

  @override
  Future<Result<void>> deleteVoiceover(String projectId, String sceneId) async {
    try {
      await _col(projectId).doc(sceneId).delete();
      return const Result.ok(null);
    } on FirebaseException catch (e) {
      return Result.err(_map(e));
    }
  }

  @override
  Future<Result<void>> deleteAll(String projectId, String ownerId) async {
    try {
      final snap = await _col(
        projectId,
      ).where('ownerId', isEqualTo: ownerId).get();
      if (snap.docs.isEmpty) return const Result.ok(null);
      final batch = _db.batch();
      for (final d in snap.docs) {
        batch.delete(d.reference);
      }
      await batch.commit();
      return const Result.ok(null);
    } on FirebaseException catch (e) {
      return Result.err(_map(e));
    }
  }

  Failure _map(FirebaseException e) {
    if (e.code == 'permission-denied') {
      return const PermissionFailure(
        'You do not have access to this voice-over.',
      );
    }
    return ServerFailure(e.message ?? 'Could not save the voice-over.');
  }
}
