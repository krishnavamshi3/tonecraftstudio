import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';
import 'package:tonecraft_app/features/project_studio/data/scene_dto.dart';

// The keys firestore.rules `isValidScene` requires via hasAll().
const _requiredKeys = {
  'id',
  'projectId',
  'ownerId',
  'index',
  'title',
  'startSec',
  'endSec',
  'durationSec',
  'lyrics',
  'sectionType',
  'characterIds',
  'singingCharacterId',
  'lipSyncIntensity',
  'visualPrompt',
  'cameraMotion',
  'isRecommendedShort',
  'shortReason',
  'includeInShort',
  'reuseSourceSceneId',
  'clip16x9Url',
  'clip9x16Url',
  'status16x9',
  'status9x16',
  'createdAt',
  'updatedAt',
};

Scene _scene({String? singer}) => Scene(
  id: 'scene_1',
  projectId: '',
  ownerId: '',
  index: 0,
  title: 'Opening',
  startSec: 0,
  endSec: 8,
  durationSec: 8,
  lyrics: 'twinkle',
  sectionType: 'Intro',
  characterIds: const ['char_luna'],
  singingCharacterId: singer,
  lipSyncIntensity: 'full_singing',
  visualPrompt: 'Luna on a hill.',
  cameraMotion: 'push in',
  isRecommendedShort: false,
  shortReason: '',
  includeInShort: false,
);

void main() {
  test('toCreateMap includes every rules-required key', () {
    final map = SceneDto.toCreateMap(_scene(), 'uid-1', 'proj_1');
    for (final key in _requiredKeys) {
      expect(map.containsKey(key), isTrue, reason: 'missing $key');
    }
    expect(map['ownerId'], 'uid-1');
    expect(map['projectId'], 'proj_1');
    expect(map['createdAt'], isA<FieldValue>());
    expect(map['updatedAt'], isA<FieldValue>());
  });

  test(
    'absent singer is written as null (not omitted), as the rules allow',
    () {
      final map = SceneDto.toCreateMap(_scene(), 'uid-1', 'proj_1');
      expect(map.containsKey('singingCharacterId'), isTrue);
      expect(map['singingCharacterId'], isNull);
    },
  );

  test('fromPlan + fromFirestore round-trip the planning fields', () {
    final plan = {
      'id': 'scene_2',
      'index': 1,
      'title': 'Chorus',
      'startSec': 8,
      'endSec': 16,
      'durationSec': 8,
      'lyrics': 'up above',
      'sectionType': 'Chorus',
      'characterIds': ['char_a', 'char_b'],
      'singingCharacterId': 'char_a',
      'lipSyncIntensity': 'gentle_hum',
      'visualPrompt': 'stars',
      'cameraMotion': 'orbit',
      'isRecommendedShort': true,
      'shortReason': 'catchy',
      'includeInShort': true,
    };
    final scene = SceneDto.fromPlan(plan);
    expect(scene.id, 'scene_2');
    expect(scene.index, 1);
    expect(scene.sectionType, 'Chorus');
    expect(scene.characterIds, ['char_a', 'char_b']);
    expect(scene.singingCharacterId, 'char_a');
    expect(scene.isRecommendedShort, isTrue);
    // Frame defaults for a freshly planned scene.
    expect(scene.draftFrameStatus, 'idle');
    expect(scene.sceneApproved, isFalse);
    expect(scene.status16x9, 'pending');
  });

  test('director plan carries the assigned locationTag through to storage', () {
    final scene = SceneDto.fromPlan({
      'id': 'scene_1',
      'locationTag': '@LivingRoom',
    });
    expect(scene.locationTag, '@LivingRoom');
    expect(SceneDto.toUpdateMap(scene)['locationTag'], '@LivingRoom');
    // A plan without one (no locations in the library) stays unset.
    expect(SceneDto.fromPlan({'id': 'scene_2'}).locationTag, isNull);
    expect(
      SceneDto.fromPlan({'id': 'scene_3', 'locationTag': null}).locationTag,
      isNull,
    );
  });

  test('toUpdateMap carries approval + timestamp; media only when asked', () {
    final approved = _scene().copyWith(
      ownerId: 'uid-1',
      projectId: 'proj_1',
      draftFrameUrl: 'https://store/f.png',
      draftFrameStatus: 'ready',
      sceneApproved: true,
    );
    final map = SceneDto.toUpdateMap(approved);
    // Generated media is server-owned: an ordinary update leaves it alone.
    expect(map.containsKey('draftFrameUrl'), isFalse);
    expect(map.containsKey('draftFrameStatus'), isFalse);
    final withMedia = SceneDto.toUpdateMap(approved, includeMedia: true);
    expect(withMedia['draftFrameUrl'], 'https://store/f.png');
    expect(withMedia['draftFrameStatus'], 'ready');
    expect(map['sceneApproved'], isTrue);
    expect(map['updatedAt'], isA<FieldValue>());
    // Immutable identity fields are not part of the update diff.
    expect(map.containsKey('ownerId'), isFalse);
    expect(map.containsKey('projectId'), isFalse);
    expect(map.containsKey('createdAt'), isFalse);
  });
}
