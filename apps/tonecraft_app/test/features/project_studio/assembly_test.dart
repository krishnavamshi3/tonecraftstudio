import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';
import 'package:tonecraft_app/features/auth/presentation/auth_providers.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_providers.dart';

import '../../support/fakes.dart';

Project _project({
  AudioAsset? audio = const AudioAsset(
    id: 'audio_1',
    filename: 'song.mp3',
    originalName: 'song.mp3',
    url: 'https://store/song.mp3',
    durationSec: 24,
    mimeType: 'audio/mpeg',
  ),
  Deliverables deliverables = const Deliverables(),
  ProjectOutputs outputs = const ProjectOutputs(),
}) => Project(
  id: 'proj_abc123',
  ownerId: 'uid-1',
  title: 'Twinkle',
  concept: '',
  visualStyle: '3D Stop-Motion Felt Storybook',
  targetAge: 'Toddlers 2–5 yrs',
  castCharacterIds: const [],
  deliverables: deliverables,
  approvedForGeneration: false,
  sceneCount: 1,
  audio: audio,
  outputs: outputs,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

Scene _scene({String id = 'scene_1', int index = 0}) => Scene(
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
  characterIds: const [],
  lipSyncIntensity: 'full_singing',
  visualPrompt: 'A cozy scene.',
  cameraMotion: 'push in',
  isRecommendedShort: false,
  shortReason: '',
  includeInShort: true,
);

ProviderContainer _container({
  required FakeProjectRepository projects,
  required FakeAssemblyRepository assembly,
}) {
  return ProviderContainer(
    overrides: [
      authStateProvider.overrideWith((ref) => Stream.value(tUser)),
      projectRepositoryProvider.overrideWithValue(projects),
      assemblyRepositoryProvider.overrideWithValue(assembly),
    ],
  );
}

void main() {
  test(
    'assembleVideo (16:9) persists the export onto outputs.long16x9',
    () async {
      final projects = FakeProjectRepository();
      final assembly = FakeAssemblyRepository();
      final container = _container(projects: projects, assembly: assembly);
      addTearDown(container.dispose);
      await container.read(authStateProvider.future);

      final result = await container
          .read(projectStudioControllerProvider.notifier)
          .assembleVideo(
            project: _project(),
            scenes: [_scene()],
            aspectRatio: '16:9',
          );

      expect(result.isOk, isTrue);
      expect(assembly.formats.single, '16:9');
      final saved = projects.updated.single;
      expect(saved.outputs.long16x9, isNotNull);
      expect(saved.outputs.long16x9!.url, endsWith('long16x9.mp4'));
      expect(saved.outputs.long16x9!.durationSec, 24);
      expect(saved.outputs.short9x16, isNull);
    },
  );

  test('assembleVideo (9:16) fills the short9x16 slot', () async {
    final projects = FakeProjectRepository();
    final assembly = FakeAssemblyRepository();
    final container = _container(projects: projects, assembly: assembly);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    await container
        .read(projectStudioControllerProvider.notifier)
        .assembleVideo(
          project: _project(),
          scenes: [_scene()],
          aspectRatio: '9:16',
        );

    final saved = projects.updated.single;
    expect(saved.outputs.short9x16, isNotNull);
    expect(saved.outputs.long16x9, isNull);
  });

  test('deliverable flags + shorts mode are forwarded', () async {
    final projects = FakeProjectRepository();
    final assembly = FakeAssemblyRepository();
    final container = _container(projects: projects, assembly: assembly);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    await container
        .read(projectStudioControllerProvider.notifier)
        .assembleVideo(
          project: _project(
            deliverables: const Deliverables(
              burnSubtitles: true,
              upscaleTo1080pWithFfmpeg: true,
              shortsMode: ShortsMode.nativeFull,
            ),
          ),
          scenes: [_scene()],
          aspectRatio: '9:16',
          allowAnimaticFallback: true,
        );

    // Even with the stored flag on, captions are never burned in (the .srt is the
    // caption deliverable).
    expect(assembly.lastBurnSubtitles, isFalse);
    expect(assembly.lastUpscale1080p, isTrue);
    expect(assembly.lastShortsMode, 'native_full');
    expect(assembly.lastAllowAnimaticFallback, isTrue);
    expect(assembly.lastAudioUrl, 'https://store/song.mp3');
  });

  test('re-export replaces the slot but keeps the other ratio', () async {
    final projects = FakeProjectRepository();
    final assembly = FakeAssemblyRepository();
    final container = _container(projects: projects, assembly: assembly);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    const existingShort = ProjectOutput(
      url: 'https://store/old_short.mp4',
      filename: 'old_short.mp4',
      durationSec: 10,
      mode: 'Native 9:16 AI Shorts Master',
      renderedAt: '2026-12-01T00:00:00Z',
    );
    await container
        .read(projectStudioControllerProvider.notifier)
        .assembleVideo(
          project: _project(
            outputs: const ProjectOutputs(short9x16: existingShort),
          ),
          scenes: [_scene()],
          aspectRatio: '16:9',
        );

    final saved = projects.updated.single;
    expect(saved.outputs.long16x9, isNotNull); // newly exported
    expect(saved.outputs.short9x16, existingShort); // preserved
  });

  test('assembling without audio fails and writes nothing', () async {
    final projects = FakeProjectRepository();
    final assembly = FakeAssemblyRepository();
    final container = _container(projects: projects, assembly: assembly);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    final result = await container
        .read(projectStudioControllerProvider.notifier)
        .assembleVideo(
          project: _project(audio: null),
          scenes: [_scene()],
          aspectRatio: '16:9',
        );

    expect(result.isErr, isTrue);
    expect(assembly.formats, isEmpty);
    expect(projects.updated, isEmpty);
  });

  test('assembling with no scenes fails', () async {
    final projects = FakeProjectRepository();
    final assembly = FakeAssemblyRepository();
    final container = _container(projects: projects, assembly: assembly);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    final result = await container
        .read(projectStudioControllerProvider.notifier)
        .assembleVideo(
          project: _project(),
          scenes: const [],
          aspectRatio: '16:9',
        );

    expect(result.isErr, isTrue);
    expect(assembly.formats, isEmpty);
  });

  test('a server failure writes no project', () async {
    final projects = FakeProjectRepository();
    final assembly = FakeAssemblyRepository(
      result: const Result.err(ServerFailure('render farm down')),
    );
    final container = _container(projects: projects, assembly: assembly);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    final result = await container
        .read(projectStudioControllerProvider.notifier)
        .assembleVideo(
          project: _project(),
          scenes: [_scene()],
          aspectRatio: '16:9',
        );

    expect(result.isErr, isTrue);
    expect(projects.updated, isEmpty);
  });
}
