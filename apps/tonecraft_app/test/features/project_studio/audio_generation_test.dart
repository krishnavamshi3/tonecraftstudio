import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';
import 'package:tonecraft_app/features/auth/presentation/auth_providers.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_providers.dart';

import '../../support/fakes.dart';

Project _project({String? scriptText, AudioAsset? audio, ProjectType? type}) =>
    Project(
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
      scriptText: scriptText,
      audio: audio,
      projectType: type,
    );

const _audio = AudioAsset(
  id: 'audio_1',
  filename: 'a.mp3',
  originalName: 'a.mp3',
  url: 'https://fake.store/a.mp3',
  durationSec: 30,
  mimeType: 'audio/mpeg',
);

ProviderContainer _container({
  FakeProjectRepository? repo,
  FakeTranscriptionRepository? transcription,
  FakeAudioGenerationRepository? audioGen,
}) {
  return ProviderContainer(
    overrides: [
      authStateProvider.overrideWith((ref) => Stream.value(tUser)),
      projectRepositoryProvider.overrideWithValue(
        repo ?? FakeProjectRepository(),
      ),
      transcriptionRepositoryProvider.overrideWithValue(
        transcription ?? FakeTranscriptionRepository(),
      ),
      audioGenerationRepositoryProvider.overrideWithValue(
        audioGen ?? FakeAudioGenerationRepository(),
      ),
    ],
  );
}

void main() {
  test('transcribe without audio is a validation error', () async {
    final repo = FakeProjectRepository();
    final container = _container(repo: repo);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    final result = await container
        .read(projectStudioControllerProvider.notifier)
        .transcribe(_project());

    expect(result.isErr, isTrue);
    expect(repo.updated, isEmpty);
  });

  test('transcribe persists transcriptText from the audio', () async {
    final repo = FakeProjectRepository();
    final transcription = FakeTranscriptionRepository();
    final container = _container(repo: repo, transcription: transcription);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    final result = await container
        .read(projectStudioControllerProvider.notifier)
        .transcribe(_project(audio: _audio));

    expect(result.isOk, isTrue);
    expect(transcription.lastAudio?.url, _audio.url);
    expect(repo.updated.single.transcriptText, contains('Twinkle'));
  });

  test('generateSong without lyrics is a validation error', () async {
    final repo = FakeProjectRepository();
    final container = _container(repo: repo);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    final result = await container
        .read(projectStudioControllerProvider.notifier)
        .generateSong(_project());

    expect(result.isErr, isTrue);
    expect(repo.updated, isEmpty);
  });

  test('generateSong attaches the generated audio to the project', () async {
    final repo = FakeProjectRepository();
    final audioGen = FakeAudioGenerationRepository();
    final container = _container(repo: repo, audioGen: audioGen);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    final result = await container
        .read(projectStudioControllerProvider.notifier)
        .generateSong(
          _project(scriptText: 'la la la'),
          songLength: 'full_track',
        );

    expect(result.isOk, isTrue);
    expect(audioGen.calls.single, 'song:full_track');
    final audio = repo.updated.single.audio!;
    expect(audio.url, 'https://fake.store/song.mp3');
    expect(audio.originalName, 'Generated song');
    expect(audio.durationSec, 30);
  });

  test('generateVoiceover attaches the generated audio', () async {
    final repo = FakeProjectRepository();
    final audioGen = FakeAudioGenerationRepository();
    final container = _container(repo: repo, audioGen: audioGen);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    final result = await container
        .read(projectStudioControllerProvider.notifier)
        .generateVoiceover(_project(scriptText: 'Once upon a time'));

    expect(result.isOk, isTrue);
    expect(audioGen.calls.single, 'voiceover:Kore');
    expect(repo.updated.single.audio!.originalName, 'Generated voice-over');
  });

  test('generateSong surfaces a generator failure without writing', () async {
    final repo = FakeProjectRepository();
    final audioGen = FakeAudioGenerationRepository(
      songResult: const Result.err(ServerFailure('lyria down')),
    );
    final container = _container(repo: repo, audioGen: audioGen);
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    final result = await container
        .read(projectStudioControllerProvider.notifier)
        .generateSong(_project(scriptText: 'la la'));

    expect(result.isErr, isTrue);
    expect(repo.updated, isEmpty);
  });

  group('rhyme Short 20–120 s window', () {
    GeneratedAudioAsset song(double sec) => GeneratedAudioAsset(
      url: 'https://fake.store/song.mp3',
      mimeType: 'audio/mpeg',
      durationSec: sec,
      modelUsed: 'lyria-3-clip-preview',
      creditsUsed: 6,
    );

    test('a generated song over 120 s is rejected and not attached', () async {
      final repo = FakeProjectRepository();
      final container = _container(
        repo: repo,
        audioGen: FakeAudioGenerationRepository(
          songResult: Result.ok(song(135)),
        ),
      );
      addTearDown(container.dispose);
      await container.read(authStateProvider.future);

      final result = await container
          .read(projectStudioControllerProvider.notifier)
          .generateSong(
            _project(scriptText: 'la la', type: ProjectType.rhymeShort),
          );

      expect(result.isErr, isTrue);
      expect(repo.updated, isEmpty);
    });

    test('a 30 s generated song attaches', () async {
      final repo = FakeProjectRepository();
      final container = _container(repo: repo);
      addTearDown(container.dispose);
      await container.read(authStateProvider.future);

      final result = await container
          .read(projectStudioControllerProvider.notifier)
          .generateSong(
            _project(scriptText: 'la la', type: ProjectType.rhymeShort),
          );

      expect(result.isOk, isTrue);
      expect(repo.updated.single.audio?.durationSec, 30);
    });

    test('durationProblem only limits Shorts types', () {
      expect(ProjectType.rhymeShort.durationProblem(10), isNotNull);
      expect(ProjectType.rhymeShort.durationProblem(121), isNotNull);
      expect(ProjectType.rhymeShort.durationProblem(20), isNull);
      expect(ProjectType.storyShort.durationProblem(120), isNull);
      expect(ProjectType.rhymeShort.durationProblem(0), isNull); // unknown
      expect(ProjectType.rhyme.durationProblem(500), isNull);
    });
  });
}
