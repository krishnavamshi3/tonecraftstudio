import 'package:equatable/equatable.dart';

import 'scene.dart';

/// Longest music prompt the server accepts.
const int kMaxMusicPromptChars = 1000;

/// Credits one background-music track costs (the 30 s clip; the mixer loops it).
const int kMusicCredits = 6;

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

/// A first-draft music prompt for the whole video, built from what the project
/// already says about itself. Written to be *engaging*: the server also appends
/// the fixed rules (instrumental, hook in the first two seconds, room for a
/// narrator, loopable), so this only has to carry the mood and style.
String draftMusicPrompt({
  required String title,
  required String concept,
  required String visualStyle,
  required String targetAge,
  required List<Scene> scenes,
}) {
  final parts = <String>[];
  final about = concept.trim().isNotEmpty ? concept.trim() : title.trim();
  if (about.isNotEmpty) {
    parts.add(
      'Background music for a short video about: ${_clip(about, 180)}.',
    );
  }
  final beats = [
    for (final s in scenes)
      if (s.title.trim().isNotEmpty) s.title.trim(),
  ];
  if (beats.isNotEmpty) {
    final shown = beats.take(4).map((b) => _clip(b, 40)).join(' → ');
    parts.add('The story moves through: $shown.');
  }
  final audience = targetAge.trim();
  parts.add(
    'Upbeat, playful and warm${audience.isEmpty ? '' : ', for $audience'}: '
    'bouncy acoustic guitar or ukulele, light percussion, glockenspiel accents, '
    'a memorable melodic hook, energy that builds steadily.',
  );
  final style = visualStyle.trim();
  if (style.isNotEmpty) {
    parts.add('Match the look of the video: ${_clip(style, 80)}.');
  }
  return _clip(parts.join(' '), kMaxMusicPromptChars);
}

String _clip(String s, int max) {
  final t = s.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).join(' ');
  return t.length <= max ? t : '${t.substring(0, max - 1).trimRight()}…';
}
