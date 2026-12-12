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
  concept: '',
  visualStyle: '3D Stop-Motion Felt Storybook',
  targetAge: 'Toddlers 2–5 yrs',
  castCharacterIds: const [],
  deliverables: const Deliverables(),
  approvedForGeneration: false,
  sceneCount: 2,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

Scene _scene({
  String id = 'scene_1',
  int index = 0,
  String? draftFrameUrl,
  bool approved = false,
}) => Scene(
  id: id,
  projectId: 'proj_abc123',
  ownerId: 'uid-1',
  index: index,
  title: 'Scene ${index + 1}',
  startSec: index * 8,
  endSec: index * 8 + 8,
  durationSec: 8,
  lyrics: 'la',
  sectionType: 'Verse',
  characterIds: const ['char_luna'],
  lipSyncIntensity: 'full_singing',
  visualPrompt: 'A cozy scene.',
  cameraMotion: 'push in',
  isRecommendedShort: false,
  shortReason: '',
  includeInShort: false,
  draftFrameUrl: draftFrameUrl,
  sceneApproved: approved,
);

ProviderContainer _container({
  required FakeSceneRepository scenes,
  required FakeFrameGenerationRepository frames,
}) {
  return ProviderContainer(
    overrides: [
      authStateProvider.overrideWith((ref) => Stream.value(tUser)),
      sceneRepositoryProvider.overrideWithValue(scenes),
      frameGenerationRepositoryProvider.overrideWithValue(frames),
    ],
  );
}

void main() {
  test('generateFrame (draft) persists the draft url + ready status', () async {
    final scenes = FakeSceneRepository();
    final frames = FakeFrameGenerationRepository();
    final container = _container(scenes: scenes, frames: frames);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    final result = await container
        .read(projectStudioControllerProvider.notifier)
        .generateFrame(scene: _scene(), project: _project(), tier: 'draft');

    expect(result.isOk, isTrue);
    expect(frames.tiers.single, 'draft');
    final saved = scenes.updated.single;
    expect(saved.draftFrameUrl, 'https://fake.store/scene_1_draft.png');
    expect(saved.draftFrameStatus, 'ready');
    expect(frames.lastUseCurrentFrameAsBase, isFalse);
  });

  test('generateFrame (final) persists final url + size', () async {
    final scenes = FakeSceneRepository();
    final frames = FakeFrameGenerationRepository();
    final container = _container(scenes: scenes, frames: frames);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    await container
        .read(projectStudioControllerProvider.notifier)
        .generateFrame(scene: _scene(), project: _project(), tier: 'final');

    final saved = scenes.updated.single;
    expect(saved.finalFrameUrl, 'https://fake.store/scene_1_final.png');
    expect(saved.finalFrameStatus, 'ready');
    expect(saved.finalFrameSize, '2K');
  });

  test('reprompt uses the current draft as base and bumps history', () async {
    final scenes = FakeSceneRepository();
    final frames = FakeFrameGenerationRepository();
    final container = _container(scenes: scenes, frames: frames);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    await container
        .read(projectStudioControllerProvider.notifier)
        .generateFrame(
          scene: _scene(draftFrameUrl: 'https://fake.store/old.png'),
          project: _project(),
          tier: 'draft',
          repromptInstruction: 'warmer light',
        );

    expect(frames.lastUseCurrentFrameAsBase, isTrue);
    expect(frames.lastRepromptInstruction, 'warmer light');
    expect(scenes.updated.single.repromptHistoryCount, 1);
  });

  test('previous scene is forwarded for continuity', () async {
    final scenes = FakeSceneRepository();
    final frames = FakeFrameGenerationRepository();
    final container = _container(scenes: scenes, frames: frames);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    await container
        .read(projectStudioControllerProvider.notifier)
        .generateFrame(
          scene: _scene(id: 'scene_2', index: 1),
          project: _project(),
          tier: 'draft',
          previousScene: _scene(),
        );

    expect(frames.lastPreviousScene?.id, 'scene_1');
  });

  test('world bible from project memory is forwarded', () async {
    final scenes = FakeSceneRepository();
    final frames = FakeFrameGenerationRepository();
    final container = _container(scenes: scenes, frames: frames);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    final withMemory = _project().copyWith(
      agentMemory: const ProjectMemory(
        worldBible: 'A moonlit felt nursery.',
        characterContinuity: '',
        storyArcSummary: '',
      ),
    );
    await container
        .read(projectStudioControllerProvider.notifier)
        .generateFrame(scene: _scene(), project: withMemory, tier: 'draft');

    expect(frames.lastWorldBible, 'A moonlit felt nursery.');
  });

  test('a provider failure writes no scene', () async {
    final scenes = FakeSceneRepository();
    final frames = FakeFrameGenerationRepository(
      result: const Result.err(ServerFailure('model down')),
    );
    final container = _container(scenes: scenes, frames: frames);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    final result = await container
        .read(projectStudioControllerProvider.notifier)
        .generateFrame(scene: _scene(), project: _project(), tier: 'draft');

    expect(result.isErr, isTrue);
    expect(scenes.updated, isEmpty);
  });

  test('toggleSceneApproval flips the approval flag', () async {
    final scenes = FakeSceneRepository();
    final frames = FakeFrameGenerationRepository();
    final container = _container(scenes: scenes, frames: frames);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    await container
        .read(projectStudioControllerProvider.notifier)
        .toggleSceneApproval(_scene(approved: false));

    expect(scenes.updated.single.sceneApproved, isTrue);
  });
}
