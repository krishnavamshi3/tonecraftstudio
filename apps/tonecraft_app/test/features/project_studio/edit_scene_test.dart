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

Character _basket(String id, String name, {List<String> members = const []}) =>
    Character(
      id: id,
      ownerId: 'uid-1',
      memberCharacterIds: members,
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

Future<ProviderContainer> _groupContainer(FakeSceneRepository scenes) async {
  final c = ProviderContainer(
    overrides: [
      authStateProvider.overrideWith((ref) => Stream.value(tUser)),
      sceneRepositoryProvider.overrideWithValue(scenes),
      charactersStreamProvider.overrideWith(
        (ref) => Stream.value([
          _char('char_mimi', 'Mimi'),
          _basket('c_red', 'Red Basket'),
          _basket('c_blue', 'Blue Basket'),
          _basket('c_yellow', 'Yellow Basket'),
          _basket(
            'c_group',
            'ColorBaskets',
            members: const ['c_red', 'c_blue', 'c_yellow'],
          ),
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

  test(
    'editing to @tag a group drops its members and unmentioned characters',
    () async {
      final scenes = FakeSceneRepository();
      final c = await _groupContainer(scenes);
      addTearDown(c.dispose);

      final r = await c
          .read(projectStudioControllerProvider.notifier)
          .editScene(
            _scene().copyWith(
              characterIds: const [
                'char_mimi',
                'c_red',
                'c_blue',
                'c_yellow',
                'c_group',
              ],
            ),
            title: 't',
            lyrics: '',
            visualPrompt: '@Mimi looks puzzled at @ColorBaskets.',
            cameraMotion: '',
          );

      expect((r as Ok<Scene>).value.characterIds, ['char_mimi', 'c_group']);
    },
  );

  test(
    'combineSceneCharacters makes a group and swaps it into the scene',
    () async {
      final scenes = FakeSceneRepository();
      final chars = FakeCharacterRepository();
      final gen = FakeCharacterGenerationRepository();
      final c = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(tUser)),
          sceneRepositoryProvider.overrideWithValue(scenes),
          characterRepositoryProvider.overrideWithValue(chars),
          characterGenerationRepositoryProvider.overrideWithValue(gen),
          charactersStreamProvider.overrideWith(
            (ref) => Stream.value(const []),
          ),
          locationsStreamProvider.overrideWith((ref) => Stream.value(const [])),
        ],
      );
      addTearDown(c.dispose);
      await c.read(authStateProvider.future);
      await c.read(charactersStreamProvider.future);
      await c.read(locationsStreamProvider.future);

      Character withImage(String id, String name) => _char(id, name).copyWith(
        images: [
          CharacterImage(
            url: 'https://firebasestorage.googleapis.com/$id',
            view: CharacterImageView.main,
          ),
        ],
      );
      final members = [
        withImage('a', 'Mimi'),
        withImage('b', 'Teddy'),
        withImage('c', 'Baskets'),
      ];
      final r = await c
          .read(projectStudioControllerProvider.notifier)
          .combineSceneCharacters(
            scene: _scene().copyWith(characterIds: const ['a', 'b', 'c', 'x']),
            project: _project(),
            members: members,
          );

      expect(gen.calls.single.kind, 'group');
      expect(gen.lastReferences, hasLength(3));
      final group = chars.created.single;
      expect(group.memberCharacterIds, ['a', 'b', 'c']);
      expect(group.projectId, 'proj_abc123');
      expect(group.tag, startsWith('@'));
      // The group replaces its members; an unrelated character is kept.
      expect((r as Ok<Scene>).value.characterIds, [group.id, 'x']);
    },
  );

  test(
    'combineSceneCharacters needs images and at least two characters',
    () async {
      final c = await _container(FakeSceneRepository());
      addTearDown(c.dispose);
      final ctl = c.read(projectStudioControllerProvider.notifier);
      final one = await ctl.combineSceneCharacters(
        scene: _scene(),
        project: _project(),
        members: [_char('a', 'Mimi')],
      );
      expect(one, isA<Err<Scene>>());
      final noImg = await ctl.combineSceneCharacters(
        scene: _scene(),
        project: _project(),
        members: [_char('a', 'Mimi'), _char('b', 'Teddy')],
      );
      expect((noImg as Err<Scene>).failure.message, contains('Add an image'));
    },
  );

  group('fix scenes', () {
    Character img(String id, String name) => _char(id, name).copyWith(
      images: [
        CharacterImage(
          url: 'https://firebasestorage.googleapis.com/$id',
          view: CharacterImageView.main,
        ),
      ],
    );
    final all = [img('a', 'Mimi'), img('b', 'Teddy'), img('c', 'Baskets')];
    Scene crowd(String id) =>
        _scene().copyWith(characterIds: const ['a', 'b', 'c']).copyWithId(id);

    test(
      'plan: crowds need one shared group; 1–2 characters are left alone',
      () {
        final scenes = [
          crowd('s1'),
          crowd('s2'),
          _scene()
              .copyWithId('s3')
              .copyWith(animationPrompt: 'a'), // in sync, motion set
        ];
        final plan = planSceneFixes(scenes, _project(), all);
        expect(plan.fixes.map((f) => f.scene.id), ['s1', 's2']);
        expect(plan.newGroups, 1); // identical casts share one group
      },
    );

    test('plan reuses an existing group with exactly those members', () {
      final group = _basket('g', 'All', members: const ['a', 'b', 'c']);
      final plan = planSceneFixes([crowd('s1')], _project(), [...all, group]);
      expect(plan.fixes.single.reuseGroup?.id, 'g');
      expect(plan.newGroups, 0);
    });

    test(
      'fixScenes draws one group, applies it to every crowd scene',
      () async {
        final scenes = FakeSceneRepository();
        final chars = FakeCharacterRepository();
        final gen = FakeCharacterGenerationRepository();
        final c = ProviderContainer(
          overrides: [
            authStateProvider.overrideWith((ref) => Stream.value(tUser)),
            sceneRepositoryProvider.overrideWithValue(scenes),
            characterRepositoryProvider.overrideWithValue(chars),
            characterGenerationRepositoryProvider.overrideWithValue(gen),
            charactersStreamProvider.overrideWith((ref) => Stream.value(all)),
            locationsStreamProvider.overrideWith(
              (ref) => Stream.value(const []),
            ),
          ],
        );
        addTearDown(c.dispose);
        await c.read(authStateProvider.future);
        await c.read(charactersStreamProvider.future);
        await c.read(locationsStreamProvider.future);

        final r = await c
            .read(projectStudioControllerProvider.notifier)
            .fixScenes(project: _project(), scenes: [crowd('s1'), crowd('s2')]);

        final out = (r as Ok<SceneFixOutcome>).value;
        expect((out.scenesChanged, out.groupsCreated), (2, 1));
        expect(gen.calls, hasLength(1)); // one image for both scenes
        final group = chars.created.single;
        expect(scenes.updated.map((s) => s.characterIds), [
          [group.id],
          [group.id],
        ]);
      },
    );
  });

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

  test('sceneCastFor shows a group instead of its members', () {
    final all = [
      _char('char_mimi', 'Mimi'),
      _basket('c_red', 'Red Basket'),
      _basket('c_blue', 'Blue Basket'),
      _basket('c_group', 'ColorBaskets', members: const ['c_red', 'c_blue']),
    ];
    final scene = _scene().copyWith(
      characterIds: const ['char_mimi', 'c_red', 'c_blue', 'c_group'],
    );
    final project = _project();
    expect(sceneCastFor(scene, project, all).map((c) => c.id), [
      'char_mimi',
      'c_group',
    ]);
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

extension _Ids on Scene {
  Scene copyWithId(String newId) => Scene(
    id: newId,
    projectId: projectId,
    ownerId: ownerId,
    index: index,
    title: title,
    startSec: startSec,
    endSec: endSec,
    durationSec: durationSec,
    lyrics: lyrics,
    sectionType: sectionType,
    characterIds: characterIds,
    lipSyncIntensity: lipSyncIntensity,
    visualPrompt: visualPrompt,
    cameraMotion: cameraMotion,
    isRecommendedShort: isRecommendedShort,
    shortReason: shortReason,
    includeInShort: includeInShort,
  );
}
