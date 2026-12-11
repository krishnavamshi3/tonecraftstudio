import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import 'project_dto.dart';

/// Firestore implementation of [ProjectRepository]. CRUD runs client-side;
/// ownership + validation are enforced by firestore.rules `isValidProject`.
/// Results are sorted newest-first in memory to avoid a composite index.
class FirestoreProjectRepository implements ProjectRepository {
  FirestoreProjectRepository(this._db);

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _col =>
      _db.collection('projects');

  List<Project> _mapDocs(
    Iterable<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    final list = docs
        .map((d) => ProjectDto.fromFirestore(d.id, d.data()))
        .toList();
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  @override
  Stream<List<Project>> watchProjects(String ownerId) {
    return _col
        .where('ownerId', isEqualTo: ownerId)
        .snapshots()
        .map((qs) => _mapDocs(qs.docs));
  }

  @override
  Future<Result<List<Project>>> listProjects(String ownerId) async {
    try {
      final qs = await _col.where('ownerId', isEqualTo: ownerId).get();
      return Result.ok(_mapDocs(qs.docs));
    } on FirebaseException catch (e) {
      return Result.err(_map(e));
    }
  }

  @override
  Future<Result<Project>> getProject(String id) async {
    try {
      final snap = await _col.doc(id).get();
      final data = snap.data();
      if (data == null) {
        return Result.err(const NotFoundFailure('Project not found.'));
      }
      return Result.ok(ProjectDto.fromFirestore(snap.id, data));
    } on FirebaseException catch (e) {
      return Result.err(_map(e));
    }
  }

  @override
  Future<Result<Project>> createProject(Project project) async {
    try {
      await _col
          .doc(project.id)
          .set(ProjectDto.toCreateMap(project, project.ownerId));
      final saved = await _col.doc(project.id).get();
      return Result.ok(
        ProjectDto.fromFirestore(saved.id, saved.data() ?? const {}),
      );
    } on FirebaseException catch (e) {
      return Result.err(_map(e));
    }
  }

  @override
  Future<Result<Project>> updateProject(Project project) async {
    try {
      await _col.doc(project.id).update(ProjectDto.toUpdateMap(project));
      final saved = await _col.doc(project.id).get();
      return Result.ok(
        ProjectDto.fromFirestore(saved.id, saved.data() ?? const {}),
      );
    } on FirebaseException catch (e) {
      return Result.err(_map(e));
    }
  }

  @override
  Future<Result<void>> deleteProject(String id) async {
    try {
      await _col.doc(id).delete();
      return const Result.ok(null);
    } on FirebaseException catch (e) {
      return Result.err(_map(e));
    }
  }

  Failure _map(FirebaseException e) {
    if (e.code == 'permission-denied') {
      return PermissionFailure(
        'You do not have access to this project.',
        code: e.code,
        cause: e,
      );
    }
    return ServerFailure(
      e.message ?? 'Project store error.',
      code: e.code,
      cause: e,
    );
  }
}
