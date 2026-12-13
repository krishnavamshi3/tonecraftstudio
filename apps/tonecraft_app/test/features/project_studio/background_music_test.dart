import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';
import 'package:tonecraft_app/features/auth/presentation/auth_providers.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_providers.dart';
import 'package:tonecraft_app/features/project_studio/presentation/voiceover_section.dart';

import '../../support/fakes.dart';

Project _project() => Project(
  id: 'proj_abc123',
  ownerId: 'uid-1',
  title: 'Red teddy',
  concept: 'Mimi sorts toys into baskets by colour',
  visualStyle: 'Felt',
  targetAge: 'Toddlers',
  castCharacterIds: const [],
  deliverables: const Deliverables(generate16x9: false, generate9x16: true),
  approvedForGeneration: false,
  sceneCount: 2,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

Scene _scene(int index, {String title = ''}) => Scene(
  id: 'scene_$index',
  projectId: 'proj_abc123',
  ownerId: 'uid-1',
  index: index,
  title: title.isEmpty ? 'Scene $index' : title,
  startSec: 0,
  endSec: 8,
  durationSec: 8,
  lyrics: '',
  sectionType: 'Verse',
  characterIds: const [],
  lipSyncIntensity: 'speaking',
  visualPrompt: '',
  cameraMotion: '',
  isRecommendedShort: false,
  shortReason: '',
  includeInShort: true,
);

class _H {
  final music = FakeMusicRepository();
  final voiceovers = FakeVoiceoverRepository();
  final gen = FakeBackgroundMusicGeneration();
  final writer = FakeMusicPromptWriter();
  final projects = FakeProjectRepository();
  final assembly = FakeAssemblyRepository();

  Future<ProviderContainer> container() async {
    final c = ProviderContainer(
      overrides: [
        authStateProvider.overrideWith((ref) => Stream.value(tUser)),
        musicRepositoryProvider.overrideWithValue(music),
        voiceoverRepositoryProvider.overrideWithValue(voiceovers),
        backgroundMusicGenerationRepositoryProvider.overrideWithValue(gen),
        musicPromptWriterRepositoryProvider.overrideWithValue(writer),
        projectRepositoryProvider.overrideWithValue(projects),
        assemblyRepositoryProvider.overrideWithValue(assembly),
      ],
    );
    addTearDown(c.dispose);
    await c.read(authStateProvider.future);
    return c;
  }
}

void main() {
  group('controller', () {
    test(
      'an empty or oversize prompt is refused before any save or call',
      () async {
        final h = _H();
        final ctl = (await h.container()).read(
          projectStudioControllerProvider.notifier,
        );
        for (final bad in ['   ', 'x' * (kMaxMusicPromptChars + 1)]) {
          final res = await ctl.generateBackgroundMusic(
            project: _project(),
            prompt: bad,
          );
          expect(res, isA<Err<GeneratedBackgroundMusic>>());
          expect(
            (res as Err<GeneratedBackgroundMusic>).failure,
            isA<ValidationFailure>(),
          );
        }
        expect(h.gen.requests, isEmpty);
        expect(h.music.music, isNull);
      },
    );

    test(
      'saves the prompt first, then generates; progress clears on success',
      () async {
        final h = _H();
        final c = await h.container();
        final res = await c
            .read(projectStudioControllerProvider.notifier)
            .generateBackgroundMusic(
              project: _project(),
              prompt: 'Upbeat ukulele',
            );
        expect(res, isA<Ok<GeneratedBackgroundMusic>>());
        expect(h.music.music?.prompt, 'Upbeat ukulele'); // persisted
        expect(h.gen.requests.single['prompt'], 'Upbeat ukulele');
        expect(h.gen.requests.single['force'], false);
        expect(
          c.read(musicRunsProvider),
          isEmpty,
        ); // the live doc shows the result
      },
    );

    test(
      'a failed generation keeps the prompt and shows the reason on the card',
      () async {
        final h = _H()
          ..gen.result = const Result.err(
            ServerFailure('Lyria returned no music.'),
          );
        final c = await h.container();
        await c
            .read(projectStudioControllerProvider.notifier)
            .generateBackgroundMusic(project: _project(), prompt: 'Calm piano');
        expect(h.music.music?.prompt, 'Calm piano'); // nothing typed is lost
        final run = c.read(musicRunsProvider)['proj_abc123'];
        expect(run?.status, FrameRunStatus.failed);
        expect(run?.message, 'Lyria returned no music.');
      },
    );

    test('a failed prompt save stops before any generation', () async {
      final h = _H()
        ..music.saveResult = const Result.err(PermissionFailure('nope'));
      final c = await h.container();
      final res = await c
          .read(projectStudioControllerProvider.notifier)
          .generateBackgroundMusic(project: _project(), prompt: 'Calm piano');
      expect(res, isA<Err<GeneratedBackgroundMusic>>());
      expect(h.gen.requests, isEmpty);
      expect(
        c.read(musicRunsProvider)['proj_abc123']?.status,
        FrameRunStatus.failed,
      );
    });

    test('force is passed through for a deliberate re-make', () async {
      final h = _H();
      final c = await h.container();
      await c
          .read(projectStudioControllerProvider.notifier)
          .generateBackgroundMusic(
            project: _project(),
            prompt: 'Upbeat ukulele',
            force: true,
          );
      expect(h.gen.requests.single['force'], true);
    });

    test('delete is an explicit action on the music doc', () async {
      final h = _H();
      h.music.music = const ProjectMusic(prompt: 'x', url: 'https://x/m.mp3');
      final c = await h.container();
      await c
          .read(projectStudioControllerProvider.notifier)
          .deleteMusic(_project());
      expect(h.music.deleteCalls, 1);
      expect(h.music.music, isNull);
    });
  });

  group('AI prompt writer (controller)', () {
    test('nothing to go on is refused before the AI is called', () async {
      final h = _H();
      final c = await h.container();
      final res = await c
          .read(projectStudioControllerProvider.notifier)
          .writeMusicPrompt(
            project: _project().copyWith(title: '', concept: ''),
            scenes: const [],
          );
      expect(res, isA<Err<WrittenMusicPrompt>>());
      expect(h.writer.requests, isEmpty);
    });

    test(
      'sends every scene with its mood, action and voice-over; flags drafting',
      () async {
        final h = _H();
        final c = await h.container();
        h.writer.gate = Completer<void>();
        final future = c
            .read(projectStudioControllerProvider.notifier)
            .writeMusicPrompt(
              project: _project(),
              scenes: [
                _scene(1, title: 'One'),
                _scene(2, title: 'Two'),
              ],
              voiceovers: const {
                'scene_2': SceneVoiceover(
                  sceneId: 'scene_2',
                  script: 'Narrator: Hi',
                ),
              },
            );
        await Future<void>.delayed(Duration.zero);
        expect(c.read(musicDraftingProvider), {'proj_abc123'});
        h.writer.gate!.complete();
        final res = await future;
        expect(res, isA<Ok<WrittenMusicPrompt>>());
        expect(c.read(musicDraftingProvider), isEmpty); // cleared
        final sent =
            h.writer.requests.single['scenes']! as List<MusicSceneBrief>;
        expect(sent.map((s) => s.voiceover), ['', 'Narrator: Hi']);
        expect(sent.map((s) => s.title), ['One', 'Two']);
      },
    );

    test(
      'drafting is cleared and the failure returned when the AI fails',
      () async {
        final h = _H()
          ..writer.result = const Result.err(ServerFailure('Model down.'));
        final c = await h.container();
        final res = await c
            .read(projectStudioControllerProvider.notifier)
            .writeMusicPrompt(project: _project(), scenes: [_scene(1)]);
        expect((res as Err<WrittenMusicPrompt>).failure.message, 'Model down.');
        expect(c.read(musicDraftingProvider), isEmpty);
        expect(
          h.music.music,
          isNull,
        ); // nothing saved by the controller call itself
      },
    );
  });

  group('export mix', () {
    test(
      'voiceoverMixInputs lists only scenes that have audio, in timeline order',
      () {
        final scenes = [_scene(1), _scene(2), _scene(3)];
        final vos = {
          'scene_3': const SceneVoiceover(
            sceneId: 'scene_3',
            url: 'https://v/3.mp3',
            durationSec: 5.5,
          ),
          'scene_1': const SceneVoiceover(
            sceneId: 'scene_1',
            url: 'https://v/1.mp3',
            durationSec: 7,
          ),
          // a script with no audio yet is not mixed
          'scene_2': const SceneVoiceover(
            sceneId: 'scene_2',
            script: 'Narrator: Hi',
          ),
        };
        final mix = voiceoverMixInputs(scenes, vos);
        expect(mix.map((v) => v.sceneId), ['scene_1', 'scene_3']);
        expect(mix.map((v) => v.durationSec), [7, 5.5]);
        expect(mix.first.url, 'https://v/1.mp3');
      },
    );

    test('assembleVideo forwards the voice-overs and music url', () async {
      final h = _H();
      final c = await h.container();
      await c
          .read(projectStudioControllerProvider.notifier)
          .assembleVideo(
            project: _project().copyWith(
              audio: const AudioAsset(
                id: 'a',
                filename: 's.mp3',
                originalName: 's.mp3',
                url: 'https://store/song.mp3',
                durationSec: 24,
                mimeType: 'audio/mpeg',
              ),
            ),
            scenes: [_scene(1)],
            aspectRatio: '9:16',
            voiceovers: const [
              AssemblyVoiceover(
                sceneId: 'scene_1',
                url: 'https://v/1.mp3',
                durationSec: 6,
              ),
            ],
            musicUrl: 'https://store/music.mp3',
          );
      expect(h.assembly.lastVoiceovers.single.sceneId, 'scene_1');
      expect(h.assembly.lastMusicUrl, 'https://store/music.mp3');
    });
  });

  group('MusicCard', () {
    Future<_H> pump(
      WidgetTester tester, {
      ProjectMusic? music,
      List<Scene> scenes = const [],
      Map<String, String> voiceoverScripts = const {},
      void Function(_H h)? arrange,
    }) async {
      final h = _H()..music.music = music;
      h.voiceovers.scripts.addAll(voiceoverScripts);
      arrange?.call(h);
      final c = await h.container();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: MusicCard(
                  project: _project(),
                  scenes: scenes,
                  busy: false,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      return h;
    }

    String field(WidgetTester tester) => tester
        .widget<TextField>(find.byKey(const ValueKey('music-prompt')))
        .controller!
        .text;

    bool enabled(WidgetTester tester, String key) =>
        tester.widget<ButtonStyleButton>(find.byKey(ValueKey(key))).onPressed !=
        null;

    const aiBrief = 'AI brief: playful ukulele, 110 BPM, bright hook.';

    testWidgets(
      'with no scenes nothing is drafted on open; the AI button writes from the concept',
      (tester) async {
        final h = await pump(tester);
        expect(h.writer.requests, isEmpty); // not billed for an empty timeline
        expect(field(tester), isEmpty);
        expect(enabled(tester, 'music-generate'), isFalse);
        expect(find.byKey(const ValueKey('music-basis')), findsNothing);
        expect(
          find.textContaining('Write with AI · ≈1 credit'),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey('music-draft')));
        await tester.pump();
        await tester.pump();
        expect(
          h.writer.requests.single['concept'],
          contains('Mimi sorts toys'),
        );
        expect(field(tester), aiBrief);
        expect(enabled(tester, 'music-generate'), isTrue);
        expect(find.text('≈ $kMusicCredits credits'), findsOneWidget);
      },
    );

    testWidgets(
      'opens with the AI having read every scene and voice-over, and saves its draft',
      (tester) async {
        final scenes = [
          for (var i = 1; i <= 3; i++) _scene(i, title: 'Beat $i'),
        ];
        final h = await pump(
          tester,
          scenes: scenes,
          voiceoverScripts: {
            'scene_1': 'Narrator: Hello there',
            'scene_2': 'Narrator: Wait for it',
          },
        );
        await tester.pump();
        await tester.pump();

        // The writer got ALL the scenes in order, with each voice-over.
        final sent =
            h.writer.requests.single['scenes']! as List<MusicSceneBrief>;
        expect(sent.map((s) => s.index), [1, 2, 3]);
        expect(sent.map((s) => s.title), ['Beat 1', 'Beat 2', 'Beat 3']);
        expect(sent.map((s) => s.voiceover), [
          'Narrator: Hello there',
          'Narrator: Wait for it',
          '',
        ]);
        expect(sent.map((s) => s.durationSec), [8, 8, 8]);

        // Its text is what the creator sees, already saved (so a reopen won't
        // draft and bill again); nothing was generated.
        expect(field(tester), aiBrief);
        expect(h.music.music?.prompt, aiBrief);
        expect(h.gen.requests, isEmpty);
        expect(
          tester.widget<Text>(find.byKey(const ValueKey('music-basis'))).data,
          'Drafted from your 3 scenes and 2 voice-overs (24s) — edit it freely.',
        );
        expect(enabled(tester, 'music-generate'), isTrue);
        expect(
          find.byKey(const ValueKey('music-save')),
          findsNothing,
        ); // synced
      },
    );

    testWidgets('shows progress while the AI writes and locks the field', (
      tester,
    ) async {
      final h = await pump(
        tester,
        scenes: [_scene(1)],
        arrange: (h) => h.writer.gate = Completer<void>(),
      );
      await tester.pump();
      expect(
        find.text('Writing the music prompt from your scenes and voice-overs…'),
        findsOneWidget,
      );
      expect(enabled(tester, 'music-generate'), isFalse);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('music-prompt')))
            .enabled,
        isFalse,
      );
      h.writer.gate!.complete();
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('Writing the music prompt'), findsNothing);
      expect(field(tester), aiBrief);
    });

    testWidgets('anything typed while the AI is writing is never replaced', (
      tester,
    ) async {
      // The field locks during the call, but a draft that lands after the creator
      // has text (e.g. restored from the stream) must still not overwrite it.
      final h = await pump(
        tester,
        scenes: [_scene(1)],
        arrange: (h) => h.writer.gate = Completer<void>(),
      );
      await tester.pump();
      (tester
                  .widget<TextField>(find.byKey(const ValueKey('music-prompt')))
                  .controller!)
              .text =
          'My own words';
      h.writer.gate!.complete();
      await tester.pump();
      await tester.pump();
      expect(field(tester), 'My own words');
    });

    testWidgets(
      'if the AI is unavailable, a basic free draft is used and the reason shown',
      (tester) async {
        final h = await pump(
          tester,
          scenes: [
            _scene(1, title: 'Puzzled'),
            _scene(2, title: 'Mischief'),
          ],
          arrange: (h) => h.writer.result = const Result.err(
            ServerFailure('Not enough credits.'),
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(field(tester), contains('puzzled → mischief'));
        expect(field(tester), contains('about 16 seconds'));
        expect(
          find.textContaining(
            'The AI draft was unavailable (Not enough credits.)',
          ),
          findsOneWidget,
        );
        expect(h.music.music, isNull); // the basic draft is not saved
        expect(enabled(tester, 'music-generate'), isTrue); // still usable
      },
    );

    testWidgets(
      'a stored prompt is never overwritten and the AI is not called',
      (tester) async {
        final h = await pump(
          tester,
          scenes: [_scene(1), _scene(2)],
          music: const ProjectMusic(prompt: 'My own prompt'),
        );
        await tester.pump();
        expect(field(tester), 'My own prompt');
        expect(h.writer.requests, isEmpty);
      },
    );

    testWidgets(
      'rewriting asks first; cancel keeps the text and costs nothing',
      (tester) async {
        final h = await pump(
          tester,
          scenes: [_scene(1)],
          music: const ProjectMusic(prompt: 'My own prompt'),
        );
        await tester.pump();
        expect(
          find.textContaining('Rewrite with AI · ≈1 credit'),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey('music-draft')));
        await tester.pumpAndSettle();
        expect(find.text('Rewrite the prompt with AI?'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(h.writer.requests, isEmpty);
        expect(field(tester), 'My own prompt');

        await tester.tap(find.byKey(const ValueKey('music-draft')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.widgetWithText(FilledButton, 'Rewrite'),
          ),
        );
        await tester.pumpAndSettle();
        expect(h.writer.requests.length, 1);
        expect(field(tester), aiBrief);
        expect(h.music.music?.prompt, aiBrief);
      },
    );

    testWidgets(
      'a failed explicit rewrite leaves the text alone and says why',
      (tester) async {
        await pump(
          tester,
          scenes: [_scene(1)],
          music: const ProjectMusic(prompt: 'My own prompt'),
          arrange: (h) =>
              h.writer.result = const Result.err(ServerFailure('Model down.')),
        );
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('music-draft')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.widgetWithText(FilledButton, 'Rewrite'),
          ),
        );
        await tester.pumpAndSettle();
        expect(field(tester), 'My own prompt');
        expect(find.text('Model down.'), findsOneWidget); // toast
      },
    );

    testWidgets(
      'generating sends the prompt and shows no stale banner afterwards',
      (tester) async {
        final h = await pump(tester);
        await tester.enterText(
          find.byKey(const ValueKey('music-prompt')),
          'Upbeat ukulele',
        );
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('music-generate')));
        await tester.pump();
        await tester.pump();
        expect(h.gen.requests.single['prompt'], 'Upbeat ukulele');
        expect(find.text('Making the music…'), findsNothing);
      },
    );

    testWidgets('a failure is shown on the card with a retry', (tester) async {
      final h = _H()..music.music = null;
      h.gen.result = const Result.err(
        ServerFailure('Lyria returned no music.'),
      );
      final c = await h.container();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: MusicCard(
                  project: _project(),
                  scenes: const [],
                  busy: false,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.enterText(
        find.byKey(const ValueKey('music-prompt')),
        'Calm piano',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('music-generate')));
      await tester.pump();
      await tester.pump();
      expect(
        find.textContaining('Failed: Lyria returned no music.'),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('a track that exists offers play and a confirmed re-make', (
      tester,
    ) async {
      final h = await pump(
        tester,
        music: const ProjectMusic(
          prompt: 'Upbeat ukulele',
          url: 'https://x/m.mp3',
          status: 'ready',
          durationSec: 30,
          text: 'Upbeat ukulele',
        ),
      );
      expect(field(tester), 'Upbeat ukulele'); // follows the stored prompt
      expect(find.byKey(const ValueKey('music-play')), findsOneWidget);
      expect(find.text('Make new music'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('music-generate')));
      await tester.pumpAndSettle();
      expect(find.text('Make new music?'), findsOneWidget); // asks first
      expect(h.gen.requests, isEmpty);
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(FilledButton, 'Make new music'),
        ),
      );
      await tester.pumpAndSettle();
      expect(h.gen.requests.single['force'], true);
    });

    testWidgets('an edited prompt flags the track as out of date', (
      tester,
    ) async {
      await pump(
        tester,
        music: const ProjectMusic(
          prompt: 'Calm piano',
          url: 'https://x/m.mp3',
          status: 'ready',
          text: 'Upbeat ukulele',
        ),
      );
      expect(
        find.textContaining('prompt changed since this track'),
        findsOneWidget,
      );
    });
  });
}
