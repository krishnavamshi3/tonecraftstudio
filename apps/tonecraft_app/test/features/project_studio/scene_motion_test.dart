import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

Scene _scene({String camera = '', String anim = ''}) => Scene(
  id: 's1',
  projectId: 'p',
  ownerId: 'u',
  index: 1,
  title: 't',
  startSec: 0,
  endSec: 8,
  durationSec: 8,
  lyrics: 'Narrator: It is cleanup time!\nMimi: Uh-oh! Where does red go?',
  sectionType: 'Intro',
  characterIds: const [],
  lipSyncIntensity: 'speaking',
  visualPrompt:
      '@LivingRoom, morning light. Mood: playful. @Mimi holds up @RedTeddybear (0–8s).',
  cameraMotion: camera,
  animationPrompt: anim,
  isRecommendedShort: false,
  shortReason: '',
  includeInShort: false,
);

void main() {
  test(
    'animation prompt lists beats, who speaks, narrator off-mouth, camera',
    () {
      final p = animationPromptForScene(_scene());
      expect(p, contains('0–8s:'));
      expect(p, contains('@Mimi holds up @RedTeddybear'));
      expect(p, contains('Mimi speaks with clearly synced mouth movement'));
      expect(p, contains('Narrator voice-over (no mouth movement)'));
      expect(p, isNot(contains('Mood: playful')));
      expect(p, contains('Camera: $kDefaultCamera'));
    },
  );

  test('withMotionDefaults fills blanks and never overwrites the creator', () {
    final filled = _scene().withMotionDefaults();
    expect(filled.cameraMotion, kDefaultCamera);
    expect(filled.animationPrompt, isNotEmpty);

    final mine = _scene(camera: 'orbit', anim: 'custom').withMotionDefaults();
    expect((mine.cameraMotion, mine.animationPrompt), ('orbit', 'custom'));
  });

  test('building scenes from a script writes camera + animation', () {
    final scenes = scenesFromScript(
      projectId: 'p',
      ownerId: 'u',
      scenes: const [
        ScriptScene(
          number: 1,
          title: 'Party',
          durationSec: 8,
          mood: 'happy',
          characters: ['Mimi'],
          camera: '',
          dialogue: [ScriptDialogue(speaker: 'Mimi', text: 'Hi!')],
          actions: [
            ScriptAction(
              character: 'Mimi',
              action: 'waves',
              startSec: 0,
              endSec: 4,
            ),
          ],
        ),
      ],
      characterIdsByName: {'mimi': 'm'},
    );
    final s = scenes.single;
    expect(s.cameraMotion, kDefaultCamera);
    expect(s.animationPrompt, contains('0–4s: Mimi waves'));
    expect(s.animationPrompt, contains('Mood: happy'));
  });
}
