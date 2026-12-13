import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_app/core/network/api_client.dart';
import 'package:tonecraft_app/features/auth/presentation/auth_providers.dart';
import 'package:tonecraft_app/features/character_vault/presentation/character_providers.dart';
import 'package:tonecraft_app/features/location_vault/presentation/location_providers.dart';
import 'package:tonecraft_app/features/project_studio/data/api_youtube_metadata_repository.dart';
import 'package:tonecraft_app/features/project_studio/data/clip_downloader.dart';
import 'package:tonecraft_app/features/project_studio/presentation/export_captions.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_detail_page.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_providers.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_steps.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../support/fakes.dart';

Scene _scene(
  int i, {
  String lyrics = '',
  int seconds = 8,
  String? frame,
  String? clip,
  bool approved = false,
  String animation = '',
  String camera = 'slow push-in',
}) => Scene(
  id: 'scene_$i',
  projectId: 'p1',
  ownerId: 'uid-1',
  index: i,
  title: 'S$i',
  startSec: 0,
  endSec: seconds,
  durationSec: seconds,
  lyrics: lyrics,
  sectionType: 'Verse',
  characterIds: const [],
  lipSyncIntensity: 'speaking',
  visualPrompt: 'visual $i',
  cameraMotion: camera,
  animationPrompt: animation,
  isRecommendedShort: false,
  shortReason: '',
  includeInShort: true,
  finalFrameUrl: frame,
  sceneApproved: approved,
  clip9x16Url: clip,
);

Project _project({
  bool shorts = true,
  ProjectType type = ProjectType.shortStory,
  int scenes = 2,
}) => Project(
  id: 'p1',
  ownerId: 'uid-1',
  title: 'The Sleepy Moon!',
  concept: 'A moon that cannot sleep',
  visualStyle: 'Felt',
  targetAge: 'Toddlers',
  castCharacterIds: const ['c1'],
  deliverables: shorts
      ? const Deliverables(generate16x9: false, generate9x16: true)
      : const Deliverables(),
  approvedForGeneration: false,
  sceneCount: scenes,
  projectType: type,
  scriptText: '',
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

/// A Dio adapter that records the request and answers with canned JSON.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.reply);
  final Map<String, Object?> reply;
  RequestOptions? seen;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    seen = options;
    return ResponseBody.fromString(
      jsonEncode(reply),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('step order', () {
    test('a Shorts project: scenes → artifacts → music → export', () {
      final p = ProjectProgress(_project());
      expect(p.steps, [
        ProjectStep
            .cast, // the story flow validates its script against the cast
        ProjectStep.script,
        ProjectStep.scenes,
        ProjectStep.artifacts,
        ProjectStep.music,
        ProjectStep.export,
      ]);
    });

    test('a long-form project has no music step', () {
      final p = ProjectProgress(
        _project(shorts: false, type: ProjectType.song),
      );
      expect(p.steps, isNot(contains(ProjectStep.music)));
      expect(
        p.steps.indexOf(ProjectStep.artifacts) + 1,
        p.steps.indexOf(ProjectStep.export),
      );
    });

    test('the generate-and-collect steps never block or count as progress', () {
      final p = ProjectProgress(_project());
      expect(p.requiredSteps, [
        ProjectStep.cast,
        ProjectStep.script,
        ProjectStep.scenes,
      ]);
      // `current` only ever names a required step, so a project with scenes
      // is never held up by artifacts, music or export.
      expect(p.requiredSteps, contains(p.current));
      expect(p.totalCount, 3);
      expect(p.doneCount, lessThanOrEqualTo(p.totalCount));
      expect(p.isDone(ProjectStep.artifacts), isFalse);
      expect(p.isEnabled(ProjectStep.artifacts), isTrue); // scenes exist
      expect(p.isEnabled(ProjectStep.music), isTrue);
      expect(p.isEnabled(ProjectStep.export), isTrue);
    });

    test('artifacts and music wait for scenes', () {
      final p = ProjectProgress(_project(scenes: 0));
      expect(p.isEnabled(ProjectStep.artifacts), isFalse);
      expect(p.isEnabled(ProjectStep.music), isFalse);
    });
  });

  group('subtitles (.srt)', () {
    test('spoken lines lose speaker names and [style] directions', () {
      expect(
        spokenLines(
          _scene(
            1,
            lyrics:
                'Narrator: Once upon a time\nMimi [excited]: Yay!\nplain line',
          ),
          null,
        ),
        ['Once upon a time', 'Yay!', 'plain line'],
      );
    });

    test('a voice-over script wins over the scene lines', () {
      final vo = const SceneVoiceover(
        sceneId: 'scene_1',
        script: 'Narrator: From the script',
      );
      expect(spokenLines(_scene(1, lyrics: 'Narrator: scene line'), vo), [
        'From the script',
      ]);
    });

    test('one file for every scene, laid end to end in timeline order', () {
      final srt = buildSrt([
        _scene(2, lyrics: 'Mimi: Second', seconds: 6),
        _scene(1, lyrics: 'Narrator: First', seconds: 8),
      ], const {});
      expect(
        srt,
        '1\n00:00:00,000 --> 00:00:08,000\nFirst\n\n'
        '2\n00:00:08,000 --> 00:00:14,000\nSecond\n\n',
      );
    });

    test(
      'lines share a scene in proportion to their length; silent scenes still take time',
      () {
        final srt = buildSrt([
          _scene(1, seconds: 4), // nothing said
          _scene(2, lyrics: 'A: ab\nB: abcdef', seconds: 8),
        ], const {});
        expect(
          srt,
          '1\n00:00:04,000 --> 00:00:06,000\nab\n\n'
          '2\n00:00:06,000 --> 00:00:12,000\nabcdef\n\n',
        );
      },
    );

    test('nothing spoken → nothing to caption', () {
      expect(buildSrt([_scene(1)], const {}), '');
    });

    test('timestamps roll over minutes and hours', () {
      final srt = buildSrt([_scene(1, lyrics: 'x', seconds: 3725)], const {});
      expect(srt, contains('00:00:00,000 --> 01:02:05,000'));
    });
  });

  group('draft_youtube_metadata client', () {
    test('sends the project and scenes, parses the reply', () async {
      final adapter = _Adapter({
        'title': ' Sleepy Moon ',
        'description': 'Sing along!',
        'tags': ['lullaby', '', 7],
        'hashtags': ['#a'],
        'thumbnailText': 'Moon',
        'creditsUsed': 1,
        'modelUsed': 'm',
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://x/'))
        ..httpClientAdapter = adapter;
      final res = await ApiYoutubeMetadataRepository(ApiClient(dio)).write(
        projectId: 'p1',
        title: 'T',
        concept: 'C',
        visualStyle: 'V',
        targetAge: 'A',
        isShort: true,
        totalSeconds: 16,
        characters: const ['Mimi'],
        scenes: const [YoutubeSceneBrief(index: 1, title: 'One', text: 'Hi')],
      );
      expect(adapter.seen!.path, 'draft_youtube_metadata');
      final body = adapter.seen!.data as Map;
      expect((body['project'] as Map)['isShort'], true);
      expect((body['project'] as Map)['characters'], ['Mimi']);
      expect((body['scenes'] as List).single, {
        'index': 1,
        'title': 'One',
        'text': 'Hi',
      });

      final written = (res as Ok<WrittenYoutubeMetadata>).value;
      expect(written.metadata.title, 'Sleepy Moon');
      expect(written.metadata.tags, [
        'lullaby',
      ]); // blanks and non-strings dropped
      expect(written.metadata.hashtags, ['#a']);
      expect(written.creditsUsed, 1);
    });

    test('a reply with no title is an error, not an empty form', () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://x/'))
        ..httpClientAdapter = _Adapter({'description': 'x'});
      final res = await ApiYoutubeMetadataRepository(ApiClient(dio)).write(
        projectId: 'p',
        title: '',
        concept: '',
        visualStyle: '',
        targetAge: '',
        isShort: false,
        totalSeconds: 0,
        characters: const [],
        scenes: const [],
      );
      expect(res, isA<Err<WrittenYoutubeMetadata>>());
    });
  });

  group('the steps on screen', () {
    late FakeSceneRepository sceneRepo;
    late FakeTextFileSaver saver;
    late FakeYoutubeMetadataWriter writer;
    late _Downloader downloader;

    Future<void> pump(
      WidgetTester tester,
      String slug,
      List<Scene> scenes, {
      Project? project,
    }) async {
      tester.view.physicalSize = const Size(800, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      sceneRepo = FakeSceneRepository();
      saver = FakeTextFileSaver();
      writer = FakeYoutubeMetadataWriter();
      downloader = _Downloader();
      final p = project ?? _project();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith((ref) => Stream.value(tUser)),
            sceneRepositoryProvider.overrideWithValue(sceneRepo),
            projectProvider('p1').overrideWith((ref) async => p),
            scenesStreamProvider(
              'p1',
            ).overrideWith((ref) => Stream.value(scenes)),
            charactersStreamProvider.overrideWith(
              (ref) => Stream.value(const []),
            ),
            locationsStreamProvider.overrideWith(
              (ref) => Stream.value(const []),
            ),
            voiceoversStreamProvider(
              'p1',
            ).overrideWith((ref) => Stream.value(const {})),
            musicStreamProvider('p1').overrideWith((ref) => Stream.value(null)),
            clipDownloaderProvider.overrideWithValue(downloader),
            textFileSaverProvider.overrideWithValue(saver),
            youtubeMetadataWriterRepositoryProvider.overrideWithValue(writer),
          ],
          child: MaterialApp(
            home: ProjectStepPage(projectId: 'p1', slug: slug),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('Scenes: only plan, prompts, first frames and approval', (
      tester,
    ) async {
      await pump(tester, 'scenes', [
        _scene(1, frame: 'https://x/f.jpg'),
        _scene(2),
      ]);
      // First frames are drawn and approved here…
      expect(
        find.text('Generate all first frames'),
        findsOneWidget,
      ); // scene 2 still has none
      expect(find.text('Regenerate first frame'), findsOneWidget);
      // scene 2's button, plus scene 1's frame tile label
      expect(find.widgetWithText(FilledButton, 'First frame'), findsOneWidget);
      expect(find.text('Approve all'), findsOneWidget);
      expect(find.text('Edit'), findsWidgets);
      // …and nothing about videos or draft/final tiers.
      expect(find.byKey(const ValueKey('direct-all')), findsNothing);
      expect(find.text('Direct'), findsNothing);
      expect(find.textContaining('Draft'), findsNothing);
      expect(find.textContaining('Redraft'), findsNothing);
      expect(find.text('Video clips'), findsNothing);
      expect(find.text('16:9 clip'), findsNothing);
      expect(find.text('9:16 clip'), findsNothing);
    });

    testWidgets(
      'Artifacts: clips one by one or all, with the prompts to tweak',
      (tester) async {
        await pump(tester, 'artifacts', [
          _scene(
            1,
            frame: 'https://x/f.jpg',
            approved: true,
            animation: 'Moon bobs',
          ),
          _scene(
            2,
            frame: 'https://x/g.jpg',
            approved: true,
            clip: 'https://x/2.mp4',
          ),
        ]);
        expect(find.text('Video clips'), findsWidgets);
        expect(
          find.text('1 of 2 clip(s) generated.', findRichText: true),
          findsNothing,
        );
        expect(find.textContaining('1 of 2 clip(s) generated'), findsOneWidget);
        expect(find.text('Generate 1 remaining clip(s)'), findsOneWidget);
        expect(find.byKey(const ValueKey('direct-all')), findsOneWidget);
        expect(find.text('9:16 clip'), findsOneWidget); // scene 1: generate
        expect(
          find.text('Re-render 9:16'),
          findsOneWidget,
        ); // scene 2: regenerate
        expect(find.textContaining('Moon bobs'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('artifact-edit-scene_1')),
          findsOneWidget,
        );
        // Only a scene that has a clip can be downloaded or deleted.
        expect(
          find.byKey(const ValueKey('artifact-download-scene_2')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('artifact-download-scene_1')),
          findsNothing,
        );
      },
    );

    testWidgets('Artifacts: "all" waits for every first frame to be approved', (
      tester,
    ) async {
      await pump(tester, 'artifacts', [
        _scene(1, frame: 'https://x/f.jpg'),
        _scene(2),
      ]);
      final all = tester.widget<FilledButton>(
        find.byKey(const ValueKey('direct-all')),
      );
      expect(all.onPressed, isNull);
      expect(
        find.textContaining('2 scene(s) need an approved first frame'),
        findsOneWidget,
      );
    });

    testWidgets(
      'editing the animation and camera in the dialog saves only those',
      (tester) async {
        await pump(tester, 'artifacts', [
          _scene(
            1,
            frame: 'https://x/f.jpg',
            approved: true,
            animation: 'Moon bobs',
          ),
        ]);
        await tester.tap(find.byKey(const ValueKey('artifact-edit-scene_1')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('artifact-animation')),
          findsOneWidget,
        );

        await tester.enterText(
          find.byKey(const ValueKey('artifact-animation')),
          'Moon sways, stars twinkle',
        );
        await tester.enterText(
          find.byKey(const ValueKey('artifact-camera')),
          'slow pull-back',
        );
        await tester.tap(find.byKey(const ValueKey('artifact-save')));
        await tester.pumpAndSettle();

        final saved = sceneRepo.updated.single;
        expect(saved.animationPrompt, 'Moon sways, stars twinkle');
        expect(saved.cameraMotion, 'slow pull-back');
        expect(saved.visualPrompt, 'visual 1'); // untouched
        expect(
          sceneRepo.updatedIncludeMedia.single,
          isFalse,
        ); // media is never rewritten by an edit
      },
    );

    testWidgets('"Save & regenerate" needs a first frame to animate from', (
      tester,
    ) async {
      await pump(tester, 'artifacts', [_scene(1)]);
      await tester.tap(find.byKey(const ValueKey('artifact-edit-scene_1')));
      await tester.pumpAndSettle();
      final regen = tester.widget<FilledButton>(
        find.byKey(const ValueKey('artifact-save-regenerate')),
      );
      expect(regen.onPressed, isNull);
    });

    testWidgets('Export: one .srt for everything, no stitching', (
      tester,
    ) async {
      await pump(tester, 'export', [
        _scene(1, lyrics: 'Narrator: Hello moon', seconds: 8),
        _scene(2, lyrics: 'Mimi: Good night', seconds: 6),
      ]);
      expect(find.textContaining('Stitch'), findsNothing);
      expect(find.textContaining('2 captions'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('download-srt')));
      await tester.tap(find.byKey(const ValueKey('download-srt')));
      await tester.pump();
      expect(saver.saved.keys.single, 'the_sleepy_moon_subtitles.srt');
      expect(
        saver.saved.values.single,
        '1\n00:00:00,000 --> 00:00:08,000\nHello moon\n\n'
        '2\n00:00:08,000 --> 00:00:14,000\nGood night\n\n',
      );
    });

    testWidgets('Export: subtitles are disabled when nothing is spoken', (
      tester,
    ) async {
      await pump(tester, 'export', [_scene(1)]);
      final btn = tester.widget<ButtonStyleButton>(
        find.byKey(const ValueKey('download-srt')),
      );
      expect(btn.onPressed, isNull);
    });

    testWidgets(
      'Export: the AI writes the YouTube title, description and tags',
      (tester) async {
        await pump(tester, 'export', [
          _scene(1, lyrics: 'Narrator: Hello moon'),
        ]);
        expect(find.byKey(const ValueKey('youtube-title')), findsNothing);
        await tester.ensureVisible(find.byKey(const ValueKey('write-youtube')));
        await tester.tap(find.byKey(const ValueKey('write-youtube')));
        await tester.pumpAndSettle();

        final req = writer.requests.single;
        expect(req['isShort'], isTrue);
        expect(req['totalSeconds'], 8);
        expect(
          (req['scenes'] as List<YoutubeSceneBrief>).single.text,
          'Hello moon',
        );
        expect(
          tester
              .widget<TextField>(find.byKey(const ValueKey('youtube-title')))
              .controller!
              .text,
          'Sleepy Moon Lullaby for Toddlers',
        );
        expect(
          tester
              .widget<TextField>(find.byKey(const ValueKey('youtube-tags')))
              .controller!
              .text,
          'lullaby, sleepy moon',
        );

        // Edits go into the text file the creator keeps.
        await tester.enterText(
          find.byKey(const ValueKey('youtube-title')),
          'My own title',
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey('download-upload-sheet')),
        );
        await tester.tap(find.byKey(const ValueKey('download-upload-sheet')));
        await tester.pump();
        final sheet = saver.saved['the_sleepy_moon_youtube.txt']!;
        expect(sheet, contains('TITLE\nMy own title'));
        expect(
          sheet,
          contains(
            'A moon that cannot sleep.\nSing along!\n\n#lullaby #toddlers',
          ),
        );
        expect(sheet, contains('TAGS\nlullaby, sleepy moon'));
      },
    );

    testWidgets('Export: a failed AI call says why and keeps the form closed', (
      tester,
    ) async {
      await pump(tester, 'export', [_scene(1, lyrics: 'Narrator: Hello')]);
      writer.result = const Result.err(ServerFailure('Out of credits.'));
      await tester.ensureVisible(find.byKey(const ValueKey('write-youtube')));
      await tester.tap(find.byKey(const ValueKey('write-youtube')));
      await tester.pumpAndSettle();
      expect(find.text('Out of credits.'), findsOneWidget);
      expect(find.byKey(const ValueKey('youtube-title')), findsNothing);
    });

    testWidgets('Export: pick a first frame as the thumbnail and download it', (
      tester,
    ) async {
      await pump(tester, 'export', [
        _scene(1, frame: 'https://x/a.png'),
        _scene(2, frame: 'https://x/b.jpg'),
        _scene(3), // no frame → not offered
      ]);
      expect(find.byKey(const ValueKey('thumb-pick-scene_1')), findsOneWidget);
      expect(find.byKey(const ValueKey('thumb-pick-scene_3')), findsNothing);

      await tester.ensureVisible(
        find.byKey(const ValueKey('thumb-pick-scene_2')),
      );
      await tester.tap(find.byKey(const ValueKey('thumb-pick-scene_2')));
      await tester.pump();
      await tester.enterText(
        find.byKey(const ValueKey('thumbnail-text')),
        'Sleepy moon',
      );
      await tester.pump();
      expect(find.text('SLEEPY MOON'), findsOneWidget); // the overlay preview

      await tester.ensureVisible(
        find.byKey(const ValueKey('download-thumbnail')),
      );
      await tester.tap(find.byKey(const ValueKey('download-thumbnail')));
      await tester.pump();
      final file = downloader.calls.single.single;
      expect(file.url, 'https://x/b.jpg');
      expect(file.filename, 'the_sleepy_moon_thumbnail.jpg');
      expect(file.mimeType, 'image/jpeg');
    });
  });
}
