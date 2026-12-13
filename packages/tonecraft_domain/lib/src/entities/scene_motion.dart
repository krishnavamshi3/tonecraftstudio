import 'scene.dart';

/// Camera moves a creator can pick. The text is what the video model receives.
const kCameraMoves = <({String label, String text})>[
  (
    label: 'Push in (default)',
    text:
        'Medium close-up at child eye level, slow gentle push-in toward the main character',
  ),
  (
    label: 'Hold close',
    text:
        'Locked-off close-up at eye level on the main character, steady, no camera movement',
  ),
  (
    label: 'Pull back to reveal',
    text:
        'Start on a close-up of the main character, slow pull-back to reveal the place around them',
  ),
  (
    label: 'Pan across',
    text:
        'Smooth slow pan following the main character as they move, medium shot',
  ),
  (
    label: 'Track alongside',
    text:
        'Tracking shot moving alongside the main character at their pace, medium close-up',
  ),
  (
    label: 'Orbit',
    text:
        'Slow gentle orbit around the main character, medium close-up, keeping their face in view',
  ),
  (
    label: 'Tilt up',
    text:
        'Slow tilt up from the character\'s hands or feet to their smiling face',
  ),
  (
    label: 'Over-the-shoulder',
    text:
        'Over-the-shoulder medium shot toward what the main character is looking at, slight push-in',
  ),
];

/// Used when a scene has no camera direction, so the model never improvises.
String get kDefaultCamera => kCameraMoves.first.text;

/// The scene's camera direction, or [kDefaultCamera] when blank.
String cameraOrDefault(String camera) {
  final t = camera.trim();
  return t.isEmpty ? kDefaultCamera : t;
}

String _t(double v) => v == v.roundToDouble() ? '${v.round()}' : '$v';

/// One line of speech for [buildAnimationPrompt].
typedef AnimationSpeech = ({String speaker, String text, bool isNarrator});

/// The "what moves, beat by beat" prompt for a clip — deterministic, no AI, so
/// the same scene always yields the same instructions:
/// timed action beats, who speaks (mouth synced) vs. the narrator (voice-over
/// only), the mood and the camera.
String buildAnimationPrompt({
  required int durationSec,
  required List<String> beats,
  List<AnimationSpeech> speech = const [],
  String mood = '',
  String camera = '',
}) {
  final lines = <String>[];
  if (beats.isNotEmpty) {
    for (final b in beats) {
      final t = b.trim();
      if (t.isNotEmpty) lines.add(t.endsWith('.') ? t : '$t.');
    }
  } else {
    lines.add(
      '0–${durationSec}s: the characters perform the action naturally.',
    );
  }
  for (final s in speech) {
    lines.add(
      s.isNarrator
          ? 'Narrator voice-over (no mouth movement): "${s.text}"'
          : '${s.speaker} speaks with clearly synced mouth movement: "${s.text}"',
    );
  }
  if (mood.trim().isNotEmpty) lines.add('Mood: ${mood.trim()}.');
  lines.add('Camera: ${cameraOrDefault(camera)}.');
  return lines.join('\n');
}

/// Best-effort animation prompt for an existing scene that has none, built from
/// its visual prompt, spoken lines and camera.
String animationPromptForScene(Scene s) {
  final beats = [
    // Keep the staging text, minus the "Mood:" sentence (added separately).
    for (final part in s.visualPrompt.split(RegExp(r'(?<=\.)\s+')))
      if (part.trim().isNotEmpty && !part.trim().startsWith('Mood:'))
        part.trim(),
  ];
  final speech = <AnimationSpeech>[];
  for (final line in s.lyrics.split('\n')) {
    final i = line.indexOf(':');
    if (i <= 0) continue;
    final speaker = line.substring(0, i).trim();
    final text = line.substring(i + 1).trim();
    if (text.isEmpty) continue;
    speech.add((
      speaker: speaker,
      text: text,
      isNarrator: speaker.toLowerCase() == 'narrator',
    ));
  }
  return buildAnimationPrompt(
    durationSec: s.durationSec,
    beats: beats.isEmpty
        ? const []
        : ['0–${s.durationSec}s: ${beats.join(' ')}'],
    speech: speech,
    camera: s.cameraMotion,
  );
}

extension SceneMotion on Scene {
  /// This scene with a camera direction and animation prompt filled in where
  /// they are blank (nothing the creator wrote is replaced).
  Scene withMotionDefaults() {
    final needsCamera = cameraMotion.trim().isEmpty;
    final needsAnim = animationPrompt.trim().isEmpty;
    if (!needsCamera && !needsAnim) return this;
    final withCamera = needsCamera
        ? copyWith(cameraMotion: kDefaultCamera)
        : this;
    return needsAnim
        ? withCamera.copyWith(
            animationPrompt: animationPromptForScene(withCamera),
          )
        : withCamera;
  }
}
