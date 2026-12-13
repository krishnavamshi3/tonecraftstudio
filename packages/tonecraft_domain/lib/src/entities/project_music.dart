import 'package:equatable/equatable.dart';

import 'scene.dart';
import 'voiceover.dart';

/// Longest music prompt the server accepts.
const int kMaxMusicPromptChars = 1000;

/// Credits one background-music track costs (the 30 s clip; the mixer loops it).
const int kMusicCredits = 6;

/// Credits the AI music-prompt writer costs (one agent call; billed only on success).
const int kMusicDraftCredits = 1;

/// Collapse whitespace the way the server does, so "is this the prompt the
/// stored track was made from?" compares like with like.
String canonicalMusicPrompt(String prompt) =>
    prompt.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).join(' ');

/// A project's background-music bed (`/projects/{id}/music/track`). The creator
/// writes only [prompt]; the server writes the audio, so it can't be forged.
class ProjectMusic extends Equatable {
  const ProjectMusic({
    this.prompt = '',
    this.url,
    this.status = 'idle',
    this.durationSec,
    this.text = '',
    this.errorMessage,
    this.updatedAt,
  });

  final String prompt;
  final String? url;
  final String status; // idle | generating | ready | error
  final double? durationSec;

  /// The canonical prompt the stored audio was made from.
  final String text;
  final String? errorMessage;
  final DateTime? updatedAt;

  bool get hasAudio => (url ?? '').isNotEmpty;

  /// Being generated on the server right now (a stale claim is a crashed run).
  bool isGenerating({DateTime? now}) {
    if (status != 'generating') return false;
    final at = updatedAt;
    if (at == null) return false;
    return (now ?? DateTime.now()).difference(at) < kStaleGenerating;
  }

  /// The prompt was edited after the track was made.
  bool get isOutdated =>
      hasAudio &&
      prompt.trim().isNotEmpty &&
      canonicalMusicPrompt(prompt) != text;

  @override
  List<Object?> get props => [
    prompt,
    url,
    status,
    durationSec,
    text,
    errorMessage,
    updatedAt,
  ];
}

/// The scene's mood ("Mood: joyful, celebratory."), as the AI director writes it
/// into the visual prompt. Null when the scene states none.
String? moodOfScene(Scene scene) {
  final m = RegExp(r'Mood:\s*([^.\n]+)').firstMatch(scene.visualPrompt);
  final v = m?.group(1)?.trim();
  return (v == null || v.isEmpty) ? null : v;
}

/// What the AI music-prompt writer is told about one scene.
class MusicSceneBrief extends Equatable {
  const MusicSceneBrief({
    required this.index,
    required this.durationSec,
    this.title = '',
    this.mood = '',
    this.action = '',
    this.voiceover = '',
  });

  final int index;
  final int durationSec;
  final String title;
  final String mood;

  /// What happens in the scene (its visual prompt).
  final String action;

  /// The scene's voice-over script (or the text its audio was made from).
  final String voiceover;

  @override
  List<Object?> get props => [
    index,
    durationSec,
    title,
    mood,
    action,
    voiceover,
  ];
}

/// Every scene, in timeline order, with its mood and voice-over — the material the
/// AI writer reads.
List<MusicSceneBrief> musicSceneBriefs(
  List<Scene> scenes,
  Map<String, SceneVoiceover> voiceovers,
) => [
  for (final s in scenes)
    MusicSceneBrief(
      index: s.index,
      durationSec: s.durationSec,
      title: s.title,
      mood: moodOfScene(s) ?? '',
      action: s.visualPrompt,
      voiceover: _spokenText(voiceovers[s.id]),
    ),
];

/// What a draft was built from, so the UI can say so ("N scenes · M voice-overs").
class MusicDraftBasis {
  const MusicDraftBasis({
    required this.scenes,
    required this.voiceovers,
    required this.totalSec,
  });

  final int scenes;
  final int voiceovers;
  final int totalSec;
}

MusicDraftBasis musicDraftBasis(
  List<Scene> scenes,
  Map<String, SceneVoiceover> voiceovers,
) => MusicDraftBasis(
  scenes: scenes.length,
  voiceovers: [
    for (final s in scenes)
      if (_spokenText(voiceovers[s.id]).isNotEmpty) s,
  ].length,
  totalSec: scenes.fold(0, (sum, s) => sum + s.durationSec),
);

/// A first-draft music prompt for the whole video, built from everything the
/// project already knows: the concept, **every scene's mood** in order (the
/// emotional arc the music should follow), the video's **length**, and the
/// **voice-overs** (how dense the speech is, whether characters talk, and the
/// delivery styles used). Written to be *engaging*; the server also appends the
/// fixed rules (instrumental, hook in the first two seconds, room for a narrator,
/// loopable), so this only carries mood, pacing and style. The creator edits it.
String draftMusicPrompt({
  required String title,
  required String concept,
  required String visualStyle,
  required String targetAge,
  required List<Scene> scenes,
  Map<String, SceneVoiceover> voiceovers = const {},
}) {
  final parts = <String>[];
  final about = concept.trim().isNotEmpty ? concept.trim() : title.trim();
  final basis = musicDraftBasis(scenes, voiceovers);
  final length = basis.totalSec > 0 ? ' (about ${basis.totalSec} seconds)' : '';
  if (about.isNotEmpty) {
    parts.add(
      'Background music for a short video$length about: ${_clip(about, 180)}.',
    );
  } else if (length.isNotEmpty) {
    parts.add('Background music for a short video$length.');
  }

  final arc = _arc(scenes);
  if (arc.isNotEmpty) {
    parts.add('Follow the emotional arc: ${arc.join(' → ')}.');
  }

  final audience = targetAge.trim();
  parts.add(
    'Upbeat, playful and warm${audience.isEmpty ? '' : ', for $audience'}: '
    'bouncy acoustic guitar or ukulele, light percussion, glockenspiel accents, '
    'a memorable melodic hook, energy that builds steadily.',
  );

  final speech = _speechNote(scenes, voiceovers);
  if (speech.isNotEmpty) parts.add(speech);

  final style = visualStyle.trim();
  if (style.isNotEmpty) {
    parts.add('Match the look of the video: ${_clip(style, 80)}.');
  }
  return _clip(parts.join(' '), kMaxMusicPromptChars);
}

/// Every scene's mood in order (a scene with none falls back to its title), with
/// repeats collapsed and, for a long timeline, thinned evenly to at most [max].
List<String> _arc(List<Scene> scenes, {int max = 8}) {
  final beats = <String>[];
  for (final s in scenes) {
    final raw = moodOfScene(s) ?? s.title.trim();
    if (raw.isEmpty) continue;
    final beat = _clip(raw.toLowerCase(), 40);
    if (beats.isEmpty || beats.last != beat) beats.add(beat);
  }
  if (beats.length <= max) return beats;
  return [
    for (var i = 0; i < max; i++)
      beats[(i * (beats.length - 1) / (max - 1)).round()],
  ];
}

String _spokenText(SceneVoiceover? vo) {
  if (vo == null) return '';
  final script = vo.script.trim().isNotEmpty ? vo.script : vo.text;
  return script.trim();
}

/// How the music should sit with the speech: denser speech needs a steadier,
/// lighter bed; spoken characters (not just a narrator) need a clear middle.
String _speechNote(List<Scene> scenes, Map<String, SceneVoiceover> voiceovers) {
  var words = 0;
  var spokenSec = 0;
  final speakers = <String>{};
  final styles = <String>{};
  for (final s in scenes) {
    final text = _spokenText(voiceovers[s.id]);
    if (text.isEmpty) continue;
    spokenSec += s.durationSec;
    for (final row in text.split('\n')) {
      final i = row.indexOf(':');
      if (i <= 0) continue;
      var who = row.substring(0, i).trim();
      final tag = RegExp(r'\[([^\]]+)\]\s*$').firstMatch(who);
      if (tag != null) {
        styles.add(tag.group(1)!.trim().toLowerCase());
        who = who.substring(0, tag.start).trim();
      }
      if (who.isNotEmpty) speakers.add(who.toLowerCase());
      words += row
          .substring(i + 1)
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .length;
    }
  }
  if (words == 0 || spokenSec == 0) return '';
  final wps = words / spokenSec;
  final notes = <String>[];
  if (wps >= 2.2) {
    notes.add(
      'The voice-over is dense and nearly continuous, so keep the arrangement '
      'steady and light and let the melody stay out of the narrator\'s way',
    );
  } else if (wps >= 1.2) {
    notes.add(
      'The voice-over is regular with natural pauses, so use the gaps for '
      'small melodic fills',
    );
  } else {
    notes.add(
      'The voice-over is sparse, so the music can carry more of the melody '
      'between lines',
    );
  }
  if (speakers.where((n) => n != 'narrator').isNotEmpty) {
    notes.add(
      'characters speak on top of the narrator, so keep the middle range clear',
    );
  }
  if (styles.isNotEmpty) {
    notes.add(
      'the delivery ranges from ${styles.take(3).join(', ')}, so let the energy '
      'lift and settle with it',
    );
  }
  return '${notes.join('; ')}.';
}

String _clip(String s, int max) {
  final t = s.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).join(' ');
  return t.length <= max ? t : '${t.substring(0, max - 1).trimRight()}…';
}
