/// One row of a story scene's spoken lines: `Speaker: text`, or with a delivery
/// cue `Speaker [warm, slow]: text` (the same form a voice-over script uses).
class LyricsRow {
  const LyricsRow({required this.speaker, required this.text, this.cue});

  final String speaker;
  final String text;

  /// How the line is said (emotion, pace); null when the row has none.
  final String? cue;

  bool get isNarrator => speaker.toLowerCase() == 'narrator';
}

final RegExp _row = RegExp(
  r'^\s*([^:\[\]\n]+?)\s*(?:\[([^\]\n]*)\])?\s*:\s*(.*)$',
);

/// The row in [line], or null when it has no speaker or no spoken text.
LyricsRow? parseLyricsRow(String line) {
  final m = _row.firstMatch(line);
  if (m == null) return null;
  final speaker = m.group(1)!.trim();
  final text = m.group(3)!.trim();
  if (speaker.isEmpty || text.isEmpty) return null;
  final cue = (m.group(2) ?? '').trim();
  return LyricsRow(speaker: speaker, text: text, cue: cue.isEmpty ? null : cue);
}

/// Inverse of [parseLyricsRow].
String formatLyricsRow(String speaker, String text, {String? cue}) {
  final c = (cue ?? '').trim();
  return c.isEmpty ? '$speaker: $text' : '$speaker [$c]: $text';
}
