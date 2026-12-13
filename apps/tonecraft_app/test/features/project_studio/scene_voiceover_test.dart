import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';
import 'package:tonecraft_app/features/auth/presentation/auth_providers.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_providers.dart';

import '../../support/fakes.dart';

Project _project({Map<String, String> voiceCast = const {}}) => Project(
  id: 'proj_abc123',
  ownerId: 'uid-1',
  title: 'Mimi',
  concept: '',
  visualStyle: 'Felt',
  targetAge: 'Toddlers',
  castCharacterIds: const ['char_mimi', 'char_father'],
  voiceCast: voiceCast,
  deliverables: const Deliverables(),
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

final _mimi = _char('char_mimi', 'Mimi');
final _father = _char('char_father', 'Father');

Scene _scene({
  String id = 'scene_1',
  int index = 1,
  String lyrics = 'Narrator: Wait!\nMimi: Yay!',
  List<String> characterIds = const ['char_mimi', 'char_father'],
  String visualPrompt = 'A room. Mood: joyful, celebratory.',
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
  characterIds: characterIds,
  lipSyncIntensity: 'speaking',
  visualPrompt: visualPrompt,
  cameraMotion: '',
  isRecommendedShort: false,
  shortReason: '',
  includeInShort: false,
);

class _Setup {
  _Setup() {
    c = ProviderContainer(
      overrides: [
        authStateProvider.overrideWith((ref) => Stream.value(tUser)),
        voiceoverRepositoryProvider.overrideWithValue(store),
        sceneVoiceoverGenerationRepositoryProvider.overrideWithValue(gen),
        projectRepositoryProvider.overrideWithValue(projects),
      ],
    );
  }
  final store = FakeVoiceoverRepository();
  final gen = FakeSceneVoiceoverGeneration();
  final projects = FakeProjectRepository();
  late final ProviderContainer c;

  ProjectStudioController get ctl =>
      c.read(projectStudioControllerProvider.notifier);
}

Future<_Setup> _setup() async {
  final s = _Setup();
  addTearDown(s.c.dispose);
  await s.c.read(authStateProvider.future);
  return s;
}

void main() {
  const script =
      'Narrator: Wait! Let us put it in the right place!\n'
      'Mimi [excited]: Yay! Red goes in the red basket!\n'
      'Father: Well done, Mimi.';

  test('an unknown speaker is refused before any save, call or run', () async {
    final s = await _setup();
    final res = await s.ctl.generateSceneVoiceover(
      project: _project(),
      scene: _scene(),
      script: 'Grandma: Hello',
      characters: [_mimi, _father],
    );
    expect(res, isA<Err<GeneratedSceneVoiceover>>());
    final failure = (res as Err<GeneratedSceneVoiceover>).failure;
    expect(failure, isA<ValidationFailure>());
    expect(failure.message, contains('Grandma'));
    expect(s.gen.requests, isEmpty);
    expect(s.store.scripts, isEmpty);
    expect(s.c.read(voiceoverRunsProvider), isEmpty);
  });

  test(
    'saves the script, then sends the scene cast, distinct voices and mood',
    () async {
      final s = await _setup();
      final res = await s.ctl.generateSceneVoiceover(
        project: _project(voiceCast: const {'Mimi': 'Fenrir'}),
        scene: _scene(),
        script: script,
        characters: [_mimi, _father],
      );
      expect(res, isA<Ok<GeneratedSceneVoiceover>>());
      expect(s.store.scripts['scene_1'], script); // persisted first
      final sent = s.gen.requests.single;
      expect(sent['cast'], ['Mimi', 'Father']);
      expect(sent['mood'], 'joyful, celebratory');
      expect(sent['sceneDurationSec'], 8);
      final voices = sent['voices']! as Map<String, String>;
      expect(voices.keys, ['Narrator', 'Mimi', 'Father']);
      expect(voices['Mimi'], 'Fenrir'); // the creator's pick
      expect(voices.values.toSet().length, 3); // distinct
      // The live doc shows the result, so nothing lingers as "running".
      expect(s.c.read(voiceoverRunsProvider), isEmpty);
    },
  );

  test('a character keeps the same voice in every scene', () async {
    final s = await _setup();
    final project = _project();
    final a = voicesForScene(
      project,
      _scene(),
      [_mimi, _father],
      ['Narrator', 'Mimi'],
    );
    final b = voicesForScene(
      project,
      _scene(id: 'scene_2', index: 2),
      [_mimi, _father],
      ['Mimi', 'Father'],
    );
    expect(a['Mimi'], b['Mimi']);
    expect(b['Mimi'], isNot(b['Father']));
    expect(s, isNotNull);
  });

  test(
    'a failed generation keeps the script and shows the reason on the scene',
    () async {
      final s = await _setup();
      s.gen.result = const Result.err(
        ServerFailure('Voice-over TTS returned no audio.'),
      );
      final res = await s.ctl.generateSceneVoiceover(
        project: _project(),
        scene: _scene(),
        script: script,
        characters: [_mimi, _father],
      );
      expect(res, isA<Err<GeneratedSceneVoiceover>>());
      expect(s.store.scripts['scene_1'], script); // nothing typed is lost
      final run = s.c.read(voiceoverRunsProvider)['scene_1']!;
      expect(run.status, FrameRunStatus.failed);
      expect(run.message, contains('no audio'));
    },
  );

  test('force is forwarded for a deliberate re-render', () async {
    final s = await _setup();
    await s.ctl.generateSceneVoiceover(
      project: _project(),
      scene: _scene(),
      script: 'Narrator: Hi',
      force: true,
    );
    expect(s.gen.requests.single['force'], true);
  });

  test(
    'setSpeakerVoice remembers the pick on the project (case-insensitive)',
    () async {
      final s = await _setup();
      final res = await s.ctl.setSpeakerVoice(
        _project(voiceCast: const {'mimi': 'Puck'}),
        'Mimi',
        'Zephyr',
      );
      expect(res, isA<Ok<Project>>());
      expect(s.projects.updated.single.voiceCast, {'Mimi': 'Zephyr'});
    },
  );

  group('batch', () {
    test(
      'draft-all only fills scenes with no script that have narrator lines',
      () async {
        final s = await _setup();
        final res = await s.ctl.draftAllVoiceoverScripts(
          scenes: [
            _scene(), // narrator line -> drafted
            _scene(id: 'scene_2', index: 2, lyrics: 'Mimi: Hi'), // no narrator
            _scene(
              id: 'scene_3',
              index: 3,
              lyrics: 'Narrator: Hello',
            ), // has script
          ],
          voiceovers: const {
            'scene_3': SceneVoiceover(
              sceneId: 'scene_3',
              script: 'Narrator: Mine',
            ),
          },
        );
        expect((res as Ok<int>).value, 1);
        expect(s.store.scripts, {'scene_1': 'Narrator: Wait!'});
      },
    );

    test(
      'generate-remaining skips voiced, scriptless and invalid scenes',
      () async {
        final s = await _setup();
        final scenes = [
          _scene(),
          _scene(id: 'scene_2', index: 2),
          _scene(id: 'scene_3', index: 3),
          _scene(id: 'scene_4', index: 4),
        ];
        final res = await s.ctl.generateRemainingVoiceovers(
          project: _project(),
          scenes: scenes,
          allCharacters: [_mimi, _father],
          voiceovers: const {
            // needs voicing
            'scene_1': SceneVoiceover(
              sceneId: 'scene_1',
              script: 'Narrator: One.',
            ),
            // already voiced from this exact script
            'scene_2': SceneVoiceover(
              sceneId: 'scene_2',
              script: 'Narrator: Two.',
              url: 'https://x/2.mp3',
              status: 'ready',
              text: 'Narrator: Two.',
            ),
            // invalid speaker
            'scene_3': SceneVoiceover(
              sceneId: 'scene_3',
              script: 'Grandma: Hi',
            ),
            // scene_4 has no voiceover doc at all
          },
        );
        final out = (res as Ok<BatchFrameOutcome>).value;
        expect((out.total, out.done, out.failed), (1, 1, 0));
        expect(s.gen.requests.map((r) => r['sceneId']), ['scene_1']);
      },
    );

    test(
      'an edited script is regenerated; a budget stop ends the run',
      () async {
        final s = await _setup();
        s.gen.result = const Result.err(BudgetFailure('Out of credits.'));
        final res = await s.ctl.generateRemainingVoiceovers(
          project: _project(),
          scenes: [
            _scene(),
            _scene(id: 'scene_2', index: 2),
          ],
          allCharacters: [_mimi, _father],
          voiceovers: const {
            'scene_1': SceneVoiceover(
              sceneId: 'scene_1',
              script: 'Narrator: New words.',
              url: 'https://x/1.mp3',
              status: 'ready',
              text: 'Narrator: Old words.',
            ),
            'scene_2': SceneVoiceover(
              sceneId: 'scene_2',
              script: 'Narrator: Two.',
            ),
          },
        );
        final out = (res as Ok<BatchFrameOutcome>).value;
        expect(out.total, 2);
        expect(out.failed, 1); // stopped after the first
        expect(out.stoppedReason, contains('credits'));
        expect(s.gen.requests.length, 1);
        expect(
          s.c.read(voiceoverRunsProvider)['scene_2'],
          isNull,
        ); // no longer queued
      },
    );
  });

  test('deleting a voice-over is an explicit action on the store', () async {
    final s = await _setup();
    s.store.scripts['scene_1'] = 'Narrator: x';
    await s.ctl.deleteVoiceover(_scene());
    expect(s.store.deletedScenes, ['scene_1']);
  });
}
