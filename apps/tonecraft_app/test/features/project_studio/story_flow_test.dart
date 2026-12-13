import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_app/features/auth/presentation/auth_providers.dart';
import 'package:tonecraft_app/features/character_vault/presentation/character_providers.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_providers.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_steps.dart';
import 'package:tonecraft_app/features/project_studio/presentation/story_steps.dart';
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
      expect(ok.title(ProjectStep.scenes), 'Scenes & video');
    });

    test('songs and legacy projects are unaffected', () {
      expect(ProjectProgress(_p(type: ProjectType.rhyme)).storyFlow, isFalse);
      expect(ProjectProgress(_p(type: null)).steps.first, ProjectStep.script);
    });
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
    Widget host(Project p, List<Character> chars) => ProviderScope(
      overrides: [
        projectRepositoryProvider.overrideWithValue(FakeProjectRepository()),
        formatValidationRepositoryProvider.overrideWithValue(
          FakeFormatValidationRepository(),
        ),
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

    testWidgets('re-ideate sends the current script + changes + project cast', (
      tester,
    ) async {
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
              (ref) => Stream.value([_char('c1', 'Luna'), _char('c2', 'Milo')]),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: StoryScriptStep(project: _p(cast: ['c1']), busy: false),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      // No script yet: no change box / re-ideate button.
      expect(find.text('Re-ideate with changes'), findsNothing);

      await tester.enterText(find.byType(TextField).first, _script);
      await tester.pump();
      OutlinedButton reideate() => tester.widget(
        find.widgetWithText(OutlinedButton, 'Re-ideate with changes'),
      );
      expect(reideate().onPressed, isNull); // needs a change description

      await tester.enterText(
        find.widgetWithText(TextField, 'Ask AI to change the script'),
        'make scene 2 funnier',
      );
      await tester.pump();
      await tester.ensureVisible(find.text('Re-ideate with changes'));
      await tester.tap(find.text('Re-ideate with changes'));
      await tester.pumpAndSettle();

      expect(gen.docTypes, ['storyscript']);
      expect(gen.lastUserNotes, 'make scene 2 funnier');
      expect(gen.lastCurrentScript, _script.trim());
      // Cast comes from the characters added to the project (c1 only).
      expect(gen.lastCast.map((c) => c.name), ['Luna']);
    });

    testWidgets('asks to cast characters first', (tester) async {
      await tester.pumpWidget(host(_p(), const []));
      expect(find.textContaining('Cast your characters first'), findsOneWidget);
    });

    testWidgets('only enables save after typing, and checks on demand', (
      tester,
    ) async {
      await tester.pumpWidget(host(_p(cast: ['c1']), [_char('c1', 'Luna')]));
      await tester.pump();
      FilledButton save() =>
          tester.widget(find.widgetWithText(FilledButton, 'Validate & save'));
      expect(save().onPressed, isNull);
      await tester.enterText(find.byType(TextField), _script);
      await tester.pump();
      expect(save().onPressed, isNotNull);
      await tester.ensureVisible(find.text('Check script'));
      await tester.tap(find.text('Check script'));
      await tester.pumpAndSettle();
      expect(find.textContaining('✓ Valid'), findsOneWidget);
    });
  });

  test('storyScriptTemplate uses the real cast and is TCS', () {
    final t = storyScriptTemplate('Moon', ['Luna', 'Milo']);
    expect(isTcsText(t), isTrue);
    expect(t, contains('Cast: Luna, Milo'));
    expect(t, contains('Characters: Luna, Milo'));
  });
}
