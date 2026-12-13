import 'package:test/test.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

Scene _scene({String? locationTag}) => Scene(
  id: 's1',
  projectId: 'p',
  ownerId: 'u',
  index: 1,
  title: 't',
  startSec: 0,
  endSec: 8,
  durationSec: 8,
  lyrics: '',
  sectionType: 'Verse',
  characterIds: const [],
  lipSyncIntensity: 'action_response',
  visualPrompt: '',
  cameraMotion: '',
  isRecommendedShort: false,
  shortReason: '',
  includeInShort: false,
  locationTag: locationTag,
);

void main() {
  test('copyWith sets, keeps and clears the location tag', () {
    final set = _scene().copyWith(locationTag: '@Lawn');
    expect(set.locationTag, '@Lawn');
    expect(set.copyWith(sceneApproved: true).locationTag, '@Lawn');
    expect(set.copyWith(clearLocation: true).locationTag, isNull);
  });

  test('scenesFromScript carries the script Location: onto the scene', () {
    ScriptScene sc(String loc) => ScriptScene(
      number: 1,
      title: 'Hi',
      durationSec: 8,
      mood: 'calm',
      characters: const ['Mimi'],
      camera: 'wide',
      location: loc,
      actions: const [ScriptAction(character: 'Mimi', action: 'waves')],
    );
    final out = scenesFromScript(
      projectId: 'p',
      ownerId: 'u',
      scenes: [sc('@LivingRoom'), sc('')],
      characterIdsByName: const {'mimi': 'c1'},
    );
    expect(out[0].locationTag, '@LivingRoom');
    expect(out[1].locationTag, isNull);
  });
}
