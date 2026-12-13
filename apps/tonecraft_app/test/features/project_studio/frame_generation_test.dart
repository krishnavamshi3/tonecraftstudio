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
  List<String> ids = const ['char_luna'],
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
  characterIds: ids,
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
  batchTests();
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

Character _luna({bool withImage = true}) => Character(
  id: 'char_luna',
  ownerId: 'uid-1',
  name: 'Luna',
  source: CharacterSource.uploaded,
  styleDna: 'owl',
  lipSyncStyle: '',
  accentColor: '#2563EB',
  images: withImage
      ? const [
          CharacterImage(
            url: 'https://img/luna.png',
            view: CharacterImageView.main,
          ),
        ]
      : const [],
  usedInProjects: 0,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void batchTests() {
  group('character consistency + batch actions', () {
    test('a character without an image blocks frame generation', () async {
      final scenes = FakeSceneRepository();
      final frames = FakeFrameGenerationRepository();
      final c = _container(scenes: scenes, frames: frames);
      addTearDown(c.dispose);
      await c.read(authStateProvider.future);

      final r = await c
          .read(projectStudioControllerProvider.notifier)
          .generateFrame(
            scene: _scene(),
            project: _project(),
            tier: 'draft',
            characters: [_luna(withImage: false)],
          );

      expect(r.isErr, isTrue);
      expect(
        r.fold((f) => f.message, (_) => ''),
        contains('add an image for Luna'),
      );
      expect(frames.tiers, isEmpty); // no credits spent
    });

    test(
      'sceneCastFor falls back to the project cast when a scene lists none',
      () {
        final p = _project().copyWith(castCharacterIds: ['char_luna']);
        final bare = _scene(ids: const []);
        expect(sceneCastFor(bare, p, [_luna()]).map((c) => c.id), [
          'char_luna',
        ]);
        expect(sceneCastFor(_scene(), p, [_luna()]).map((c) => c.id), [
          'char_luna',
        ]);
        expect(sceneCastFor(bare, _project(), [_luna()]), isEmpty);
      },
    );

    test(
      'draft all: skips scenes that already have a draft, in order',
      () async {
        final scenes = FakeSceneRepository();
        final frames = FakeFrameGenerationRepository();
        final c = _container(scenes: scenes, frames: frames);
        addTearDown(c.dispose);
        await c.read(authStateProvider.future);
        final list = [
          _scene(id: 'scene_1', index: 1),
          _scene(id: 'scene_2', index: 2, draftFrameUrl: 'https://x/old.png'),
          _scene(id: 'scene_3', index: 3),
        ];

        final r = await c
            .read(projectStudioControllerProvider.notifier)
            .generateDraftFrames(
              project: _project(),
              scenes: list,
              allCharacters: [_luna()],
            );

        final out = (r as Ok<BatchFrameOutcome>).value;
        expect((out.total, out.done, out.stoppedReason), (2, 2, null));
        expect(scenes.updated.map((s) => s.id), ['scene_1', 'scene_3']);
        // scene_3's previous scene is scene_2 (kept as stored).
        expect(frames.lastPreviousScene?.id, 'scene_2');
        expect(frames.lastCharacterCount, 1);
      },
    );

    test('final all generates only the missing final frames and reports the '
        'batch', () async {
      final scenes = FakeSceneRepository();
      final frames = FakeFrameGenerationRepository();
      final c = _container(scenes: scenes, frames: frames);
      addTearDown(c.dispose);
      await c.read(authStateProvider.future);

      final r = await c
          .read(projectStudioControllerProvider.notifier)
          .generateFinalFrames(
            project: _project(),
            scenes: [
              _scene(id: 'scene_1', index: 1, draftFrameUrl: 'https://x/d.png'),
              _scene(
                id: 'scene_2',
                index: 2,
              ).copyWith(finalFrameUrl: 'https://x/f.png'),
              _scene(id: 'scene_3', index: 3),
            ],
            allCharacters: [_luna()],
          );

      final out = (r as Ok<BatchFrameOutcome>).value;
      expect((out.total, out.done), (2, 2));
      expect(frames.tiers, ['final', 'final']);
      expect(scenes.updated.map((s) => s.id), ['scene_1', 'scene_3']);
      final batch = c.read(batchRunProvider)!;
      expect(batch.label, 'final frames');
      expect((batch.done, batch.total, batch.finished), (2, 2, true));
    });

    test('draft all stops on a budget failure and reports progress', () async {
      final scenes = FakeSceneRepository();
      final frames = FakeFrameGenerationRepository(
        result: const Result.err(BudgetFailure('Budget exceeded')),
      );
      final c = _container(scenes: scenes, frames: frames);
      addTearDown(c.dispose);
      await c.read(authStateProvider.future);

      final r = await c
          .read(projectStudioControllerProvider.notifier)
          .generateDraftFrames(
            project: _project(),
            scenes: [
              _scene(id: 'scene_1', index: 1),
              _scene(id: 'scene_2', index: 2),
            ],
            allCharacters: [_luna()],
          );

      final out = (r as Ok<BatchFrameOutcome>).value;
      expect((out.done, out.total), (0, 2));
      expect(out.stoppedReason, 'Budget exceeded');
      expect(frames.tiers, hasLength(1)); // did not continue
      // The scene never reached is no longer shown as queued.
      final runs = c.read(frameRunsProvider);
      expect(runs['scene_1']?.status, FrameRunStatus.failed);
      expect(runs.containsKey('scene_2'), isFalse);
    });

    test('draft all records a per-scene result and continues past a model '
        'failure', () async {
      final scenes = FakeSceneRepository();
      final frames = FakeFrameGenerationRepository(failSceneIds: {'scene_2'});
      final c = _container(scenes: scenes, frames: frames);
      addTearDown(c.dispose);
      await c.read(authStateProvider.future);

      final r = await c
          .read(projectStudioControllerProvider.notifier)
          .generateDraftFrames(
            project: _project(),
            scenes: [
              _scene(id: 'scene_1', index: 1),
              _scene(id: 'scene_2', index: 2),
              _scene(id: 'scene_3', index: 3),
            ],
            allCharacters: [_luna()],
          );

      final out = (r as Ok<BatchFrameOutcome>).value;
      expect((out.done, out.failed, out.total), (2, 1, 3));
      expect(out.stoppedReason, isNull);
      expect(frames.tiers, hasLength(3)); // scene 3 was still attempted
      final runs = c.read(frameRunsProvider);
      expect(runs['scene_1']?.status, FrameRunStatus.done);
      expect(runs['scene_2']?.status, FrameRunStatus.failed);
      expect(
        runs['scene_2']?.message,
        'Image model did not return a starting frame.',
      );
      expect(runs['scene_3']?.status, FrameRunStatus.done);
    });

    test('approve all approves only framed, unapproved scenes', () async {
      final scenes = FakeSceneRepository();
      final c = _container(
        scenes: scenes,
        frames: FakeFrameGenerationRepository(),
      );
      addTearDown(c.dispose);
      await c.read(authStateProvider.future);

      final r = await c
          .read(projectStudioControllerProvider.notifier)
          .approveAllFrames([
            _scene(id: 'a', index: 1, draftFrameUrl: 'https://x/a.png'),
            _scene(id: 'b', index: 2), // no frame
            _scene(
              id: 'c',
              index: 3,
              draftFrameUrl: 'https://x/c.png',
              approved: true,
            ),
          ]);

      expect((r as Ok<int>).value, 1);
      expect(scenes.updated.single.id, 'a');
      expect(scenes.updated.single.sceneApproved, isTrue);
    });
  });
}
