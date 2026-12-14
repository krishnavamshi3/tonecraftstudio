import 'package:test/test.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

Scene _scene(
  String id,
  int start,
  int dur, {
  String lyrics = '',
  String? clip,
}) => Scene(
  id: id,
  projectId: 'p',
  ownerId: 'u',
  index: 1,
  title: 't',
  startSec: start,
  endSec: start + dur,
  durationSec: dur,
  lyrics: lyrics,
  sectionType: 'Verse',
  characterIds: const [],
  lipSyncIntensity: 'action_response',
  visualPrompt: '',
  cameraMotion: '',
  isRecommendedShort: false,
  shortReason: '',
  includeInShort: false,
  clip9x16Url: clip,
);

SceneVoiceover _vo(String id, double? sec, {bool audio = true}) =>
    SceneVoiceover(
      sceneId: id,
      url: audio ? 'https://x/a.mp3' : null,
      status: audio ? 'ready' : 'idle',
      durationSec: sec,
    );

void main() {
  group('lyrics rows', () {
    test('parse speaker, optional delivery cue and text', () {
      final a = parseLyricsRow('Narrator: The moon yawned.')!;
      expect(
        (a.speaker, a.cue, a.text),
        ('Narrator', null, 'The moon yawned.'),
      );
      expect(a.isNarrator, isTrue);

      final b = parseLyricsRow(
        'Mimi [whispering, curious]: Good night: moon!',
      )!;
      expect(b.speaker, 'Mimi');
      expect(b.cue, 'whispering, curious');
      expect(b.text, 'Good night: moon!');
      expect(b.isNarrator, isFalse);
    });

    test('rows without a speaker or text are skipped', () {
      expect(parseLyricsRow('no colon here'), isNull);
      expect(parseLyricsRow('Narrator:   '), isNull);
      expect(parseLyricsRow(': text'), isNull);
    });

    test('format is the inverse of parse', () {
      expect(formatLyricsRow('Mimi', 'Hi', cue: 'warm'), 'Mimi [warm]: Hi');
      expect(formatLyricsRow('Mimi', 'Hi'), 'Mimi: Hi');
      expect(formatLyricsRow('Mimi', 'Hi', cue: ' '), 'Mimi: Hi');
    });
  });

  group('delivery cues reach the voice-over draft', () {
    test('a script scene keeps its cue in the lyrics', () {
      final scenes = scenesFromScript(
        projectId: 'p',
        ownerId: 'u',
        characterIdsByName: const {},
        scenes: const [
          ScriptScene(
            number: 1,
            title: 'Moonrise',
            durationSec: 8,
            mood: 'calm',
            characters: ['Luna'],
            camera: 'slow push-in',
            dialogue: [
              ScriptDialogue(
                speaker: 'Narrator',
                text: 'The moon yawned.',
                delivery: 'warm, slow',
              ),
              ScriptDialogue(speaker: 'Luna', text: 'Good night!'),
            ],
          ),
        ],
      );
      expect(
        scenes.single.lyrics,
        'Narrator [warm, slow]: The moon yawned.\nLuna: Good night!',
      );
      // Only the narrator's line is drafted, and its cue becomes the style.
      expect(
        draftVoiceoverScript(scenes.single),
        'Narrator [warm, slow]: The moon yawned.',
      );
      final parsed = parseVoiceover(draftVoiceoverScript(scenes.single), []);
      expect(parsed.isValid, isTrue);
      expect(parsed.lines.single.style, 'warm, slow');
    });

    test(
      'animation prompt still treats a cued narrator row as the narrator',
      () {
        final s = _scene(
          'a',
          0,
          8,
          lyrics: 'Narrator [warm]: The moon yawned.',
        );
        expect(animationPromptForScene(s), contains('Narrator voice-over'));
      },
    );
  });

  continuityTests();

  group('fitting scenes to the narration', () {
    test('clip length holds the speech plus a tail, within 3–15 s', () {
      expect(fittedDurationSec(1), 3);
      expect(fittedDurationSec(6.2), 7); // 6.8 s -> 7
      expect(fittedDurationSec(8), 9);
      expect(fittedDurationSec(30), 15);
    });

    test('only scenes with audio are listed; never shortened', () {
      final scenes = [
        _scene('a', 0, 12),
        _scene('b', 12, 6),
        _scene('c', 18, 6),
      ];
      final fits = planSceneFits(scenes, {
        'a': _vo('a', 5), // far shorter than the 12 s scene
        'b': _vo('b', 8.2), // longer than 6 s
        'c': _vo('c', null, audio: false),
      });
      expect(fits.map((f) => f.scene.id), ['a', 'b']);
      expect(fits[0].overruns, isFalse);
      expect(fits[0].neededSec, 12);
      expect(fits[1].overruns, isTrue);
      expect(fits[1].neededSec, 9);
      expect(fits[1].fixable, isTrue);
    });

    test('scenes with a clip are locked; huge narration is too long', () {
      final scenes = [
        _scene('a', 0, 6, clip: 'https://x/c.mp4'),
        _scene('b', 6, 6),
      ];
      final fits = planSceneFits(scenes, {'a': _vo('a', 8), 'b': _vo('b', 16)});
      expect(fits[0].overruns && fits[0].locked, isTrue);
      expect(fits[0].fixable, isFalse);
      expect(fits[1].tooLongForOneClip, isTrue);
      expect(fits[1].fixable, isFalse);
      expect(applySceneFits(scenes, fits), isEmpty);
    });

    test('lengthening one scene shifts every later scene', () {
      final scenes = [_scene('a', 0, 6), _scene('b', 6, 6), _scene('c', 12, 6)];
      final fits = planSceneFits(scenes, {'a': _vo('a', 8.2)}); // needs 9 s
      final changed = applySceneFits(scenes, fits);
      expect(changed.map((s) => s.id), ['a', 'b', 'c']);
      expect(
        (changed[0].startSec, changed[0].endSec, changed[0].durationSec),
        (0, 9, 9),
      );
      expect(
        (changed[1].startSec, changed[1].endSec, changed[1].durationSec),
        (9, 15, 6),
      );
      expect(
        (changed[2].startSec, changed[2].endSec, changed[2].durationSec),
        (15, 21, 6),
      );
    });
  });
}

ScriptScene _script(
  int n, {
  String enter = '',
  String exit = '',
  String transition = '',
  double dur = 8,
}) => ScriptScene(
  number: n,
  title: 'S$n',
  durationSec: dur,
  mood: 'calm',
  characters: const ['Luna'],
  camera: 'slow push-in',
  enter: enter,
  exit: exit,
  transition: transition,
  actions: [
    ScriptAction(character: 'Luna', action: 'waves', startSec: 0, endSec: dur),
  ],
);

void continuityTests() {
  group('continuity from the script', () {
    List<Scene> build(List<ScriptScene> s) => scenesFromScript(
      projectId: 'p',
      ownerId: 'u',
      characterIdsByName: const {},
      scenes: s,
    );

    test('opening and closing frames bracket the action beats', () {
      final scenes = build([
        _script(1, enter: 'Luna at the gate, smiling', exit: 'Luna kneels'),
      ]);
      final p = scenes.single.animationPrompt;
      expect(p, contains('Opening frame: Luna at the gate, smiling.'));
      expect(p, contains('Closing frame: Luna kneels.'));
      expect(p.indexOf('Opening frame'), lessThan(p.indexOf('0–8s')));
      expect(p.indexOf('0–8s'), lessThan(p.indexOf('Closing frame')));
    });

    test('a continuous hand-off extends the previous clip (<= 10 s)', () {
      final scenes = build([
        _script(1, exit: 'Luna kneels', transition: 'continuous'),
        _script(2, enter: 'Luna kneels', transition: 'cut'),
        _script(3, enter: 'x'),
      ]);
      expect(scenes[0].extendPreviousScene, isFalse);
      expect(scenes[1].extendPreviousScene, isTrue);
      // The extended clip starts where the last one ended: no opening frame.
      expect(scenes[1].animationPrompt, isNot(contains('Opening frame')));
      // After a cut the next scene is a fresh shot with its own opening.
      expect(scenes[2].extendPreviousScene, isFalse);
      expect(scenes[2].animationPrompt, contains('Opening frame: x.'));
    });

    test('a scene longer than 10 s cannot extend, even after continuous', () {
      final scenes = build([
        _script(1, transition: 'continuous'),
        _script(2, dur: 12, enter: 'Luna waves'),
      ]);
      expect(scenes[1].extendPreviousScene, isFalse);
      expect(scenes[1].animationPrompt, contains('Opening frame'));
    });

    test('an extending scene can only be lengthened to 10 s', () {
      final scenes = build([
        _script(1, transition: 'continuous'),
        _script(2, dur: 6),
      ]);
      final fits = planSceneFits(scenes, {'scene_2': _vo('scene_2', 10.5)});
      expect(fits.single.tooLongForOneClip, isTrue); // 11.1 s > 10 s
      final ok = planSceneFits(scenes, {'scene_2': _vo('scene_2', 8.2)});
      expect(ok.single.neededSec, 9);
      expect(ok.single.fixable, isTrue);
    });
  });
}
