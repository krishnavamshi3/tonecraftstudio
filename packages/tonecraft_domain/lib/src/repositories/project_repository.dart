import 'package:tonecraft_core/tonecraft_core.dart';

import '../entities/project.dart';

/// Port for projects. CRUD runs client-side against Firestore (ownership +
/// shape enforced by firestore.rules `isValidProject`). AI pipeline steps
/// (transcription, script/song/voiceover generation) go through the Studio API
/// via separate ports. The domain never sees Firestore types.
abstract interface class ProjectRepository {
  /// Live stream of the owner's projects, newest first.
  Stream<List<Project>> watchProjects(String ownerId);

  Future<Result<List<Project>>> listProjects(String ownerId);

  Future<Result<Project>> getProject(String id);

  Future<Result<Project>> createProject(Project project);

  Future<Result<Project>> updateProject(Project project);

  Future<Result<void>> deleteProject(String id);
}
