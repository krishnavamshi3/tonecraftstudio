import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';
import 'package:tonecraft_app/features/auth/presentation/auth_providers.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_providers.dart';

import '../../support/fakes.dart';

Project _project({
  AudioAsset? audio,
  List<String> cast = const [],
  Map<String, CastRole> roles = const {},
}) => Project(
  id: 'proj_abc123',
  ownerId: 'uid-1',
  title: 'Twinkle',
  concept: 'A sleepy star',
  visualStyle: '3D Stop-Motion Felt Storybook',
  targetAge: 'Toddlers 2–5 yrs',
  castCharacterIds: cast,
  castRoles: roles,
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

Character _char(String id) => Character(
  id: id,
  ownerId: 'uid-1',
  name: id,
  source: CharacterSource.uploaded,
  styleDna: '',
  lipSyncStyle: '',
  accentColor: '#2563EB',
  images: const [],
  usedInProjects: 0,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

ProviderContainer _container({
  required FakeProjectRepository repo,
  required FakeSceneRepository scenes,
  FakeVoiceoverRepository? voiceovers,
}) {
  return ProviderContainer(
    overrides: [
      authStateProvider.overrideWith((ref) => Stream.value(tUser)),
      projectRepositoryProvider.overrideWithValue(repo),
      sceneRepositoryProvider.overrideWithValue(scenes),
      voiceoverRepositoryProvider.overrideWithValue(
        voiceovers ?? FakeVoiceoverRepository(),
      ),
    ],
  );
}

void main() {
  test('a confirmed rebuild clears the old scenes\' voice-overs', () async {
    final voiceovers = FakeVoiceoverRepository()
      ..scripts['scene_1'] = 'Narrator: Hi';
    final container = _container(
      repo: FakeProjectRepository(),
      scenes: FakeSceneRepository(),
      voiceovers: voiceovers,
    );
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    await container
        .read(projectStudioControllerProvider.notifier)
        .buildLocalTimeline(project: _project());

    // Scene ids are reused by the new timeline, so stale audio must not attach.
    expect(voiceovers.deleteAllCalls, 1);
    expect(voiceovers.scripts, isEmpty);
  });

  test(
    'buildLocalTimeline persists a beat-grid timeline (0 credits)',
    () async {
      final repo = FakeProjectRepository();
      final scenes = FakeSceneRepository();
      final container = _container(repo: repo, scenes: scenes);
      addTearDown(container.dispose);
      await container.read(authStateProvider.future);

      final result = await container
          .read(projectStudioControllerProvider.notifier)
          .buildLocalTimeline(project: _project());

      expect(result.isOk, isTrue);
      final saved = scenes.replaced.single;
      expect(saved, hasLength(3)); // 32s -> ~10s chunks
      expect(saved.every((s) => s.ownerId == 'uid-1'), isTrue);
      expect(saved.every((s) => s.projectId == 'proj_abc123'), isTrue);
      // No recommendation repo was touched and sceneCount is synced.
      expect(repo.updated.single.sceneCount, 3);
    },
  );

  test('cast flows in: a Lead Singer sings on-screen', () async {
    final scenes = FakeSceneRepository();
    final container = _container(repo: FakeProjectRepository(), scenes: scenes);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    await container
        .read(projectStudioControllerProvider.notifier)
        .buildLocalTimeline(
          project: _project(
            cast: const ['char_luna'],
            roles: const {'char_luna': CastRole.leadSinger},
          ),
          characters: [_char('char_milo'), _char('char_luna')],
        );

    final first = scenes.replaced.single.first;
    expect(first.singingCharacterId, 'char_luna');
    expect(first.lipSyncIntensity, 'full_singing');
  });

  test('without audio it is a validation error and writes nothing', () async {
    final repo = FakeProjectRepository();
    final scenes = FakeSceneRepository();
    final container = _container(repo: repo, scenes: scenes);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    final noAudio = _project().copyWith(sceneCount: 0);
    final result = await container
        .read(projectStudioControllerProvider.notifier)
        .buildLocalTimeline(
          project: Project(
            id: noAudio.id,
            ownerId: noAudio.ownerId,
            title: noAudio.title,
            concept: '',
            visualStyle: 's',
            targetAge: 'a',
            castCharacterIds: const [],
            deliverables: const Deliverables(),
            approvedForGeneration: false,
            sceneCount: 0,
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
          ),
        );

    expect(result.isErr, isTrue);
    expect(scenes.replaced, isEmpty);
    expect(repo.updated, isEmpty);
  });

  test('a persistence failure surfaces and does not bump sceneCount', () async {
    final repo = FakeProjectRepository();
    final scenes = FakeSceneRepository()
      ..replaceResult = const Result.err(PermissionFailure('denied'));
    final container = _container(repo: repo, scenes: scenes);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    final result = await container
        .read(projectStudioControllerProvider.notifier)
        .buildLocalTimeline(project: _project());

    expect(result.isErr, isTrue);
    expect(repo.updated, isEmpty);
  });
}
