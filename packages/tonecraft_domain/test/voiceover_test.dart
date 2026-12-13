import 'package:test/test.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

Scene _scene(String lyrics) => Scene(
  id: 'scene_1',
  projectId: 'p',
  ownerId: 'u',
  index: 1,
  title: 't',
  startSec: 0,
  endSec: 8,
  durationSec: 8,
  lyrics: lyrics,
  sectionType: 'Verse',
  characterIds: const [],
  lipSyncIntensity: 'speaking',
  visualPrompt: '',
  cameraMotion: '',
  isRecommendedShort: false,
  shortReason: '',
  includeInShort: false,
);

void main() {
  group('parseVoiceover', () {
    test('reads speaker, optional style and text', () {
      final p = parseVoiceover(
        'Narrator: Wait! Put it: right.\n\nmimi [excited]: Yay!\nFather: Well done.',
        ['Mimi', 'Father'],
      );
      expect(p.isValid, isTrue);
      expect(p.lines, [
        const SpeechLine('Narrator', 'Wait! Put it: right.'),
        const SpeechLine('Mimi', 'Yay!', 'excited'),
        const SpeechLine('Father', 'Well done.'),
      ]);
      expect(p.speakers, ['Narrator', 'Mimi', 'Father']);
    });

    test('a line with no speaker is an error, never guessed', () {
      final p = parseVoiceover('Narrator: Hi\njust words', ['Mimi']);
      expect(p.error, contains('Line 2 has no speaker'));
    });

    test('an unknown speaker names the valid ones', () {
      final p = parseVoiceover('Grandma: Hello', ['Mimi']);
      expect(p.error, contains('"Grandma" is not in this scene'));
      expect(p.error, contains('Mimi'));
      expect(p.error, contains('Narrator'));
    });

    test('empty, oversize and too-many-speakers scripts are rejected', () {
      expect(parseVoiceover('  \n', const []).isValid, isFalse);
      expect(parseVoiceover('x' * 2001, const []).isValid, isFalse);
      final six = [for (var i = 0; i < 6; i++) 'S$i'];
      final p = parseVoiceover([for (final n in six) '$n: hi'].join('\n'), six);
      expect(p.error, contains('at most 5'));
    });
  });

  test('canonicalVoiceover matches the server format', () {
    final p = parseVoiceover('mimi [excited]: Yay!\nNARRATOR: Done.', ['Mimi']);
    expect(
      canonicalVoiceover(p.lines),
      'Mimi [excited]: Yay!\nNarrator: Done.',
    );
  });

  group('draftVoiceoverScript', () {
    test(
      'takes only the narrator lines (on-camera speech stays in the clip)',
      () {
        final s = _scene(
          'Narrator: It is cleanup time.\nMimi: Uh-oh!\nnarrator: Let us help.',
        );
        expect(
          draftVoiceoverScript(s),
          'Narrator: It is cleanup time.\nNarrator: Let us help.',
        );
      },
    );

    test('is empty when the scene has no narrator line', () {
      expect(draftVoiceoverScript(_scene('Mimi: Hi')), '');
    });
  });

  group('projectVoiceCast', () {
    test('gives every speaker a distinct, stable voice; choices win', () {
      final cast = projectVoiceCast(
        ['Narrator', 'Mimi', 'Father'],
        chosen: {'mimi': 'Fenrir'},
      );
      expect(cast['Mimi'], 'Fenrir');
      expect(cast.values.toSet().length, 3);
      expect(cast.values.every(kVoices.contains), isTrue);
      // Stable: the same inputs give the same cast.
      expect(
        projectVoiceCast(
          ['Narrator', 'Mimi', 'Father'],
          chosen: {'mimi': 'Fenrir'},
        ),
        cast,
      );
    });

    test(
      'ignores an invalid chosen voice and repeats beyond five speakers',
      () {
        final names = [for (var i = 0; i < 7; i++) 'S$i'];
        final cast = projectVoiceCast(names, chosen: {'S0': 'Nope'});
        expect(cast.length, 7);
        expect(cast.values.every(kVoices.contains), isTrue);
      },
    );
  });

  group('SceneVoiceover', () {
    final now = DateTime(2026, 12, 13, 12);
    test('generating is live only while fresh', () {
      final fresh = SceneVoiceover(
        sceneId: 's',
        status: 'generating',
        updatedAt: now.subtract(const Duration(minutes: 2)),
      );
      final stale = SceneVoiceover(
        sceneId: 's',
        status: 'generating',
        updatedAt: now.subtract(const Duration(minutes: 20)),
      );
      expect(fresh.isGenerating(now: now), isTrue);
      expect(stale.isGenerating(now: now), isFalse);
    });

    test('outdated when the script no longer matches the audio', () {
      const v = SceneVoiceover(
        sceneId: 's',
        script: 'Narrator: New words.',
        url: 'https://x/a.mp3',
        status: 'ready',
        text: 'Narrator: Old words.',
      );
      expect(v.isOutdated(const []), isTrue);
      expect(
        const SceneVoiceover(
          sceneId: 's',
          script: 'narrator: Same.',
          url: 'https://x/a.mp3',
          status: 'ready',
          text: 'Narrator: Same.',
        ).isOutdated(const []),
        isFalse,
      );
    });
  });
}
