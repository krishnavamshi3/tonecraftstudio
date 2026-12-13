import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_app/features/auth/presentation/auth_providers.dart';
import 'package:tonecraft_app/features/character_vault/presentation/character_providers.dart';
import 'package:tonecraft_app/features/project_studio/presentation/ideation_session.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_providers.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_steps.dart';
import 'package:tonecraft_app/features/project_studio/presentation/story_steps.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../support/fakes.dart';

const _script = '''Type: storyscript
Version: 1
Title: The Sleepy Moon
Cast: Luna, Milo

[Scene 1: Moonrise]
Duration: 12
Mood: calm
Characters: Luna, Milo
Camera: slow push-in
Dialogue:
Narrator: The moon yawned.
Luna: "Good night, moon!"
Action:
Luna: waves up [0-4]
''';

Character _char(String id, String name) => Character(
  id: id,
  ownerId: 'uid-1',
  name: name,
  source: CharacterSource.uploaded,
  styleDna: 'x',
  lipSyncStyle: '',
  accentColor: '#2563EB',
  images: const [],
  usedInProjects: 0,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

Project _p({
  ProjectType? type = ProjectType.shortStory,
  String? script,
  List<String> cast = const [],
}) => Project(
  id: 'p1',
  ownerId: 'uid-1',
  title: 'T',
  concept: '',
  visualStyle: 's',
  targetAge: 'a',
  castCharacterIds: cast,
  deliverables: const Deliverables(),
  approvedForGeneration: false,
  sceneCount: 0,
  projectType: type,
  scriptText: script,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

const _scene = ScriptScene(
  number: 1,
  title: 'Moonrise',
  durationSec: 11.5,
  mood: 'calm',
  setting: 'A meadow',
  characters: ['Luna', 'Milo'],
  camera: 'slow push-in',
  audio: 'ukulele',
  dialogue: [
    ScriptDialogue(speaker: 'Narrator', text: 'The moon yawned.'),
    ScriptDialogue(speaker: 'Luna', text: 'Good night, moon!'),
  ],
  actions: [
    ScriptAction(character: 'Luna', action: 'waves up', startSec: 0, endSec: 4),
  ],
);

void main() {
  group('story flow steps', () {
    test('cast comes first; no transcript step; script needs TCS', () {
      final prog = ProjectProgress(_p());
      expect(prog.steps, [
        ProjectStep.cast,
        ProjectStep.script,
        ProjectStep.scenes,
        ProjectStep.artifacts,
        ProjectStep.export,
      ]);
      expect(prog.current, ProjectStep.cast);
      expect(prog.isEnabled(ProjectStep.script), isFalse);

      final cast = ProjectProgress(_p(cast: ['c1'], script: 'legacy text'));
      expect(cast.isDone(ProjectStep.script), isFalse); // old format
      expect(cast.current, ProjectStep.script);

      final ok = ProjectProgress(_p(cast: ['c1'], script: _script));
      expect(ok.isDone(ProjectStep.script), isTrue);
      expect(ok.current, ProjectStep.scenes);
      expect(ok.title(ProjectStep.scenes), 'Scenes');
    });

    test('songs and legacy projects are unaffected', () {
      expect(ProjectProgress(_p(type: ProjectType.rhyme)).storyFlow, isFalse);
      expect(ProjectProgress(_p(type: null)).steps.first, ProjectStep.script);
    });
  });

  group('collapseToGroups', () {
    const groups = {
      'grp_ab': ['a', 'b', 'c'],
      'grp_de': ['d', 'e'],
    };

    test('leaves scenes of up to 4 characters individual', () {
      expect(collapseToGroups(['a', 'b', 'c', 'd'], groups), [
        'a',
        'b',
        'c',
        'd',
      ]);
    });

    test('swaps members for the group once over 4, keeping order', () {
      expect(collapseToGroups(['x', 'a', 'b', 'c', 'd'], groups), [
        'x',
        'grp_ab',
        'd',
      ]);
    });

    test('uses several groups until the scene fits', () {
      expect(collapseToGroups(['a', 'b', 'c', 'd', 'e', 'x', 'y'], groups), [
        'grp_ab',
        'grp_de',
        'x',
        'y',
      ]);
    });

    test('never swaps one-for-one and stops when no group helps', () {
      expect(collapseToGroups(['a', 'p', 'q', 'r', 's'], groups), [
        'a',
        'p',
        'q',
        'r',
        's',
      ]);
    });

    test('a group named in the script absorbs its members', () {
      expect(collapseToGroups(['a', 'grp_ab', 'x'], groups), ['grp_ab', 'x']);
    });
  });

  test('scenesFromScript attaches a group when a scene has > 4 characters', () {
    final scenes = scenesFromScript(
      projectId: 'p1',
      ownerId: 'u1',
      scenes: [
        const ScriptScene(
          number: 1,
          title: 'Party',
          durationSec: 8,
          mood: 'happy',
          characters: ['A', 'B', 'C', 'D', 'E'],
          camera: 'wide',
        ),
      ],
      characterIdsByName: {for (final n in 'abcde'.split('')) n: n},
      groups: {
        'grp': ['a', 'b', 'c'],
      },
    );
    expect(scenes.single.characterIds, ['grp', 'd', 'e']);
  });

  test('scenesFromScript maps durations, cast, speech, audio and camera', () {
    final scenes = scenesFromScript(
      projectId: 'p1',
      ownerId: 'u1',
      scenes: [
        _scene,
        const ScriptScene(
          number: 2,
          title: 'Silence',
          durationSec: 6,
          mood: 'quiet',
          characters: ['Milo'],
          camera: 'wide',
          dialogue: [ScriptDialogue(speaker: 'Narrator', text: 'Shh.')],
        ),
      ],
      characterIdsByName: {'luna': 'c1', 'milo': 'c2'},
    );
    final a = scenes[0];
    expect(a.durationSec, 12); // 11.5 rounds up so no speech is cut
    expect((a.startSec, a.endSec), (0, 12));
    expect(a.characterIds, ['c1', 'c2']);
    expect(a.lipSyncIntensity, 'speaking');
    expect(a.singingCharacterId, 'c1');
    expect(a.lyrics, 'Narrator: The moon yawned.\nLuna: Good night, moon!');
    expect(a.visualPrompt, contains('Luna waves up (0–4s)'));
    expect(a.visualPrompt, contains('A meadow'));
    expect(a.ideationNotes, contains('Audio: ukulele'));
    expect(a.cameraMotion, 'slow push-in');
    expect(a.sectionType, 'Intro');

    final b = scenes[1];
    expect((b.startSec, b.endSec), (12, 18)); // contiguous timeline
    expect(b.lipSyncIntensity, 'action_response'); // narration only
    expect(b.singingCharacterId, isNull);
    expect(b.sectionType, 'Outro');
  });

  test('isTcsText only accepts the versioned storyscript format', () {
    expect(isTcsText(_script), isTrue);
    expect(isTcsText('Type: lyric\nVersion: 1'), isFalse);
    expect(isTcsText('Type: storyscript\nTitle: x'), isFalse);
  });

  group('controller', () {
    late FakeProjectRepository repo;
    late FakeSceneRepository scenes;
    late FakeFormatValidationRepository fmt;
    late FakeAssemblyRepository assembly;
    late ProviderContainer c;

    setUp(() async {
      repo = FakeProjectRepository();
      scenes = FakeSceneRepository();
      fmt = FakeFormatValidationRepository();
      assembly = FakeAssemblyRepository();
      c = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(tUser)),
          projectRepositoryProvider.overrideWithValue(repo),
          sceneRepositoryProvider.overrideWithValue(scenes),
          voiceoverRepositoryProvider.overrideWithValue(
            FakeVoiceoverRepository(),
          ),
          formatValidationRepositoryProvider.overrideWithValue(fmt),
          assemblyRepositoryProvider.overrideWithValue(assembly),
        ],
      );
      addTearDown(c.dispose);
      await c.read(authStateProvider.future);
    });

    final cast = [_char('c1', 'Luna'), _char('c2', 'Milo')];

    test('saveScript saves only a valid script', () async {
      final ctl = c.read(projectStudioControllerProvider.notifier);
      fmt.report = const FormatReport(
        valid: false,
        issues: [
          FormatIssue(line: 9, message: "Scene 1: unknown character 'Zed'"),
        ],
      );
      final bad = await ctl.saveScript(_p(), 'x', cast);
      expect(bad.isOk, isTrue);
      expect(repo.updated, isEmpty);

      fmt.report = const FormatReport(valid: true);
      await ctl.saveScript(_p(), '  $_script  ', cast);
      expect(repo.updated.single.scriptText, _script.trim());
    });

    test('buildScenesFromScript persists scenes and sceneCount', () async {
      fmt.report = const FormatReport(valid: true, scenes: [_scene]);
      final r = await c
          .read(projectStudioControllerProvider.notifier)
          .buildScenesFromScript(
            project: _p(cast: ['c1', 'c2'], script: _script),
            cast: cast,
          );
      expect(r.isOk, isTrue);
      expect(scenes.replaced.single.single.characterIds, ['c1', 'c2']);
      expect(repo.updated.single.sceneCount, 1);
    });

    test('buildScenesFromScript resolves characters named by @Tag', () async {
      // The validator reports tagged characters as the bare tag ('MimiKitchen').
      fmt.report = const FormatReport(
        valid: true,
        scenes: [
          ScriptScene(
            number: 1,
            title: 'Bake',
            durationSec: 8,
            mood: 'warm',
            setting: '',
            characters: ['Luna', 'MiloChef'],
            camera: 'wide',
            audio: '',
            dialogue: [],
            actions: [],
          ),
        ],
      );
      final tagged = [
        _char('c1', 'Luna'),
        _char('c2', 'Milo – Chef'), // tag @MiloChef
      ];
      final r = await c
          .read(projectStudioControllerProvider.notifier)
          .buildScenesFromScript(
            project: _p(cast: ['c1', 'c2'], script: _script),
            cast: tagged,
          );
      expect(r.isOk, isTrue);
      expect(scenes.replaced.single.single.characterIds, ['c1', 'c2']);
    });

    test(
      'buildScenesFromScript refuses an invalid or missing script',
      () async {
        final ctl = c.read(projectStudioControllerProvider.notifier);
        expect(
          (await ctl.buildScenesFromScript(project: _p(), cast: cast)).isErr,
          isTrue,
        );
        fmt.report = const FormatReport(
          valid: false,
          issues: [FormatIssue(line: 3, message: 'bad')],
        );
        final r = await ctl.buildScenesFromScript(
          project: _p(script: _script),
          cast: cast,
        );
        expect(r.isErr, isTrue);
        expect(scenes.replaced, isEmpty);
      },
    );

    test('story export keeps clip audio and needs no master track', () async {
      final r = await c
          .read(projectStudioControllerProvider.notifier)
          .assembleVideo(
            project: _p(cast: ['c1'], script: _script),
            scenes: scenesFromScript(
              projectId: 'p1',
              ownerId: 'u1',
              scenes: [_scene],
              characterIdsByName: const {'luna': 'c1'},
            ),
            aspectRatio: '16:9',
          );
      expect(r.isOk, isTrue);
      expect(assembly.lastUseClipAudio, isTrue);
      expect(assembly.lastAudioUrl, '');
    });
  });

  group('StoryScriptStep', () {
    Widget host(
      Project p,
      List<Character> chars, {
      FakeScriptGenerationRepository? gen,
      FakeTextFileSaver? saver,
    }) => ProviderScope(
      overrides: [
        projectRepositoryProvider.overrideWithValue(FakeProjectRepository()),
        formatValidationRepositoryProvider.overrideWithValue(
          FakeFormatValidationRepository(),
        ),
        if (gen != null)
          scriptGenerationRepositoryProvider.overrideWithValue(gen),
        if (saver != null) textFileSaverProvider.overrideWithValue(saver),
        charactersStreamProvider.overrideWith((ref) => Stream.value(chars)),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StoryScriptStep(project: p, busy: false),
          ),
        ),
      ),
    );

    final twoChars = [_char('c1', 'Luna'), _char('c2', 'Milo')];

    testWidgets(
      'Ideate is the default: thoughts box + Generate, no editor yet',
      (tester) async {
        await tester.pumpWidget(host(_p(cast: ['c1']), twoChars));
        await tester.pump();
        expect(find.widgetWithText(ChoiceChip, 'Ideate'), findsOneWidget);
        expect(find.widgetWithText(ChoiceChip, 'Manual'), findsOneWidget);
        expect(
          tester
              .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Ideate'))
              .selected,
          isTrue,
        );
        expect(find.text('Generate script'), findsOneWidget);
        expect(find.text('Review & edit the script'), findsNothing);
        expect(find.text('Done'), findsNothing);
        expect(find.text('Upload script file'), findsNothing);
      },
    );

    testWidgets('tapping a cast chip tags the character in the notes', (
      tester,
    ) async {
      await tester.pumpWidget(host(_p(cast: ['c1', 'c2']), twoChars));
      await tester.pump();
      await tester.tap(find.widgetWithText(ActionChip, '@Luna'));
      await tester.tap(find.widgetWithText(ActionChip, '@Milo'));
      await tester.pump();
      final notes = tester.widget<TextField>(
        find.widgetWithText(
          TextField,
          'Your thoughts on the script (optional)',
        ),
      );
      expect(notes.controller!.text, '@Luna @Milo ');
    });

    testWidgets(
      'Generate sends the notes + project cast, then shows the draft',
      (tester) async {
        final gen = FakeScriptGenerationRepository(
          result: const Result.ok(
            GeneratedScript(
              scriptText: _script,
              docType: 'storyscript',
              modelUsed: 'fake',
              creditsUsed: 1,
            ),
          ),
        );
        await tester.pumpWidget(host(_p(cast: ['c1']), twoChars, gen: gen));
        await tester.pump();
        await tester.enterText(
          find.widgetWithText(
            TextField,
            'Your thoughts on the script (optional)',
          ),
          '@Luna is shy',
        );
        await tester.tap(find.text('Generate script'));
        await tester.pumpAndSettle();

        expect(gen.lastUserNotes, '@Luna is shy');
        expect(gen.lastCurrentScript, isNull); // a fresh draft, not a revision
        expect(gen.lastCast.map((c) => c.name), ['Luna']); // c1 only
        expect(find.text('Review & edit the script'), findsOneWidget);
        expect(find.text('Done'), findsOneWidget);
        // The revise box takes over: no second first-draft input or generate.
        expect(find.text('Generate a new draft'), findsNothing);
        expect(find.text('Generate script'), findsNothing);
        expect(
          find.widgetWithText(
            TextField,
            'Your thoughts on the script (optional)',
          ),
          findsNothing,
        );
      },
    );

    testWidgets('revise sends the current script + changes + project cast', (
      tester,
    ) async {
      final gen = FakeScriptGenerationRepository();
      await tester.pumpWidget(
        host(
          _p(cast: ['c1'], script: _script),
          twoChars,
          gen: gen,
        ),
      );
      await tester.pump();
      OutlinedButton revise() =>
          tester.widget(find.widgetWithText(OutlinedButton, 'Revise with AI'));
      expect(revise().onPressed, isNull); // needs a change description

      await tester.enterText(
        find.widgetWithText(TextField, 'Ask AI to change the script'),
        'make scene 2 funnier',
      );
      await tester.pump();
      await tester.ensureVisible(find.text('Revise with AI'));
      await tester.tap(find.text('Revise with AI'));
      await tester.pumpAndSettle();

      expect(gen.docTypes, ['storyscript']);
      expect(gen.lastUserNotes, 'make scene 2 funnier');
      expect(gen.lastCurrentScript, _script.trim());
      expect(gen.lastCast.map((c) => c.name), ['Luna']);
    });

    testWidgets('Manual: download template + upload, no AI controls', (
      tester,
    ) async {
      final saver = FakeTextFileSaver();
      await tester.pumpWidget(host(_p(cast: ['c1']), twoChars, saver: saver));
      await tester.pump();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Manual'));
      await tester.pump();

      expect(find.text('Generate script'), findsNothing);
      expect(find.text('Upload script file'), findsOneWidget);
      await tester.tap(find.text('Download template (.txt)'));
      await tester.pumpAndSettle();

      final file = saver.saved['tonecraft-script-template.txt'];
      expect(file, isNotNull);
      expect(isTcsText(file!), isTrue);
      expect(file, contains('Cast: Luna')); // uses the project's real cast
    });

    testWidgets('asks to cast characters first', (tester) async {
      await tester.pumpWidget(host(_p(), const []));
      expect(find.textContaining('Cast your characters first'), findsOneWidget);
    });

    testWidgets(
      'Done is only enabled for an edited script; check is on demand',
      (tester) async {
        await tester.pumpWidget(
          host(_p(cast: ['c1'], script: _script), [_char('c1', 'Luna')]),
        );
        await tester.pump();
        // Saved and unchanged: nothing to save.
        expect(
          tester
              .widget<FilledButton>(find.widgetWithText(FilledButton, 'Saved'))
              .onPressed,
          isNull,
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Review & edit the script'),
          _script.replaceFirst('Moonrise', 'Sunrise'),
        );
        await tester.pump();
        expect(
          tester
              .widget<FilledButton>(find.widgetWithText(FilledButton, 'Done'))
              .onPressed,
          isNotNull,
        );
        await tester.ensureVisible(find.text('Check script'));
        await tester.tap(find.text('Check script'));
        await tester.pumpAndSettle();
        expect(find.textContaining('✓ Valid'), findsOneWidget);
      },
    );
  });

  group('ideation rounds', () {
    test('session counts rounds, exhausts at the cap, and compacts', () {
      final s = IdeationSession();
      expect(s.exhausted, isFalse);
      for (var i = 0; i < kMaxIdeationRounds; i++) {
        s.record('change $i');
      }
      expect(kMaxIdeationRounds, 10);
      expect(s.exhausted, isTrue);
      expect(s.remaining, 0);
      s.compact();
      expect(s.exhausted, isFalse);
      expect(s.rounds, 0);
      expect(s.windows, 2);
      expect(s.carried, hasLength(10));
      s.reset();
      expect(s.windows, 1);
      expect(s.carried, isEmpty);
    });

    testWidgets('10 rounds then compact opens a fresh window', (tester) async {
      tester.view.physicalSize = const Size(1000, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final gen = FakeScriptGenerationRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            projectRepositoryProvider.overrideWithValue(
              FakeProjectRepository(),
            ),
            formatValidationRepositoryProvider.overrideWithValue(
              FakeFormatValidationRepository(),
            ),
            scriptGenerationRepositoryProvider.overrideWithValue(gen),
            charactersStreamProvider.overrideWith(
              (ref) => Stream.value([_char('c1', 'Luna')]),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: StoryScriptStep(
                  project: _p(cast: ['c1'], script: _script),
                  busy: false,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final changeBox = find.widgetWithText(
        TextField,
        'Ask AI to change the script',
      );
      for (var i = 1; i <= kMaxIdeationRounds; i++) {
        await tester.enterText(changeBox, 'tweak $i');
        await tester.pump();
        await tester.tap(find.text('Revise with AI'));
        await tester.pumpAndSettle();
      }
      expect(gen.docTypes, hasLength(10));
      // Budget spent: no more revising, a compact prompt instead.
      expect(changeBox, findsNothing);
      expect(find.text('Revise with AI'), findsNothing);
      expect(
        find.textContaining('used all 10 ideation rounds'),
        findsOneWidget,
      );

      await tester.tap(find.text('Compact & start new ideation'));
      await tester.pumpAndSettle();
      expect(changeBox, findsOneWidget);
      expect(find.textContaining('Window 2'), findsOneWidget);
      // The latest script is still the starting point of the new window.
      await tester.enterText(changeBox, 'one more');
      await tester.pump();
      await tester.tap(find.text('Revise with AI'));
      await tester.pumpAndSettle();
      expect(gen.docTypes, hasLength(11));
      expect(gen.lastCurrentScript, isNotNull);
      expect(find.textContaining('9 of 10 rounds left'), findsOneWidget);
    });
  });

  test('storyScriptTemplate uses the real cast and is TCS', () {
    final t = storyScriptTemplate('Moon', ['Luna', 'Milo']);
    expect(isTcsText(t), isTrue);
    expect(t, contains('Cast: Luna, Milo'));
    expect(t, contains('Characters: Luna, Milo'));
  });
}
