import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

/// Firestore implementation of [MusicRepository] over
/// `/projects/{id}/music/track`. firestore.rules let the owner write ONLY
/// `prompt` there; url / status / duration / text are server-written, so this
/// class can neither forge nor overwrite generated audio.
class FirestoreMusicRepository implements MusicRepository {
  FirestoreMusicRepository(this._db);

  final FirebaseFirestore _db;

  DocumentReference<Map<String, dynamic>> _doc(String projectId) => _db
      .collection('projects')
      .doc(projectId)
      .collection('music')
      .doc('track');

  static ProjectMusic fromData(Map<String, dynamic> d) {
    final updated = d['updatedAt'];
    return ProjectMusic(
      prompt: d['prompt'] as String? ?? '',
      url: d['url'] as String?,
      status: d['status'] as String? ?? 'idle',
      durationSec: (d['durationSec'] as num?)?.toDouble(),
      text: d['text'] as String? ?? '',
      errorMessage: d['errorMessage'] as String?,
      updatedAt: updated is Timestamp ? updated.toDate() : null,
    );
  }

  @override
  Stream<ProjectMusic?> watchMusic(String projectId, String ownerId) {
    // The `list` rule checks resource.data.ownerId, so watch it as a constrained
    // query rather than a bare document read.
    return _db
        .collection('projects')
        .doc(projectId)
        .collection('music')
        .where('ownerId', isEqualTo: ownerId)
        .snapshots()
        .map((qs) => qs.docs.isEmpty ? null : fromData(qs.docs.first.data()));
  }

  @override
  Future<Result<void>> savePrompt(
    String projectId,
    String ownerId,
    String prompt,
  ) async {
    try {
      // One path for create + edit: merging keeps the server's audio fields and
      // changes only `prompt` (+ updatedAt), which is all the rules allow.
      await _doc(projectId).set({
        'ownerId': ownerId,
        'projectId': projectId,
        'prompt': prompt,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      return const Result.ok(null);
    } on FirebaseException catch (e) {
      return Result.err(_map(e));
    }
  }

  @override
  Future<Result<void>> deleteMusic(String projectId) async {
    try {
      await _doc(projectId).delete();
      return const Result.ok(null);
    } on FirebaseException catch (e) {
      return Result.err(_map(e));
    }
  }

  Failure _map(FirebaseException e) {
    if (e.code == 'permission-denied') {
      return const PermissionFailure('You do not have access to this music.');
    }
    return ServerFailure(e.message ?? 'Could not save the music.');
  }
}
