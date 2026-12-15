import 'scene.dart';
import 'voiceover.dart';

/// A fresh video clip is 3–15 s.
const int kMinClipSec = 3;
const int kMaxClipSec = 15;
const int kMaxExtensionSec = 10;

/// Silence kept after the last spoken word so a line never ends on the cut.
const double kVoiceoverTailSec = 0.6;

/// The whole-second clip length that holds [voiceoverSec] of speech plus the
/// tail, within what the video model can make.
int fittedDurationSec(double voiceoverSec, {int maxSec = kMaxClipSec}) =>
    (voiceoverSec + kVoiceoverTailSec).ceil().clamp(kMinClipSec, maxSec);

/// The longest clip [scene] can be: a scene that extends the previous clip is
/// limited to 10 s a turn, a fresh shot to 15 s.
int maxClipSecFor(Scene scene) =>
    scene.extendPreviousScene ? kMaxExtensionSec : kMaxClipSec;

/// How one scene's length compares with its measured narration.
class SceneFit {
  const SceneFit({
    required this.scene,
    required this.voiceoverSec,
    required this.neededSec,
    required this.locked,
  });

  final Scene scene;
  final double voiceoverSec;

  /// Clip length that fits the narration (never shorter than the scene now).
  final int neededSec;

  /// The scene already has a clip: media is never changed by an edit, so its
  /// length is left alone (the creator has to delete the clip to refit it).
  final bool locked;

  /// The narration is longer than the scene (plus tail).
  bool get overruns => neededSec > scene.durationSec;

  /// More speech than one clip can hold: split the scene or trim the lines.
  bool get tooLongForOneClip =>
      voiceoverSec + kVoiceoverTailSec > maxClipSecFor(scene);

  /// Can be lengthened now.
  bool get fixable => overruns && !locked && !tooLongForOneClip;
}

/// Compares each scene with its generated voice-over. Only scenes whose audio
/// exists are listed; a scene is only ever lengthened (shortening would break
/// the timed action beats that fill it).
List<SceneFit> planSceneFits(
  List<Scene> scenes,
  Map<String, SceneVoiceover> voiceovers,
) {
  final out = <SceneFit>[];
  for (final s in scenes) {
    final vo = voiceovers[s.id];
    final sec = vo?.durationSec;
    if (vo == null || !vo.hasAudio || sec == null || sec <= 0) continue;
    final fitted = fittedDurationSec(sec, maxSec: maxClipSecFor(s));
    out.add(
      SceneFit(
        scene: s,
        voiceoverSec: sec,
        neededSec: fitted > s.durationSec ? fitted : s.durationSec,
        locked: s.hasClip16x9 || s.hasClip9x16,
      ),
    );
  }
  return out;
}

/// The scenes that [planSceneFits] says can be lengthened, with their new
/// length, and every later scene's start/end shifted to keep the timeline
/// contiguous. Returns only scenes that changed.
List<Scene> applySceneFits(List<Scene> scenes, List<SceneFit> fits) {
  final newDuration = {
    for (final f in fits)
      if (f.fixable) f.scene.id: f.neededSec,
  };
  if (newDuration.isEmpty) return const [];
  final changed = <Scene>[];
  var shift = 0;
  for (final s in scenes) {
    final dur = newDuration[s.id] ?? s.durationSec;
    final start = s.startSec + shift;
    final end = s.endSec + shift + (dur - s.durationSec);
    shift += dur - s.durationSec;
    if (dur != s.durationSec || start != s.startSec) {
      changed.add(s.copyWith(startSec: start, endSec: end, durationSec: dur));
    }
  }
  return changed;
}
