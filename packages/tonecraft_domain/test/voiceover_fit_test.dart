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
