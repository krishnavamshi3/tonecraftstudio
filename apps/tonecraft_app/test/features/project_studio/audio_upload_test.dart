import 'dart:typed_data';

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
  sceneCount: 0,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

ProviderContainer _container({
  required FakeProjectRepository repo,
  required FakeAudioUploader uploader,
  required FakeAudioProbeRepository probe,
}) {
  final container = ProviderContainer(
    overrides: [
      authStateProvider.overrideWith((ref) => Stream.value(tUser)),
      projectRepositoryProvider.overrideWithValue(repo),
      audioUploaderProvider.overrideWithValue(uploader),
      audioProbeRepositoryProvider.overrideWithValue(probe),
    ],
  );
  return container;
}

void main() {
  test('newAudioId matches the asset id prefix', () {
    expect(newAudioId(), startsWith('audio_'));
  });

  test('uploadAudio stores bytes, probes, and attaches the asset', () async {
    final repo = FakeProjectRepository();
    final uploader = FakeAudioUploader();
    final probe = FakeAudioProbeRepository();
    final container = _container(repo: repo, uploader: uploader, probe: probe);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    final result = await container
        .read(projectStudioControllerProvider.notifier)
        .uploadAudio(
          project: _project(),
          bytes: Uint8List.fromList([1, 2, 3]),
          originalName: 'lullaby.mp3',
          mimeType: 'audio/mpeg',
        );

    expect(result.isOk, isTrue);
    expect(
      uploader.uploadedPaths.single,
      startsWith('audio/uid-1/proj_abc123/'),
    );
    final saved = repo.updated.single.audio!;
    expect(saved.originalName, 'lullaby.mp3');
    expect(saved.durationSec, 42);
    expect(saved.sampleRate, 44100);
    expect(saved.isSample, isFalse);
  });

  test('uploadAudio still attaches when probe fails (duration 0)', () async {
    final repo = FakeProjectRepository();
    final uploader = FakeAudioUploader();
    final probe = FakeAudioProbeRepository(
      result: const Result.err(ServerFailure('ffprobe unavailable')),
    );
    final container = _container(repo: repo, uploader: uploader, probe: probe);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    final result = await container
        .read(projectStudioControllerProvider.notifier)
        .uploadAudio(
          project: _project(),
          bytes: Uint8List.fromList([9]),
          originalName: 'voice.wav',
          mimeType: 'audio/wav',
        );

    expect(result.isOk, isTrue);
    final saved = repo.updated.single.audio!;
    expect(saved.durationSec, 0);
    expect(saved.mimeType, 'audio/wav');
  });

  test(
    'uploadAudio surfaces an upload failure and writes no project',
    () async {
      final repo = FakeProjectRepository();
      final uploader = FakeAudioUploader(
        result: const Result.err(ServerFailure('storage denied')),
      );
      final probe = FakeAudioProbeRepository();
      final container = _container(
        repo: repo,
        uploader: uploader,
        probe: probe,
      );
      addTearDown(container.dispose);
      await container.read(authStateProvider.future);

      final result = await container
          .read(projectStudioControllerProvider.notifier)
          .uploadAudio(
            project: _project(),
            bytes: Uint8List.fromList([0]),
            originalName: 'x.mp3',
            mimeType: 'audio/mpeg',
          );

      expect(result.isErr, isTrue);
      expect(repo.updated, isEmpty);
    },
  );
}
