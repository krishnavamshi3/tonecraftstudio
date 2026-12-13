import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_app/features/character_vault/presentation/character_providers.dart';
import 'package:tonecraft_app/features/project_studio/data/clip_downloader.dart';
import 'package:tonecraft_app/features/project_studio/presentation/export_clips.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_detail_page.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_providers.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_steps.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../support/fakes.dart';

Scene _scene(int i, {String? clip}) => Scene(
  id: 'scene_$i',
  projectId: 'p1',
  ownerId: 'u1',
  index: i,
  title: 'S$i',
  startSec: 0,
  endSec: 8,
  durationSec: 8,
  lyrics: '',
  sectionType: 'Verse',
  characterIds: const [],
  lipSyncIntensity: 'speaking',
  visualPrompt: 'v',
  cameraMotion: 'c',
  isRecommendedShort: false,
  shortReason: '',
  includeInShort: true,
  clip9x16Url: clip,
);

Project _project({bool shorts = true}) => Project(
  id: 'p1',
  ownerId: 'u1',
  title: 'The Sleepy Moon!',
  concept: 'A moon that cannot sleep',
  visualStyle: 's',
  targetAge: 'a',
  castCharacterIds: const [],
  deliverables: shorts
      ? const Deliverables(generate16x9: false, generate9x16: true)
      : const Deliverables(),
  approvedForGeneration: false,
  sceneCount: 3,
  projectType: ProjectType.shortStory,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

class _Downloader implements ClipDownloader {
  final List<List<ClipFile>> calls = [];
  @override
  Future<Result<void>> save(List<ClipFile> files) async {
    calls.add(files);
    return const Result.ok(null);
  }
}

SceneVoiceover _vo(int i, {String? url = 'https://s/vo.mp3'}) =>
    SceneVoiceover(sceneId: 'scene_$i', script: 'Narrator: Hi', url: url);

void main() {
  group('readyAudioFiles', () {
    test('voice-overs in timeline order, then the music, safely named', () {
      final files = readyAudioFiles(
        scenes: [_scene(3), _scene(1), _scene(2)],
        voiceovers: {
          'scene_3': _vo(3, url: 'https://s/v3.wav?alt=media'),
          'scene_1': _vo(1),
          // a script with no audio yet is not downloadable
          'scene_2': const SceneVoiceover(sceneId: 'scene_2', script: 'x'),
        },
        music: const ProjectMusic(url: 'https://s/m.mp3', status: 'ready'),
        projectTitle: 'The Sleepy Moon!',
      );
      expect(files.map((f) => f.filename), [
        'the_sleepy_moon_scene01_voiceover.mp3',
        'the_sleepy_moon_scene03_voiceover.wav',
        'the_sleepy_moon_music.mp3',
      ]);
      expect(files.map((f) => f.label), [
        'Scene 1 · voice-over',
        'Scene 3 · voice-over',
        'Background music',
      ]);
      expect(files.map((f) => f.mimeType), [
        'audio/mpeg',
        'audio/wav',
        'audio/mpeg',
      ]);
    });

    test('nothing generated means nothing listed', () {
      expect(
        readyAudioFiles(
          scenes: [_scene(1)],
          voiceovers: const {},
          music: const ProjectMusic(prompt: 'only a prompt'),
          projectTitle: 'x',
        ),
        isEmpty,
      );
    });

    test(
      'audioExtension defaults to mp3 for unknown or missing extensions',
      () {
        expect(audioExtension('https://s/a'), 'mp3');
        expect(audioExtension('https://s/a.bin'), 'mp3');
        expect(audioExtension('https://s/a.OGG'), 'ogg');
        expect(audioExtension('not a url at all'), 'mp3');
      },
    );

    test('a clip is still a video by default', () {
      expect(
        const ClipFile(url: 'u', filename: 'f.mp4', label: 'l').mimeType,
        'video/mp4',
      );
    });
  });

  group('step 4 (Download & export)', () {
    Future<_Downloader> pump(
      WidgetTester tester, {
      required List<Scene> scenes,
      String slug = 'export',
      Project? project,
      Map<String, SceneVoiceover> voiceovers = const {},
      ProjectMusic? music,
    }) async {
      // The export page is long (clips, audio, subtitles, YouTube): use a tall
      // screen so every control is on-screen instead of scrolled past the edge.
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final dl = _Downloader();
      final p = project ?? _project();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            projectProvider('p1').overrideWith((ref) async => p),
            scenesStreamProvider(
              'p1',
            ).overrideWith((ref) => Stream.value(scenes)),
            charactersStreamProvider.overrideWith(
              (ref) => Stream.value(const []),
            ),
            voiceoversStreamProvider(
              'p1',
            ).overrideWith((ref) => Stream.value(voiceovers)),
            musicStreamProvider(
              'p1',
            ).overrideWith((ref) => Stream.value(music)),
            musicPromptWriterRepositoryProvider.overrideWithValue(
              FakeMusicPromptWriter(),
            ),
            textFileSaverProvider.overrideWithValue(FakeTextFileSaver()),
            clipDownloaderProvider.overrideWithValue(dl),
          ],
          child: MaterialApp(
            home: ProjectStepPage(projectId: 'p1', slug: slug),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return dl;
    }

    testWidgets('the background music card has its own step', (tester) async {
      await pump(
        tester,
        scenes: [_scene(1), _scene(2)],
        slug: 'music',
        music: const ProjectMusic(prompt: 'Upbeat ukulele'),
      );
      expect(find.byKey(const ValueKey('music-card')), findsOneWidget);
      expect(find.text('Background music'), findsWidgets); // title + card
    });

    testWidgets('and is gone from the export step', (tester) async {
      await pump(
        tester,
        scenes: [_scene(1), _scene(2)],
        music: const ProjectMusic(prompt: 'Upbeat ukulele'),
      );
      expect(find.byKey(const ValueKey('music-card')), findsNothing);
    });

    testWidgets('the scenes step keeps only the voice-over prompt', (
      tester,
    ) async {
      await pump(
        tester,
        scenes: [_scene(1), _scene(2)],
        slug: 'scenes',
        voiceovers: {'scene_1': _vo(1)},
        music: const ProjectMusic(prompt: 'Upbeat ukulele'),
      );
      expect(find.byKey(const ValueKey('music-card')), findsNothing);
      expect(find.text('Voice-over prompt'), findsWidgets);
      expect(
        find.byKey(const ValueKey('voiceover-script-scene_1')),
        findsOneWidget,
      );
      // The audio is made in Artifacts, not here.
      expect(
        find.byKey(const ValueKey('voiceover-generate-scene_1')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('voiceover-play-scene_1')),
        findsNothing,
      );
    });

    testWidgets('the artifacts step is where the voice-over audio is made', (
      tester,
    ) async {
      await pump(
        tester,
        scenes: [_scene(1)],
        slug: 'artifacts',
        voiceovers: {'scene_1': _vo(1)},
      );
      expect(
        find.byKey(const ValueKey('voiceover-generate-scene_1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('voiceover-play-scene_1')),
        findsOneWidget,
      );
    });

    testWidgets(
      'lists voice-overs and music for download, all at once or one',
      (tester) async {
        final dl = await pump(
          tester,
          scenes: [_scene(1), _scene(2)],
          voiceovers: {'scene_1': _vo(1), 'scene_2': _vo(2)},
          music: const ProjectMusic(
            prompt: 'Upbeat ukulele',
            url: 'https://s/m.mp3',
            status: 'ready',
            text: 'Upbeat ukulele',
          ),
        );
        expect(find.text('Download audio'), findsOneWidget);
        expect(find.text('Download all audio (3)'), findsOneWidget);

        await tester.ensureVisible(
          find.byKey(const ValueKey('download-all-audio')),
        );
        await tester.tap(find.byKey(const ValueKey('download-all-audio')));
        await tester.pump();
        expect(dl.calls.single.map((f) => f.filename), [
          'the_sleepy_moon_scene01_voiceover.mp3',
          'the_sleepy_moon_scene02_voiceover.mp3',
          'the_sleepy_moon_music.mp3',
        ]);

        await tester.ensureVisible(
          find.byTooltip('Download Scene 2 · voice-over'),
        );
        await tester.tap(find.byTooltip('Download Scene 2 · voice-over'));
        await tester.pump();
        expect(dl.calls.last.single.label, 'Scene 2 · voice-over');
        expect(dl.calls.last.single.mimeType, 'audio/mpeg');
      },
    );

    testWidgets('with nothing generated yet it says so and offers no button', (
      tester,
    ) async {
      await pump(
        tester,
        scenes: [_scene(1)],
        music: const ProjectMusic(prompt: 'Upbeat ukulele'),
      );
      expect(
        find.textContaining('No voice-overs or music yet'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('download-all-audio')), findsNothing);
    });

    testWidgets(
      'a regular (non-Shorts) project is unchanged: no music, no audio',
      (tester) async {
        await pump(
          tester,
          scenes: [_scene(1, clip: 'https://x/1.mp4')],
          project: _project(shorts: false).copyWith(projectType: null),
        );
        expect(find.byKey(const ValueKey('music-card')), findsNothing);
        expect(find.text('Download audio'), findsNothing);
        expect(find.text('Download clips'), findsOneWidget);
      },
    );

    testWidgets('each generated audio file has its own download next to Play', (
      tester,
    ) async {
      final dl = await pump(
        tester,
        scenes: [_scene(1)],
        slug: 'music',
        voiceovers: {'scene_1': _vo(1)},
        music: const ProjectMusic(
          prompt: 'Upbeat ukulele',
          url: 'https://s/m.mp3',
          status: 'ready',
          text: 'Upbeat ukulele',
          durationSec: 30,
        ),
      );
      await tester.ensureVisible(find.byKey(const ValueKey('music-download')));
      await tester.tap(find.byKey(const ValueKey('music-download')));
      await tester.pump();
      expect(dl.calls.single.single.filename, 'the_sleepy_moon_music.mp3');
    });
  });

  test('the later steps are described by what they do', () {
    final shorts = ProjectProgress(_project());
    expect(shorts.blurb(ProjectStep.export), contains('voice-over'));
    expect(shorts.blurb(ProjectStep.export), contains('music'));
    expect(shorts.blurb(ProjectStep.export), contains('.srt'));
    expect(shorts.blurb(ProjectStep.artifacts), contains('voice-over'));
    final regular = ProjectProgress(_project(shorts: false));
    expect(regular.blurb(ProjectStep.export), isNot(contains('music')));
    expect(regular.blurb(ProjectStep.artifacts), isNot(contains('voice-over')));
  });
}
