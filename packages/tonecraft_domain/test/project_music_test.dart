import 'package:test/test.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

Scene scene(int i, String title) => Scene(
  id: 'scene_$i',
  projectId: 'p1',
  ownerId: 'u1',
  index: i,
  title: title,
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
      expect(p, contains('Puzzled → Mischief → Sparkle'));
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
      expect(p, isNot(contains('story moves')));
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
