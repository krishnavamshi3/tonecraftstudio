import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';
import 'package:tonecraft_app/features/auth/presentation/auth_providers.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_providers.dart';

import '../../support/fakes.dart';

Project _project() => Project(
  id: 'proj_abc123',
  ownerId: 'uid-1',
  title: 'Twinkle',
  concept: 'A sleepy star',
  visualStyle: '3D Stop-Motion Felt Storybook',
  targetAge: 'Toddlers 2–5 yrs',
  castCharacterIds: const [],
  deliverables: const Deliverables(),
  approvedForGeneration: false,
  sceneCount: 2,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

ProviderContainer _container({
  required FakeProjectRepository repo,
  required FakeSceneRepository scenes,
  required FakeSceneDirectionRepository director,
}) {
  return ProviderContainer(
    overrides: [
      authStateProvider.overrideWith((ref) => Stream.value(tUser)),
      projectRepositoryProvider.overrideWithValue(repo),
      sceneRepositoryProvider.overrideWithValue(scenes),
      sceneDirectionRepositoryProvider.overrideWithValue(director),
    ],
  );
}

void main() {
  test('directScenes (all) persists patched scenes + bumped memory', () async {
    final repo = FakeProjectRepository();
    final scenes = FakeSceneRepository();
    final director = FakeSceneDirectionRepository();
    final container = _container(
      repo: repo,
      scenes: scenes,
      director: director,
    );
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    final current = [
      fakeScene(id: 'scene_1', index: 0),
      fakeScene(id: 'scene_2', index: 1),
    ];
    final result = await container
        .read(projectStudioControllerProvider.notifier)
        .directScenes(
          project: _project(),
          scenes: current,
          scope: 'all',
          customInstruction: 'cosier please',
        );

    expect(result.isOk, isTrue);
    expect(director.lastScope, 'all');
    expect(director.lastSceneCount, 2); // current timeline forwarded
    expect(director.lastCustomInstruction, 'cosier please');
    // The returned (patched) scenes are stamped + persisted.
    final saved = scenes.replaced.single;
    expect(saved, hasLength(2));
    expect(saved.every((s) => s.ownerId == 'uid-1'), isTrue);
    expect(saved[1].title, 'Directed Chorus');
    // The version-bumped memory is synced onto the project.
    expect(repo.updated.single.agentMemory?.version, 2);
  });

  test('directScenes (single) forwards the target scene id', () async {
    final scenes = FakeSceneRepository();
    final director = FakeSceneDirectionRepository();
    final container = _container(
      repo: FakeProjectRepository(),
      scenes: scenes,
      director: director,
    );
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    await container
        .read(projectStudioControllerProvider.notifier)
        .directScenes(
          project: _project(),
          scenes: [fakeScene(id: 'scene_1', index: 0)],
          scope: 'single',
          targetSceneId: 'scene_1',
        );

    expect(director.lastScope, 'single');
    expect(director.lastTargetSceneId, 'scene_1');
  });

  test('directScenes with no scenes is a validation error', () async {
    final scenes = FakeSceneRepository();
    final director = FakeSceneDirectionRepository();
    final container = _container(
      repo: FakeProjectRepository(),
      scenes: scenes,
      director: director,
    );
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    final result = await container
        .read(projectStudioControllerProvider.notifier)
        .directScenes(project: _project(), scenes: const []);

    expect(result.isErr, isTrue);
    expect(scenes.replaced, isEmpty);
    expect(director.lastScope, isNull); // never called the Function
  });

  test('directScenes surfaces a director failure, writes nothing', () async {
    final scenes = FakeSceneRepository();
    final director = FakeSceneDirectionRepository(
      result: const Result.err(ServerFailure('director down')),
    );
    final repo = FakeProjectRepository();
    final container = _container(
      repo: repo,
      scenes: scenes,
      director: director,
    );
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    final result = await container
        .read(projectStudioControllerProvider.notifier)
        .directScenes(
          project: _project(),
          scenes: [fakeScene(id: 'scene_1', index: 0)],
        );

    expect(result.isErr, isTrue);
    expect(scenes.replaced, isEmpty);
    expect(repo.updated, isEmpty);
  });
}
