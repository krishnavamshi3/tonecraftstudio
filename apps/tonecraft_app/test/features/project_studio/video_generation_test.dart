import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';
import 'package:tonecraft_app/features/auth/presentation/auth_providers.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_providers.dart';

import '../../support/fakes.dart';

Project _project({Deliverables deliverables = const Deliverables()}) => Project(
  id: 'proj_abc123',
  ownerId: 'uid-1',
  title: 'Twinkle',
  concept: '',
  visualStyle: '3D Stop-Motion Felt Storybook',
  targetAge: 'Toddlers 2–5 yrs',
  castCharacterIds: const [],
  deliverables: deliverables,
  approvedForGeneration: false,
  sceneCount: 2,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

Scene _scene({
  String id = 'scene_1',
  int index = 0,
  String? finalFrameUrl = 'https://fake.store/scene_1_final.png',
  String? videoInteractionId16x9,
  int durationSec = 8,
  bool extendPreviousScene = false,
}) => Scene(
  id: id,
  projectId: 'proj_abc123',
  ownerId: 'uid-1',
  index: index,
  title: 'Scene ${index + 1}',
  startSec: index * 8,
  endSec: index * 8 + 8,
  durationSec: durationSec,
  extendPreviousScene: extendPreviousScene,
  lyrics: 'la',
  sectionType: 'Verse',
  characterIds: const ['char_luna'],
  lipSyncIntensity: 'full_singing',
  visualPrompt: 'A cozy scene.',
  cameraMotion: 'push in',
  isRecommendedShort: false,
  shortReason: '',
  includeInShort: false,
  finalFrameUrl: finalFrameUrl,
  videoInteractionId16x9: videoInteractionId16x9,
);

ProviderContainer _container({
  required FakeSceneRepository scenes,
  required FakeVideoGenerationRepository videos,
}) {
  return ProviderContainer(
    overrides: [
      authStateProvider.overrideWith((ref) => Stream.value(tUser)),
      sceneRepositoryProvider.overrideWithValue(scenes),
      videoGenerationRepositoryProvider.overrideWithValue(videos),
    ],
  );
}

void main() {
  test(
    'uses the clip the server persisted and does not write it again',
    () async {
      final scenes = FakeSceneRepository();
      final videos = FakeVideoGenerationRepository();
      final container = _container(scenes: scenes, videos: videos);
      addTearDown(container.dispose);
      await container.read(authStateProvider.future);
      // Simulate the server-side save: the stored scene already has the clip.
      scenes.stored['scene_1'] = _scene().copyWith(
        clip16x9Url: 'https://fake.store/scene_1_16x9.mp4',
        status16x9: 'ready',
      );

      final result = await container
          .read(projectStudioControllerProvider.notifier)
          .generateScene(
            scene: _scene(),
            project: _project(),
            aspectRatio: '16:9',
          );

      expect((result as Ok<Scene>).value.status16x9, 'ready');
      expect(scenes.updated, isEmpty); // the client did not double-write
    },
  );

  test(
    'falls back to a client write when the server did not persist',
    () async {
      final scenes = FakeSceneRepository(); // nothing stored
      final videos = FakeVideoGenerationRepository();
      final container = _container(scenes: scenes, videos: videos);
      addTearDown(container.dispose);
      await container.read(authStateProvider.future);

      await container
          .read(projectStudioControllerProvider.notifier)
          .generateScene(
            scene: _scene(),
            project: _project(),
            aspectRatio: '16:9',
          );

      expect(scenes.updated.single.clip16x9Url, isNotNull);
    },
  );

  test('re-render sends force; a normal generate does not', () async {
    final scenes = FakeSceneRepository();
    final videos = FakeVideoGenerationRepository();
    final container = _container(scenes: scenes, videos: videos);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);
    final c = container.read(projectStudioControllerProvider.notifier);

    await c.generateScene(
      scene: _scene(),
      project: _project(),
      aspectRatio: '16:9',
    );
    expect(videos.lastForce, isFalse);
    await c.generateScene(
      scene: _scene(),
      project: _project(),
      aspectRatio: '16:9',
      force: true,
    );
    expect(videos.lastForce, isTrue);
  });

  test(
    'Scene.isClipGenerating ignores a crashed (stale) generating status',
    () {
      final now = DateTime(2026, 12, 13, 12);
      Scene s(String status, DateTime? at) =>
          _scene().copyWith(status16x9: status, updatedAt: at);
      expect(s('generating', now).isClipGenerating('16:9', now: now), isTrue);
      expect(
        s(
          'generating',
          now.subtract(const Duration(minutes: 11)),
        ).isClipGenerating('16:9', now: now),
        isFalse,
      );
      expect(s('ready', now).isClipGenerating('16:9', now: now), isFalse);
      expect(s('generating', null).isClipGenerating('16:9', now: now), isFalse);
      expect(s('generating', now).isClipGenerating('9:16', now: now), isFalse);
    },
  );

  test('Direct all generates only the remaining clips', () async {
    final scenes = FakeSceneRepository();
    final videos = FakeVideoGenerationRepository();
    final container = _container(scenes: scenes, videos: videos);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    final out = await container
        .read(projectStudioControllerProvider.notifier)
        .generateAllClips(
          project: _project(),
          scenes: [
            _scene(
              id: 'scene_1',
              index: 0,
            ).copyWith(clip16x9Url: 'https://x/done.mp4', status16x9: 'ready'),
            _scene(id: 'scene_2', index: 1), // remaining
            _scene(id: 'scene_3', index: 2).copyWith(
              status16x9: 'generating',
              updatedAt: DateTime.now(), // in flight on the server: skipped
            ),
            _scene(id: 'scene_4', index: 3), // remaining
          ],
          allCharacters: const [],
        );

    final outcome = (out as Ok<BatchFrameOutcome>).value;
    expect((outcome.total, outcome.done), (2, 2));
    expect(scenes.updated.map((s) => s.id), ['scene_2', 'scene_4']);
  });

  test('generateScene refuses a scene with no final starting frame', () async {
    final scenes = FakeSceneRepository();
    final videos = FakeVideoGenerationRepository();
    final container = _container(scenes: scenes, videos: videos);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    final result = await container
        .read(projectStudioControllerProvider.notifier)
        .generateScene(
          scene: _scene(finalFrameUrl: null),
          project: _project(),
          aspectRatio: '16:9',
        );

    expect(result.isOk, isFalse);
    expect(videos.aspectRatios, isEmpty); // never reached the server
    expect(scenes.updated, isEmpty);
  });

  test(
    'Direct all is 16:9 only, even if 9:16 is enabled (Shorts are 9:16)',
    () {
      final both = _project(
        deliverables: const Deliverables(
          generate16x9: true,
          generate9x16: true,
        ),
      );
      expect(directAllRatios(both), ['16:9']);
      expect(
        directAllRatios(both.copyWith(projectType: ProjectType.rhymeShort)),
        ['9:16'],
      );
    },
  );

  test('clipCredits mirrors the server clamp (3..15, extension 3..10)', () {
    Scene s({int d = 8, bool ext = false, int i = 0}) =>
        _scene(index: i, durationSec: d, extendPreviousScene: ext);
    expect(clipCredits(s(), '720p'), 32);
    expect(clipCredits(s(d: 1), '720p'), 12); // floor 3 s
    expect(clipCredits(s(d: 30), '720p'), 60); // fresh cap 15 s
    expect(clipCredits(s(d: 30, ext: true, i: 1), '720p'), 40); // ext cap 10 s
  });

  test(
    'generateAllClips renders scenes in order, chaining each from the last',
    () async {
      final scenes = FakeSceneRepository();
      final videos = FakeVideoGenerationRepository();
      final container = _container(scenes: scenes, videos: videos);
      addTearDown(container.dispose);
      await container.read(authStateProvider.future);

      final out = await container
          .read(projectStudioControllerProvider.notifier)
          .generateAllClips(
            project: _project(),
            scenes: [
              _scene(id: 'scene_1', index: 0),
              _scene(id: 'scene_2', index: 1, finalFrameUrl: null), // skipped
              _scene(id: 'scene_3', index: 2),
            ],
            allCharacters: const [],
          );

      final outcome = (out as Ok<BatchFrameOutcome>).value;
      expect(outcome.total, 2);
      expect(outcome.done, 2);
      expect(videos.aspectRatios, ['16:9', '16:9']);
      final batch = container.read(batchRunProvider)!;
      expect((batch.label, batch.done, batch.total), ('video clips', 2, 2));
      expect(batch.finished, isTrue);
      expect(
        container.read(clipRunsProvider)['scene_1']?.status,
        FrameRunStatus.done,
      );
      expect(scenes.updated.map((s) => s.id), ['scene_1', 'scene_3']);
      // Each scene is handed the scene before it (scene 2 was skipped, so it
      // has no clip and an extension from it falls to the server's guard).
      expect(videos.lastPreviousScene?.id, 'scene_2');
    },
  );

  test(
    'generateScene (16:9) persists clip url + interaction id + status',
    () async {
      final scenes = FakeSceneRepository();
      final videos = FakeVideoGenerationRepository();
      final container = _container(scenes: scenes, videos: videos);
      addTearDown(container.dispose);
      await container.read(authStateProvider.future);

      final result = await container
          .read(projectStudioControllerProvider.notifier)
          .generateScene(
            scene: _scene(),
            project: _project(),
            aspectRatio: '16:9',
          );

      expect(result.isOk, isTrue);
      expect(videos.aspectRatios.single, '16:9');
      final saved = scenes.updated.single;
      expect(saved.clip16x9Url, 'https://fake.store/scene_1_16x9.mp4');
      expect(saved.videoInteractionId16x9, 'int_scene_1_wide');
      expect(saved.status16x9, 'ready');
      // The 9:16 side is untouched.
      expect(saved.clip9x16Url, isNull);
      expect(saved.status9x16, 'pending');
    },
  );

  test('generateScene (9:16) writes only the tall fields', () async {
    final scenes = FakeSceneRepository();
    final videos = FakeVideoGenerationRepository();
    final container = _container(scenes: scenes, videos: videos);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    await container
        .read(projectStudioControllerProvider.notifier)
        .generateScene(
          scene: _scene(),
          project: _project(),
          aspectRatio: '9:16',
        );

    final saved = scenes.updated.single;
    expect(saved.clip9x16Url, 'https://fake.store/scene_1_9x16.mp4');
    expect(saved.videoInteractionId9x16, 'int_scene_1_tall');
    expect(saved.status9x16, 'ready');
    expect(saved.clip16x9Url, isNull);
    expect(saved.status16x9, 'pending');
  });

  test('project deliverables pick the resolution + video model', () async {
    final scenes = FakeSceneRepository();
    final videos = FakeVideoGenerationRepository();
    final container = _container(scenes: scenes, videos: videos);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    await container
        .read(projectStudioControllerProvider.notifier)
        .generateScene(
          scene: _scene(),
          project: _project(
            deliverables: const Deliverables(resolution: VideoResolution.p720),
          ),
          aspectRatio: '16:9',
        );

    expect(videos.lastResolution, '720p');
    expect(videos.lastVideoModel, 'gemini-omni-1.2-flash');
  });

  test('the previous scene is forwarded so a continuation can chain', () async {
    final scenes = FakeSceneRepository();
    final videos = FakeVideoGenerationRepository();
    final container = _container(scenes: scenes, videos: videos);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    await container
        .read(projectStudioControllerProvider.notifier)
        .generateScene(
          scene: _scene(id: 'scene_2', index: 1),
          project: _project(),
          aspectRatio: '16:9',
          previousScene: _scene(videoInteractionId16x9: 'int_prev_wide'),
        );

    expect(videos.lastPreviousScene?.videoInteractionId16x9, 'int_prev_wide');
  });

  test('world bible from project memory is forwarded', () async {
    final scenes = FakeSceneRepository();
    final videos = FakeVideoGenerationRepository();
    final container = _container(scenes: scenes, videos: videos);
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
        .generateScene(
          scene: _scene(),
          project: withMemory,
          aspectRatio: '16:9',
        );

    expect(videos.lastWorldBible, 'A moonlit felt nursery.');
  });

  test('a provider failure writes no scene', () async {
    final scenes = FakeSceneRepository();
    final videos = FakeVideoGenerationRepository(
      result: const Result.err(
        ValidationFailure('Render Scene 1\'s clip first.'),
      ),
    );
    final container = _container(scenes: scenes, videos: videos);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    final result = await container
        .read(projectStudioControllerProvider.notifier)
        .generateScene(
          scene: _scene(),
          project: _project(),
          aspectRatio: '16:9',
        );

    expect(result.isErr, isTrue);
    expect(scenes.updated, isEmpty);
  });
}
