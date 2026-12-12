import 'package:test/test.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

Character _char(String id, CharacterRole role) => Character(
  id: id,
  ownerId: 'uid-1',
  name: id,
  role: role,
  source: CharacterSource.uploaded,
  styleDna: '',
  lipSyncStyle: '',
  accentColor: '#2563EB',
  referenceImages: const [],
  usedInProjects: 0,
  createdAt: DateTime(2026, 1, 1),
  updatedAt: DateTime(2026, 1, 1),
);

List<Scene> _grid({
  num duration = 32,
  String concept = 'A cozy bedtime scene',
  List<Character> cast = const [],
  String vocalMode = 'mixed',
}) => buildLocalBeatGrid(
  projectId: 'proj_abc123',
  ownerId: 'uid-1',
  durationSec: duration,
  concept: concept,
  cast: cast,
  vocalMode: vocalMode,
);

void main() {
  group('buildLocalBeatGrid chunking', () {
    test('short tracks (<=24s) chunk at ~8s', () {
      expect(_grid(duration: 16).length, 2); // 16/8
      expect(_grid(duration: 24).length, 3); // 24/8
    });

    test('mid tracks chunk at ~10s, long at ~12s', () {
      expect(_grid(duration: 32).length, 3); // 32 > 24 -> /10 -> 3.2 -> 3
      expect(_grid(duration: 50).length, 5); // 50/10
      expect(_grid(duration: 120).length, 10); // 120/12
    });

    test('tiny/zero durations still yield at least one scene', () {
      expect(_grid(duration: 0).length, 1);
      expect(_grid(duration: 3).length, 1);
    });

    test('scenes tile the track contiguously from 0', () {
      final scenes = _grid(duration: 32);
      expect(scenes.first.startSec, 0);
      for (var i = 1; i < scenes.length; i++) {
        expect(scenes[i].startSec, scenes[i - 1].endSec);
      }
      // Each clip clamped to 3..15s.
      for (final s in scenes) {
        expect(s.durationSec, inInclusiveRange(3, 15));
        expect(s.endSec - s.startSec, s.durationSec);
      }
    });

    test('owner + project id are stamped on every scene', () {
      for (final s in _grid()) {
        expect(s.ownerId, 'uid-1');
        expect(s.projectId, 'proj_abc123');
        expect(s.index, greaterThan(0));
      }
    });
  });

  group('shorts hooks', () {
    test('first two scenes are flagged for Shorts, the rest are not', () {
      final scenes = _grid(duration: 60); // 6 scenes
      expect(scenes[0].isRecommendedShort, isTrue);
      expect(scenes[0].includeInShort, isTrue);
      expect(scenes[1].isRecommendedShort, isTrue);
      expect(scenes[2].isRecommendedShort, isFalse);
      expect(scenes[2].includeInShort, isFalse);
    });

    test('opening + closing scenes get their signature titles', () {
      final scenes = _grid(duration: 60);
      expect(scenes.first.title, contains('Opening Hook'));
      expect(scenes.last.title, contains('Goodnight'));
      expect(scenes.last.sectionType, 'Outro');
    });
  });

  group('vocal mode drives performance direction', () {
    test('offscreen singer => no singer, action lip-sync', () {
      final scenes = _grid(
        vocalMode: 'offscreen_singer',
        cast: [_char('char_luna', CharacterRole.leadSinger)],
      );
      expect(scenes.first.singingCharacterId, isNull);
      expect(scenes.first.lipSyncIntensity, 'action_response');
      expect(scenes.first.visualPrompt, contains('off-screen'));
    });

    test('a Lead Singer in the cast sings on-screen', () {
      final scenes = _grid(
        cast: [
          _char('char_milo', CharacterRole.actionPerformer),
          _char('char_luna', CharacterRole.leadSinger),
        ],
      );
      expect(scenes.first.singingCharacterId, 'char_luna');
      expect(scenes.first.lipSyncIntensity, 'full_singing');
      expect(scenes.last.lipSyncIntensity, 'gentle_hum'); // closing scene
    });

    test('mixed with no lead singer falls back to off-screen action', () {
      final scenes = _grid(
        cast: [_char('char_milo', CharacterRole.actionPerformer)],
      );
      expect(scenes.first.singingCharacterId, isNull);
      expect(scenes.first.lipSyncIntensity, 'action_response');
    });
  });

  group('cast assignment', () {
    test('even scenes feature lead + co-star, odd scenes up to three', () {
      final cast = [
        _char('a', CharacterRole.leadSinger),
        _char('b', CharacterRole.actionPerformer),
        _char('c', CharacterRole.actionPerformer),
        _char('d', CharacterRole.actionPerformer),
      ];
      final scenes = _grid(duration: 40, cast: cast); // 5 scenes
      expect(scenes[0].characterIds, ['a', 'b']); // even -> lead + co-star
      expect(scenes[1].characterIds, ['a', 'b', 'c']); // odd -> first 3
    });

    test('no cast yields empty character lists', () {
      for (final s in _grid(cast: const [])) {
        expect(s.characterIds, isEmpty);
      }
    });
  });

  test('concept flows into the visual prompt; blank falls back', () {
    expect(
      _grid(concept: 'Moonlit meadow').first.visualPrompt,
      contains('Moonlit meadow'),
    );
    expect(
      _grid(concept: '   ').first.visualPrompt,
      contains('Warm storybook nursery rhyme scene'),
    );
  });
}
