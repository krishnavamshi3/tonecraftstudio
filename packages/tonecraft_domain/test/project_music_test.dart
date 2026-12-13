import 'package:test/test.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

Scene scene(
  int i,
  String title, {
  String visualPrompt = '',
  int durationSec = 8,
}) => Scene(
  id: 'scene_$i',
  projectId: 'p1',
  ownerId: 'u1',
  index: i,
  title: title,
  startSec: 0,
  endSec: 8,
  durationSec: durationSec,
  lyrics: '',
  sectionType: 'Verse',
  characterIds: const [],
  lipSyncIntensity: 'speaking',
  visualPrompt: visualPrompt,
  cameraMotion: '',
  isRecommendedShort: false,
  shortReason: '',
  includeInShort: false,
);

void main() {
  group('draftMusicPrompt', () {
    test('uses the concept, scene beats, audience and style', () {
      final p = draftMusicPrompt(
        title: 'Red teddy',
        concept: 'Mimi sorts toys into baskets by colour',
        visualStyle: 'soft 3D cartoon',
        targetAge: 'toddlers',
        scenes: [
          scene(1, 'Puzzled'),
          scene(2, 'Mischief'),
          scene(3, 'Sparkle'),
        ],
      );
      expect(p, contains('Mimi sorts toys into baskets by colour'));
      expect(
        p,
        contains('puzzled → mischief → sparkle'),
      ); // titles when no mood
      expect(p, contains('about 24 seconds'));
      expect(p, contains('for toddlers'));
      expect(p, contains('soft 3D cartoon'));
      expect(p, contains('melodic hook'));
    });

    test('falls back to the title and skips what is missing', () {
      final p = draftMusicPrompt(
        title: 'Red teddy',
        concept: '  ',
        visualStyle: '',
        targetAge: '',
        scenes: const [],
      );
      expect(p, contains('about: Red teddy.'));
      expect(p, isNot(contains('emotional arc')));
      expect(p, isNot(contains('Match the look')));
    });

    test('never exceeds what the server accepts', () {
      final p = draftMusicPrompt(
        title: 't',
        concept: 'x' * 5000,
        visualStyle: 'y' * 5000,
        targetAge: 'z' * 5000,
        scenes: [for (var i = 0; i < 30; i++) scene(i, 'w' * 200)],
      );
      expect(p.length, lessThanOrEqualTo(kMaxMusicPromptChars));
    });
  });

  group('draftMusicPrompt from the whole timeline', () {
    String draft(
      List<Scene> scenes, [
      Map<String, SceneVoiceover> vos = const {},
    ]) => draftMusicPrompt(
      title: 'Red teddy',
      concept: 'Mimi sorts toys',
      visualStyle: '',
      targetAge: 'toddlers',
      scenes: scenes,
      voiceovers: vos,
    );

    test('follows every scene mood in order, collapsing repeats', () {
      final p = draft([
        scene(1, 'a', visualPrompt: 'A room. Mood: puzzled, curious.'),
        scene(2, 'b', visualPrompt: 'A room. Mood: puzzled, curious.'),
        scene(3, 'c', visualPrompt: 'A room. Mood: mischievous.'),
        scene(4, 'd', visualPrompt: 'A room. Mood: joyful, celebratory.'),
      ]);
      expect(
        p,
        contains('puzzled, curious → mischievous → joyful, celebratory'),
      );
    });

    test('a long timeline is thinned evenly, keeping first and last', () {
      final p = draft([
        for (var i = 1; i <= 20; i++)
          scene(i, 't$i', visualPrompt: 'Mood: mood$i.'),
      ]);
      final arc = RegExp(
        r'arc: ([^.]+)\.',
      ).firstMatch(p)!.group(1)!.split(' → ');
      expect(arc.length, 8);
      expect(arc.first, 'mood1');
      expect(arc.last, 'mood20');
    });

    test('dense narration asks for a steady, light bed', () {
      final scenes = [scene(1, 'a'), scene(2, 'b')];
      final words = List.filled(30, 'word').join(' ');
      final p = draft(scenes, {
        'scene_1': SceneVoiceover(
          sceneId: 'scene_1',
          script: 'Narrator: $words',
        ),
        'scene_2': SceneVoiceover(
          sceneId: 'scene_2',
          script: 'Narrator: $words',
        ),
      });
      expect(p, contains('dense and nearly continuous'));
      expect(p, contains('stay out of the narrator'));
    });

    test('sparse narration leaves room for the melody', () {
      final p = draft(
        [scene(1, 'a')],
        {
          'scene_1': const SceneVoiceover(
            sceneId: 'scene_1',
            script: 'Narrator: Hello there',
          ),
        },
      );
      expect(p, contains('voice-over is sparse'));
    });

    test('characters speaking and delivery styles are picked up', () {
      final p = draft(
        [scene(1, 'a')],
        {
          'scene_1': const SceneVoiceover(
            sceneId: 'scene_1',
            script:
                'Narrator: Wait! Let us put it in the right place now\n'
                'Mimi [excited]: Yay! Red goes in the red basket\n'
                'Father [warm]: Well done Mimi',
          ),
        },
      );
      expect(p, contains('characters speak'));
      expect(p, contains('excited, warm'));
    });

    test('uses the stored audio text when the script is empty', () {
      final p = draft(
        [scene(1, 'a')],
        {
          'scene_1': const SceneVoiceover(
            sceneId: 'scene_1',
            text: 'Narrator: Hello there',
          ),
        },
      );
      expect(p, contains('voice-over is sparse'));
    });

    test('no voice-overs means no speech note', () {
      final p = draft([scene(1, 'a')]);
      expect(p, isNot(contains('voice-over')));
    });

    test('musicDraftBasis counts scenes, voiced scenes and total length', () {
      final b = musicDraftBasis(
        [scene(1, 'a'), scene(2, 'b', durationSec: 10), scene(3, 'c')],
        {
          'scene_2': const SceneVoiceover(
            sceneId: 'scene_2',
            script: 'Narrator: Hi',
          ),
          'scene_3': const SceneVoiceover(sceneId: 'scene_3'), // no script
        },
      );
      expect((b.scenes, b.voiceovers, b.totalSec), (3, 1, 26));
    });

    test('moodOfScene reads the director\'s Mood line', () {
      expect(
        moodOfScene(
          scene(1, 'a', visualPrompt: 'A room. Mood: joyful, bright.'),
        ),
        'joyful, bright',
      );
      expect(moodOfScene(scene(1, 'a')), isNull);
    });
  });

  group('musicSceneBriefs', () {
    test('every scene in order with mood, action and voice-over text', () {
      final briefs = musicSceneBriefs(
        [
          scene(1, 'One', visualPrompt: 'A room. Mood: calm.', durationSec: 6),
          scene(2, 'Two'),
        ],
        {
          'scene_1': const SceneVoiceover(
            sceneId: 'scene_1',
            script: 'Narrator: Hello',
          ),
          // no script: falls back to the text its audio was made from
          'scene_2': const SceneVoiceover(
            sceneId: 'scene_2',
            text: 'Narrator: Bye',
          ),
        },
      );
      expect(briefs.map((b) => b.title), ['One', 'Two']);
      expect(briefs.map((b) => b.mood), ['calm', '']);
      expect(briefs.map((b) => b.durationSec), [6, 8]);
      expect(briefs.map((b) => b.voiceover), [
        'Narrator: Hello',
        'Narrator: Bye',
      ]);
      expect(briefs.first.action, 'A room. Mood: calm.');
    });
  });

  group('ProjectMusic', () {
    final at = DateTime(2026, 12, 13, 12);

    test('a ready track is outdated only once the prompt changes', () {
      const base = ProjectMusic(
        prompt: 'Upbeat  ukulele',
        url: 'https://x/m.mp3',
        status: 'ready',
        text: 'Upbeat ukulele',
      );
      expect(base.hasAudio, isTrue);
      expect(base.isOutdated, isFalse); // whitespace differences don't count
      expect(
        const ProjectMusic(
          prompt: 'Calm piano',
          url: 'https://x/m.mp3',
          text: 'Upbeat ukulele',
        ).isOutdated,
        isTrue,
      );
      expect(const ProjectMusic(prompt: 'Calm piano').isOutdated, isFalse);
    });

    test('generating is only live while the claim is fresh', () {
      final fresh = ProjectMusic(status: 'generating', updatedAt: at);
      expect(
        fresh.isGenerating(now: at.add(const Duration(minutes: 2))),
        isTrue,
      );
      expect(
        fresh.isGenerating(now: at.add(const Duration(minutes: 11))),
        isFalse,
      );
      expect(const ProjectMusic(status: 'generating').isGenerating(), isFalse);
    });
  });
}
