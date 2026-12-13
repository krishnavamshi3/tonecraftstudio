import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';
import 'package:tonecraft_app/features/auth/presentation/auth_providers.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_providers.dart';

import '../../support/fakes.dart';

Project _project({AudioAsset? audio}) => Project(
  id: 'proj_abc123',
  ownerId: 'uid-1',
  title: 'Twinkle',
  concept: 'A sleepy star',
  visualStyle: '3D Stop-Motion Felt Storybook',
  targetAge: 'Toddlers 2–5 yrs',
  castCharacterIds: const [],
  deliverables: const Deliverables(),
  approvedForGeneration: false,
  sceneCount: 0,
  audio:
      audio ??
      const AudioAsset(
        id: 'audio_1',
        filename: 'twinkle.mp3',
        originalName: 'twinkle.mp3',
        url: 'https://fake.store/twinkle.mp3',
        durationSec: 32,
        mimeType: 'audio/mpeg',
      ),
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

ProviderContainer _container({
  required FakeProjectRepository repo,
  required FakeSceneRepository scenes,
  required FakeSceneRecommendationRepository rec,
}) {
  return ProviderContainer(
    overrides: [
      authStateProvider.overrideWith((ref) => Stream.value(tUser)),
      projectRepositoryProvider.overrideWithValue(repo),
      sceneRepositoryProvider.overrideWithValue(scenes),
      voiceoverRepositoryProvider.overrideWithValue(FakeVoiceoverRepository()),
      sceneRecommendationRepositoryProvider.overrideWithValue(rec),
    ],
  );
}

void main() {
  test(
    'recommendScenes persists the timeline with owner + project id',
    () async {
      final repo = FakeProjectRepository();
      final scenes = FakeSceneRepository();
      final rec = FakeSceneRecommendationRepository();
      final container = _container(repo: repo, scenes: scenes, rec: rec);
      addTearDown(container.dispose);
      await container.read(authStateProvider.future);

      final result = await container
          .read(projectStudioControllerProvider.notifier)
          .recommendScenes(_project());

      expect(result.isOk, isTrue);
      // Scenes are stamped with the signed-in owner + project id before saving.
      final saved = scenes.replaced.single;
      expect(saved, hasLength(2));
      expect(saved.every((s) => s.ownerId == 'uid-1'), isTrue);
      expect(saved.every((s) => s.projectId == 'proj_abc123'), isTrue);
      // sceneCount + the director's memory are synced onto the project.
      expect(repo.updated.single.sceneCount, 2);
      expect(
        repo.updated.single.agentMemory?.worldBible,
        'A felt storybook world.',
      );
    },
  );

  test('recommendScenes forwards the production flow', () async {
    final scenes = FakeSceneRepository();
    final rec = FakeSceneRecommendationRepository();
    final container = _container(
      repo: FakeProjectRepository(),
      scenes: scenes,
      rec: rec,
    );
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    await container
        .read(projectStudioControllerProvider.notifier)
        .recommendScenes(
          _project().copyWith(productionFlow: ProductionFlow.storyVoiceover),
        );

    expect(rec.lastProductionFlow, ProductionFlow.storyVoiceover.wire);
  });

  test('recommendScenes without audio is a validation error', () async {
    final scenes = FakeSceneRepository();
    final rec = FakeSceneRecommendationRepository();
    final container = _container(
      repo: FakeProjectRepository(),
      scenes: scenes,
      rec: rec,
    );
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    final noAudio = Project(
      id: 'proj_x',
      ownerId: 'uid-1',
      title: 'X',
      concept: '',
      visualStyle: 's',
      targetAge: 'a',
      castCharacterIds: const [],
      deliverables: const Deliverables(),
      approvedForGeneration: false,
      sceneCount: 0,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

    final result = await container
        .read(projectStudioControllerProvider.notifier)
        .recommendScenes(noAudio);

    expect(result.isErr, isTrue);
    expect(scenes.replaced, isEmpty);
  });

  test('recommendScenes surfaces a director failure, writes nothing', () async {
    final scenes = FakeSceneRepository();
    final rec = FakeSceneRecommendationRepository(
      result: const Result.err(ServerFailure('director down')),
    );
    final repo = FakeProjectRepository();
    final container = _container(repo: repo, scenes: scenes, rec: rec);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    final result = await container
        .read(projectStudioControllerProvider.notifier)
        .recommendScenes(_project());

    expect(result.isErr, isTrue);
    expect(scenes.replaced, isEmpty);
    expect(repo.updated, isEmpty);
  });

  test('recommendScenes surfaces a persistence failure', () async {
    final scenes = FakeSceneRepository()
      ..replaceResult = const Result.err(PermissionFailure('denied'));
    final repo = FakeProjectRepository();
    final rec = FakeSceneRecommendationRepository();
    final container = _container(repo: repo, scenes: scenes, rec: rec);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    final result = await container
        .read(projectStudioControllerProvider.notifier)
        .recommendScenes(_project());

    expect(result.isErr, isTrue);
    // Timeline write failed, so sceneCount is not bumped.
    expect(repo.updated, isEmpty);
  });
}
