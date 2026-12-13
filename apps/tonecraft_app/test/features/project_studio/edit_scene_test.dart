import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';
import 'package:tonecraft_app/features/auth/presentation/auth_providers.dart';
import 'package:tonecraft_app/features/character_vault/presentation/character_providers.dart';
import 'package:tonecraft_app/features/location_vault/presentation/location_providers.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_providers.dart';

import '../../support/fakes.dart';

Character _char(String id, String name) => Character(
  id: id,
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

Future<ProviderContainer> _container(FakeSceneRepository scenes) async {
  final c = ProviderContainer(
    overrides: [
      authStateProvider.overrideWith((ref) => Stream.value(tUser)),
      sceneRepositoryProvider.overrideWithValue(scenes),
      charactersStreamProvider.overrideWith(
        (ref) => Stream.value([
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
