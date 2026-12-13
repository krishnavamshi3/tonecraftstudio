import 'package:equatable/equatable.dart';

import 'scene.dart';

/// The off-screen voice. Every other speaker is a character in the scene.
const String kNarrator = 'Narrator';

/// The TTS voices on offer (mirrors the server). Each speaker in a scene gets a
/// distinct one, so a scene can have at most [kVoices].length speakers.
const List<String> kVoices = ['Kore', 'Puck', 'Zephyr', 'Charon', 'Fenrir'];

const int kMaxVoiceoverChars = 2000;

/// One spoken line of a scene's voice-over script.
class SpeechLine extends Equatable {
  const SpeechLine(this.speaker, this.text, [this.style]);

  final String speaker;
  final String text;

  /// Optional delivery direction (mood / expression), e.g. "excited".
  final String? style;

  @override
  List<Object?> get props => [speaker, text, style];
}

/// Result of checking a voice-over script: the lines, or what is wrong with it.
class VoiceoverParse extends Equatable {
  const VoiceoverParse.ok(this.lines) : error = null;
  const VoiceoverParse.error(this.error) : lines = const [];

  final List<SpeechLine> lines;
  final String? error;

  bool get isValid => error == null;

  /// Speakers in order of first appearance.
  List<String> get speakers => [
    for (final s in {for (final l in lines) l.speaker}) s,
  ];

  @override
  List<Object?> get props => [lines, error];
}

final RegExp _line = RegExp(
  r'^\s*([^:\[\]\n]{1,40}?)\s*(?:\[([^\]\n]{1,80})\])?\s*:\s*(\S.*)$',
);

/// Parse + validate a voice-over script against the scene's cast. Mirrors the
/// server (`voiceover.py`) so the creator sees problems before spending credits:
/// every non-blank line must name its speaker — [kNarrator] or a name in [cast]
/// (case-insensitive) — and a scene has at most five distinct voices.
VoiceoverParse parseVoiceover(String script, List<String> cast) {
  if (script.length > kMaxVoiceoverChars) {
    return const VoiceoverParse.error(
      'Voice-over script is too long (max $kMaxVoiceoverChars characters).',
    );
  }
  final allowed = <String, String>{kNarrator.toLowerCase(): kNarrator};
  for (final name in cast) {
    final n = name.trim();
    if (n.isNotEmpty) allowed.putIfAbsent(n.toLowerCase(), () => n);
  }

  final lines = <SpeechLine>[];
  final rows = script.split('\n');
  for (var i = 0; i < rows.length; i++) {
    final raw = rows[i];
    if (raw.trim().isEmpty) continue;
    final m = _line.firstMatch(raw);
    if (m == null) {
      return VoiceoverParse.error(
        'Line ${i + 1} has no speaker. Write each line as "Name: what they '
        'say" (use "$kNarrator" for the off-screen voice).',
      );
    }
    final spoken = m.group(1)!.trim();
    final canonical = allowed[spoken.toLowerCase()];
    if (canonical == null) {
      final valid = (allowed.values.toList()..sort()).join(', ');
      return VoiceoverParse.error(
        '"$spoken" is not in this scene. Speakers can be: $valid.',
      );
    }
    final style = m.group(2)?.trim();
    lines.add(
      SpeechLine(
        canonical,
        m.group(3)!.trim(),
        (style == null || style.isEmpty) ? null : style,
      ),
    );
  }
  if (lines.isEmpty) {
    return const VoiceoverParse.error(
      'Write at least one line of voice-over first.',
    );
  }
  final speakers = {for (final l in lines) l.speaker};
  if (speakers.length > kVoices.length) {
    return VoiceoverParse.error(
      'A scene can have at most ${kVoices.length} different voices '
      '(there are ${speakers.length} speakers).',
    );
  }
  return VoiceoverParse.ok(lines);
}

/// The normalised text a voice-over is generated from (and compared against) —
/// identical to the server's canonical script.
String canonicalVoiceover(List<SpeechLine> lines) => lines
    .map(
      (l) => l.style == null
          ? '${l.speaker}: ${l.text}'
          : '${l.speaker} [${l.style}]: ${l.text}',
    )
    .join('\n');

/// A starting voice-over for [scene]: its Narrator lines (the off-screen voice).
/// On-camera characters' lines stay in the clip's own audio, so they are not
/// duplicated here; the creator can add character lines by hand. Empty when the
/// scene has no narrator line.
String draftVoiceoverScript(Scene scene) {
  final out = <String>[];
  for (final row in scene.lyrics.split('\n')) {
    final i = row.indexOf(':');
    if (i <= 0) continue;
    if (row.substring(0, i).trim().toLowerCase() != kNarrator.toLowerCase()) {
      continue;
    }
    final text = row.substring(i + 1).trim();
    if (text.isNotEmpty) out.add('$kNarrator: $text');
  }
  return out.join('\n');
}

/// One stable voice per speaker across the whole project, so "Mimi" sounds like
/// Mimi in every scene. Creator choices ([chosen], speaker -> voice) win; the
/// rest take the remaining voices in order of [names] ([kNarrator] first). With
/// more than five speakers the voices repeat (the server keeps each scene's own
/// speakers distinct).
Map<String, String> projectVoiceCast(
  List<String> names, {
  Map<String, String> chosen = const {},
}) {
  final byKey = {for (final e in chosen.entries) e.key.toLowerCase(): e.value};
  final out = <String, String>{};
  final used = <String>{};
  for (final n in names) {
    final v = byKey[n.toLowerCase()];
    if (v != null && kVoices.contains(v)) {
      out[n] = v;
      used.add(v);
    }
  }
  var next = 0;
  for (final n in names) {
    if (out.containsKey(n)) continue;
    final free = kVoices.where((v) => !used.contains(v));
    final String voice;
    if (free.isNotEmpty) {
      voice = free.first;
      used.add(voice);
    } else {
      voice = kVoices[next++ % kVoices.length];
    }
    out[n] = voice;
  }
  return out;
}

/// A scene's voice-over document (`/projects/{p}/voiceovers/{sceneId}`). The
/// creator edits only [script]; [url] / [status] / [durationSec] / [text] are
/// written by the server when it generates the audio.
class SceneVoiceover extends Equatable {
  const SceneVoiceover({
    required this.sceneId,
    this.script = '',
    this.url,
    this.status = 'idle',
    this.durationSec,
    this.text = '',
    this.errorMessage,
    this.updatedAt,
  });

  final String sceneId;
  final String script;
  final String? url;
  final String status; // idle | generating | ready | error
  final double? durationSec;

  /// The canonical script the stored audio was made from.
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

  /// The script was edited after the audio was made — it no longer matches.
  bool isOutdated(List<String> cast) {
    if (!hasAudio || script.trim().isEmpty) return false;
    final p = parseVoiceover(script, cast);
    return p.isValid && canonicalVoiceover(p.lines) != text;
  }

  @override
  List<Object?> get props => [
    sceneId,
    script,
    url,
    status,
    durationSec,
    text,
    errorMessage,
    updatedAt,
  ];
}
