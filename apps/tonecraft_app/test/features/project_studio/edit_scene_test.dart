import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';
import 'package:tonecraft_app/features/auth/presentation/auth_providers.dart';
import 'package:tonecraft_app/features/character_vault/presentation/character_providers.dart';
import 'package:tonecraft_app/features/location_vault/presentation/location_providers.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_providers.dart';

import '../../support/fakes.dart';

Character _char(String id, String name, {String? projectId}) => Character(
  id: id,
  projectId: projectId,
  ownerId: 'uid-1',
  name: name,
  source: CharacterSource.uploaded,
  styleDna: '',
  lipSyncStyle: '',
  accentColor: '#2563EB',
  images: const [],
  usedInProjects: 0,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

Scene _scene() => Scene(
  id: 'scene_1',
  projectId: 'proj_abc123',
  ownerId: 'uid-1',
  index: 1,
  title: 'Magic Match',
  startSec: 0,
  endSec: 8,
  durationSec: 8,
  lyrics: '',
  sectionType: 'Verse',
  characterIds: const ['char_mimi'],
  lipSyncIntensity: 'action_response',
  visualPrompt: 'Mimi holds the teddy.',
  cameraMotion: 'slow push-in',
  isRecommendedShort: false,
  shortReason: '',
  includeInShort: false,
);

Future<ProviderContainer> _container(
  FakeSceneRepository scenes, {
  FakeFrameGenerationRepository? frames,
}) async {
  final c = ProviderContainer(
    overrides: [
      authStateProvider.overrideWith((ref) => Stream.value(tUser)),
      sceneRepositoryProvider.overrideWithValue(scenes),
      if (frames != null)
        frameGenerationRepositoryProvider.overrideWithValue(frames),
      charactersStreamProvider.overrideWith(
        (ref) => Stream.value([
          _char('char_other', 'Ghost', projectId: 'another_project'),
          _char('char_mimi', 'Mimi'),
          _char('char_mum', 'Mother'),
        ]),
      ),
      locationsStreamProvider.overrideWith((ref) => Stream.value(const [])),
    ],
  );
  await c.read(authStateProvider.future);
  await c.read(charactersStreamProvider.future);
  await c.read(locationsStreamProvider.future);
  return c;
}

void main() {
  sceneCastTests();
  tagValidationTests();
  test(
    'editing the prompt saves the text and adds mentioned characters',
    () async {
      final scenes = FakeSceneRepository();
      final c = await _container(scenes);
      addTearDown(c.dispose);

      final r = await c
          .read(projectStudioControllerProvider.notifier)
          .editScene(
            _scene(),
            title: ' Magic Match! ',
            lyrics: '',
            visualPrompt: 'Mimi hugs the teddy while @Mother watches.',
            cameraMotion: 'static',
          );

      final saved = (r as Ok<Scene>).value;
      expect(saved.title, 'Magic Match!');
      expect(saved.visualPrompt, contains('@Mother'));
      expect(saved.cameraMotion, 'static');
      expect(saved.characterIds, ['char_mimi', 'char_mum']);
      expect(scenes.updated, hasLength(1));
    },
  );

  test('an unknown @tag is rejected and nothing is saved', () async {
    final scenes = FakeSceneRepository();
    final c = await _container(scenes);
    addTearDown(c.dispose);

    final r = await c
        .read(projectStudioControllerProvider.notifier)
        .editScene(
          _scene(),
          title: 'x',
          lyrics: '',
          visualPrompt: 'Mimi and @Mothr',
          cameraMotion: '',
        );

    expect((r as Err<Scene>).failure.message, contains('@Mothr'));
    expect(scenes.updated, isEmpty);
  });
}

Project _project() => Project(
  id: 'proj_abc123',
  ownerId: 'uid-1',
  title: 't',
  concept: '',
  visualStyle: 'felt',
  targetAge: '',
  castCharacterIds: const [],
  deliverables: const Deliverables(),
  approvedForGeneration: false,
  sceneCount: 1,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void tagValidationTests() {
  Future<Result<Scene>> gen(ProviderContainer c, String prompt) => c
      .read(projectStudioControllerProvider.notifier)
      .generateFrame(
        scene: _scene().copyWith(visualPrompt: prompt),
        project: _project(),
        tier: 'draft',
      );

  test('a frame with an unknown @tag is refused before any API call', () async {
    final frames = FakeFrameGenerationRepository();
    final c = await _container(FakeSceneRepository(), frames: frames);
    addTearDown(c.dispose);

    final r = await gen(c, 'Mimi and @Mothr');

    final msg = (r as Err<Scene>).failure.message;
    expect(msg, contains('@Mothr'));
    expect(msg, contains('Scene 1'));
    expect(frames.tiers, isEmpty); // no credits spent
    expect(c.read(frameRunsProvider)['scene_1']?.status, FrameRunStatus.failed);
  });

  test("another project's private character is not available here", () async {
    final frames = FakeFrameGenerationRepository();
    final c = await _container(FakeSceneRepository(), frames: frames);
    addTearDown(c.dispose);

    final r = await gen(c, 'Mimi meets @Ghost');

    expect((r as Err<Scene>).failure.message, contains('@Ghost'));
    expect(frames.tiers, isEmpty);
  });

  test('known tags (global character) pass and generate', () async {
    final frames = FakeFrameGenerationRepository();
    final c = await _container(FakeSceneRepository(), frames: frames);
    addTearDown(c.dispose);

    final r = await gen(c, 'Mimi hugs @Mother');

    expect(r, isA<Ok<Scene>>());
    expect(frames.tiers, ['draft']);
  });
}

void sceneCastTests() {
  test('sceneCastFor includes characters @tagged in the prompt', () {
    final mimi = _char('char_mimi', 'Mimi');
    final mother = _char('char_mum', 'Mother');
    final scene = _scene().copyWith(
      visualPrompt: 'Mimi and @Mother by the door.',
    ); // characterIds = [char_mimi] only
    final project = Project(
      id: 'p',
      ownerId: 'uid-1',
      title: 't',
      concept: '',
      visualStyle: '',
      targetAge: '',
      castCharacterIds: const [],
      deliverables: const Deliverables(),
      approvedForGeneration: false,
      sceneCount: 1,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    final cast = sceneCastFor(scene, project, [mimi, mother]);
    expect(cast.map((c) => c.id), containsAll(['char_mimi', 'char_mum']));
  });

  test('sceneCastFor resolves a shared @handle to the cast/project one', () {
    final global = _char('char_global', 'Mimi'); // projectId null
    final other = _char('char_other', 'Mimi', projectId: 'someone_else');
    final mine = _char('char_mine', 'Mimi', projectId: 'p');
    final scene = _scene().copyWith(
      characterIds: const [],
      visualPrompt: '@Mimi waves.',
    );
    final project = Project(
      id: 'p',
      ownerId: 'uid-1',
      title: 't',
      concept: '',
      visualStyle: '',
      targetAge: '',
      castCharacterIds: const ['char_mine'],
      deliverables: const Deliverables(),
      approvedForGeneration: false,
      sceneCount: 1,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    final cast = sceneCastFor(scene, project, [other, global, mine]);
    expect(cast.map((c) => c.id), ['char_mine']);
  });

  test('copyWith clear flags drop frames and clips and reset status', () {
    final s = _scene().copyWith(
      draftFrameUrl: 'd',
      draftFrameStatus: 'ready',
      finalFrameUrl: 'f',
      finalFrameStatus: 'ready',
      clip16x9Url: 'c',
      status16x9: 'ready',
    );
    final cleared = s.copyWith(
      clearDraftFrame: true,
      clearFinalFrame: true,
      clearClip16x9: true,
    );
    expect(cleared.draftFrameUrl, isNull);
    expect(cleared.finalFrameUrl, isNull);
    expect(cleared.clip16x9Url, isNull);
    expect(cleared.draftFrameStatus, 'idle');
    expect(cleared.status16x9, 'pending');
  });
}
