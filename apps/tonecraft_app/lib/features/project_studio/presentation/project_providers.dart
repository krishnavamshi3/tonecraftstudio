import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../auth/presentation/auth_providers.dart';
import '../data/firestore_project_repository.dart';

const _kDefaultVisualStyle = '3D Stop-Motion Felt Storybook';
const _kDefaultTargetAge = 'Toddlers 2–5 yrs';

final projectRepositoryProvider = Provider<ProjectRepository>((ref) {
  return FirestoreProjectRepository(FirebaseFirestore.instance);
});

/// Live list of the signed-in owner's projects, newest first.
final projectsStreamProvider =
    StreamProvider.autoDispose<List<Project>>((ref) {
  final uid = ref.watch(authStateProvider).valueOrNull?.uid;
  if (uid == null) return Stream.value(const []);
  return ref.watch(projectRepositoryProvider).watchProjects(uid);
});

/// A single project by id (one-shot).
final projectProvider =
    FutureProvider.autoDispose.family<Project, String>((ref, id) async {
  final result = await ref.watch(projectRepositoryProvider).getProject(id);
  return switch (result) {
    Ok<Project>(:final value) => value,
    Err<Project>(:final failure) => throw failure,
  };
});

/// Generate a URL-safe project id (matches firestore.rules `isValidId`).
String newProjectId() {
  final rand = Random.secure();
  final hex = List.generate(
    5,
    (_) => rand.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
  return 'proj_$hex';
}

/// Create / update / delete actions for the Project Studio.
class ProjectStudioController extends AutoDisposeAsyncNotifier<void> {
  @override
  FutureOr<void> build() {}

  ProjectRepository get _repo => ref.read(projectRepositoryProvider);

  /// Create a new project from the minimum a creator supplies; the rest falls
  /// back to studio defaults (matching the legacy POST /api/projects shape).
  Future<Result<Project>> create({
    required String title,
    String concept = '',
    String? visualStyle,
    String? targetAge,
    EntryMethod? entryMethod,
    ProductionFlow? productionFlow,
  }) async {
    final uid = ref.read(authStateProvider).valueOrNull?.uid;
    if (uid == null) {
      return const Result.err(AuthFailure('You must be signed in.'));
    }
    final now = DateTime.now();
    final project = Project(
      id: newProjectId(),
      ownerId: uid,
      title: title.trim().isEmpty ? 'Untitled Nursery Rhyme' : title.trim(),
      concept: concept.trim(),
      visualStyle: (visualStyle ?? _kDefaultVisualStyle).trim(),
      targetAge: (targetAge ?? _kDefaultTargetAge).trim(),
      entryMethod: entryMethod,
      productionFlow: productionFlow,
      castCharacterIds: const [],
      deliverables: const Deliverables(),
      approvedForGeneration: false,
      sceneCount: 0,
      createdAt: now,
      updatedAt: now,
    );
    return _withState(() => _repo.createProject(project));
  }

  Future<Result<Project>> save(Project project) {
    return _withState(() => _repo.updateProject(project));
  }

  Future<Result<void>> delete(String id) {
    return _withState(() => _repo.deleteProject(id));
  }

  Future<Result<T>> _withState<T>(Future<Result<T>> Function() action) async {
    state = const AsyncLoading();
    final result = await action();
    state = result.fold(
      (f) => AsyncError(f, StackTrace.current),
      (_) => const AsyncData(null),
    );
    return result;
  }
}

final projectStudioControllerProvider =
    AutoDisposeAsyncNotifierProvider<ProjectStudioController, void>(
        ProjectStudioController.new);
