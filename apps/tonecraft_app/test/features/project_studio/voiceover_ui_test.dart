import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';
import 'package:tonecraft_app/features/auth/presentation/auth_providers.dart';
import 'package:tonecraft_app/features/character_vault/presentation/character_providers.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_providers.dart';
import 'package:tonecraft_app/features/project_studio/presentation/voiceover_section.dart';

import '../../support/fakes.dart';

Project _project() => Project(
  id: 'proj_abc123',
  ownerId: 'uid-1',
  title: 'Mimi',
  concept: '',
  visualStyle: 'Felt',
  targetAge: 'Toddlers',
  castCharacterIds: const ['char_mimi', 'char_father'],
  deliverables: const Deliverables(generate16x9: false, generate9x16: true),
  approvedForGeneration: false,
  sceneCount: 2,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

Character _char(String id, String name) => Character(
  id: id,
  ownerId: 'uid-1',
  name: name,
  source: CharacterSource.uploaded,
  styleDna: '',
  lipSyncStyle: '',
  accentColor: '#2563EB',
  images: const [
    CharacterImage(url: 'https://img/x.png', view: CharacterImageView.main),
  ],
  usedInProjects: 0,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

Scene _scene({
  String id = 'scene_1',
  int index = 1,
  String lyrics = 'Narrator: It is cleanup time.\nMimi: Uh-oh!',
}) => Scene(
  id: id,
  projectId: 'proj_abc123',
  ownerId: 'uid-1',
  index: index,
  title: 'Scene $index',
  startSec: 0,
  endSec: 8,
  durationSec: 8,
  lyrics: lyrics,
  sectionType: 'Verse',
  characterIds: const ['char_mimi', 'char_father'],
  lipSyncIntensity: 'speaking',
  visualPrompt: 'A room. Mood: playful.',
  cameraMotion: '',
  isRecommendedShort: false,
  shortReason: '',
  includeInShort: false,
);

class _H {
  _H({this.voiceovers = const {}});
  final Map<String, SceneVoiceover> voiceovers;
  final store = FakeVoiceoverRepository();
  final gen = FakeSceneVoiceoverGeneration();
  final projects = FakeProjectRepository();

  Future<ProviderContainer> pump(WidgetTester tester, Widget child) async {
    final container = ProviderContainer(
      overrides: [
        authStateProvider.overrideWith((ref) => Stream.value(tUser)),
        voiceoverRepositoryProvider.overrideWithValue(store),
        sceneVoiceoverGenerationRepositoryProvider.overrideWithValue(gen),
        projectRepositoryProvider.overrideWithValue(projects),
        voiceoversStreamProvider.overrideWith(
          (ref, id) => Stream.value(voiceovers),
        ),
        charactersStreamProvider.overrideWith(
          (ref) => Stream.value([
            _char('char_mimi', 'Mimi'),
            _char('char_father', 'Father'),
          ]),
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    return container;
  }
}

void main() {
  Widget box({bool busy = false, Scene? scene}) => SceneVoiceoverBox(
    scene: scene ?? _scene(),
    project: _project(),
    busy: busy,
  );

  testWidgets(
    'offers the scene cast + Narrator as speakers and drafts from narrator lines',
    (tester) async {
      final h = _H();
      await h.pump(tester, box());
      for (final n in ['Narrator', 'Mimi', 'Father']) {
        expect(
          find.byKey(ValueKey('voiceover-speaker-scene_1-$n')),
          findsOneWidget,
        );
      }
      // Generate is disabled until there is a valid script.
      final gen = find.byKey(const ValueKey('voiceover-generate-scene_1'));
      expect(tester.widget<ButtonStyleButton>(gen).onPressed, isNull);

      await tester.tap(find.byKey(const ValueKey('voiceover-draft-scene_1')));
      await tester.pump();
      final field = tester.widget<TextField>(
        find.byKey(const ValueKey('voiceover-script-scene_1')),
      );
      expect(field.controller!.text, 'Narrator: It is cleanup time.');
      expect(tester.widget<ButtonStyleButton>(gen).onPressed, isNotNull);
      expect(find.text('≈ 2 credits'), findsOneWidget);
    },
  );

  testWidgets('tapping a speaker chip starts a new attributed line', (
    tester,
  ) async {
    final h = _H();
    await h.pump(tester, box());
    await tester.tap(
      find.byKey(const ValueKey('voiceover-speaker-scene_1-Mimi')),
    );
    await tester.pump();
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('voiceover-script-scene_1')),
    );
    expect(field.controller!.text, 'Mimi: ');
  });

  testWidgets('an unknown speaker shows the problem and blocks generation', (
    tester,
  ) async {
    final h = _H();
    await h.pump(tester, box());
    await tester.enterText(
      find.byKey(const ValueKey('voiceover-script-scene_1')),
      'Grandma: Hello',
    );
    await tester.pump();
    expect(
      find.textContaining('"Grandma" is not in this scene'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<ButtonStyleButton>(
            find.byKey(const ValueKey('voiceover-generate-scene_1')),
          )
          .onPressed,
      isNull,
    );
    expect(h.gen.requests, isEmpty);
  });

  testWidgets('a line with no speaker is rejected, not guessed', (
    tester,
  ) async {
    final h = _H();
    await h.pump(tester, box());
    await tester.enterText(
      find.byKey(const ValueKey('voiceover-script-scene_1')),
      'Narrator: Hi\njust words',
    );
    await tester.pump();
    expect(find.textContaining('Line 2 has no speaker'), findsOneWidget);
  });

  testWidgets(
    'each speaker gets its own distinct voice picker; multi-speaker costs 4',
    (tester) async {
      final h = _H();
      await h.pump(tester, box());
      await tester.enterText(
        find.byKey(const ValueKey('voiceover-script-scene_1')),
        'Narrator: Wait!\nMimi [excited]: Yay!\nFather: Well done.',
      );
      await tester.pump();
      for (final n in ['Narrator', 'Mimi', 'Father']) {
        expect(
          find.byKey(ValueKey('voiceover-voice-scene_1-$n')),
          findsOneWidget,
        );
      }
      expect(find.text('≈ 4 credits'), findsOneWidget);
    },
  );

  testWidgets(
    'Generate saves + sends the script; the result is the server-written doc',
    (tester) async {
      final h = _H();
      await h.pump(tester, box());
      await tester.enterText(
        find.byKey(const ValueKey('voiceover-script-scene_1')),
        'Narrator: Wait!\nMimi: Yay!',
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey('voiceover-generate-scene_1')),
      );
      await tester.pumpAndSettle();
      expect(h.store.scripts['scene_1'], 'Narrator: Wait!\nMimi: Yay!');
      final sent = h.gen.requests.single;
      expect(sent['script'], 'Narrator: Wait!\nMimi: Yay!');
      expect(sent['cast'], ['Mimi', 'Father']);
      expect(sent['force'], false);
    },
  );

  testWidgets('a failed run shows its reason on the card', (tester) async {
    final h = _H();
    final c = await h.pump(tester, box());
    c.read(voiceoverRunsProvider.notifier).state = {
      'scene_1': const FrameRun(
        FrameRunStatus.failed,
        tier: 'voiceover',
        message: 'Voice-over TTS returned no audio.',
      ),
    };
    await tester.pump();
    expect(
      find.textContaining('Failed: Voice-over TTS returned no audio.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'a ready voice-over shows Play + duration; an overrun and a changed script warn',
    (tester) async {
      final h = _H(
        voiceovers: const {
          'scene_1': SceneVoiceover(
            sceneId: 'scene_1',
            script: 'Narrator: Brand new words.',
            url: 'https://x/v.mp3',
            status: 'ready',
            durationSec: 11.2,
            text: 'Narrator: Old words.',
          ),
        },
      );
      await h.pump(tester, box());
      expect(
        find.byKey(const ValueKey('voiceover-play-scene_1')),
        findsOneWidget,
      );
      expect(find.text('Play · 11.2s'), findsOneWidget);
      expect(
        find.textContaining('script changed since this was voiced'),
        findsOneWidget,
      );
      expect(
        find.textContaining('voice-over is 11.2s but the clip is 8s'),
        findsOneWidget,
      );
      // Edited script => offered as "Generate" (the server regenerates), not a forced re-render.
      expect(find.text('Generate voice-over'), findsOneWidget);
    },
  );

  testWidgets('an up-to-date voice-over offers a (confirmed) re-render', (
    tester,
  ) async {
    final h = _H(
      voiceovers: const {
        'scene_1': SceneVoiceover(
          sceneId: 'scene_1',
          script: 'Narrator: Same.',
          url: 'https://x/v.mp3',
          status: 'ready',
          durationSec: 3,
          text: 'Narrator: Same.',
        ),
      },
    );
    await h.pump(tester, box());
    expect(find.text('Re-render voice-over'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('voiceover-generate-scene_1')));
    await tester.pumpAndSettle();
    expect(find.text('Re-render this voice-over?'), findsOneWidget);
    expect(h.gen.requests, isEmpty); // nothing happens until confirmed
    await tester.tap(find.text('Re-render'));
    await tester.pumpAndSettle();
    expect(h.gen.requests.single['force'], true);
  });

  group('batch bar', () {
    Widget bar(List<Scene> scenes) =>
        VoiceoverBatchBar(project: _project(), scenes: scenes, busy: false);

    testWidgets('counts scripts to draft and voice-overs to generate', (
      tester,
    ) async {
      final h = _H(
        voiceovers: const {
          'scene_2': SceneVoiceover(
            sceneId: 'scene_2',
            script: 'Narrator: Two.',
          ),
        },
      );
      await h.pump(
        tester,
        bar([
          _scene(), // narrator line, no script -> draftable
          _scene(
            id: 'scene_2',
            index: 2,
          ), // has a script, no audio -> remaining
        ]),
      );
      expect(find.text('Draft 1 script(s)'), findsOneWidget);
      expect(find.text('Generate 1 remaining voice-over(s)'), findsOneWidget);
    });

    testWidgets('is idle when everything is drafted and voiced', (
      tester,
    ) async {
      final h = _H(
        voiceovers: const {
          'scene_1': SceneVoiceover(
            sceneId: 'scene_1',
            script: 'Narrator: Done.',
            url: 'https://x/1.mp3',
            status: 'ready',
            text: 'Narrator: Done.',
          ),
        },
      );
      await h.pump(tester, bar([_scene()]));
      expect(find.text('Scripts drafted'), findsOneWidget);
      expect(find.text('No voice-overs to generate'), findsOneWidget);
      expect(
        tester
            .widget<ButtonStyleButton>(
              find.byKey(const ValueKey('voiceover-generate-all')),
            )
            .onPressed,
        isNull,
      );
    });
  });

  test('voice-overs are part of the Shorts flow only', () {
    expect(voiceoverEnabled(_project()), isTrue);
    expect(
      voiceoverEnabled(_project().copyWith(deliverables: const Deliverables())),
      isFalse,
    );
  });
}
