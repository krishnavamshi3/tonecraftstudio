/// What a transcript segment is (ToneCraft Transcript Format, docs/FORMATS.md).
enum TranscriptKind {
  lullaby('lullaby', 'Lullaby'),
  text('text', 'Text'),
  humming('humming', 'Humming'),
  instrumental('instrumental', 'Instrumental');

  const TranscriptKind(this.wire, this.label);
  final String wire;
  final String label;

  static TranscriptKind? fromWire(String s) {
    for (final k in TranscriptKind.values) {
      if (k.wire == s) return k;
    }
    return null;
  }
}

class TranscriptSegmentView {
  const TranscriptSegmentView({
    required this.startSec,
    required this.endSec,
    required this.kind,
    required this.section,
    required this.text,
  });

  final double startSec;
  final double endSec;
  final TranscriptKind kind;
  final String section;
  final String text;

  double get durationSec => endSec - startSec;
}

final _segLine = RegExp(
  r'^\[(\d{1,3}):([0-5]\d(?:\.\d{1,3})?)\s*-\s*(\d{1,3}):([0-5]\d(?:\.\d{1,3})?)\]\s*(.*)$',
);

/// Lenient, display-only parse of a TCT file: lines that don't parse are
/// skipped. The server (`validate_format`) is the validation authority.
List<TranscriptSegmentView> parseTranscriptForDisplay(String text) {
  final out = <TranscriptSegmentView>[];
  for (final raw in text.split('\n')) {
    final m = _segLine.firstMatch(raw.trim());
    if (m == null) continue;
    final parts = m.group(5)!.split('|').map((e) => e.trim()).toList();
    final kind = TranscriptKind.fromWire(parts.first.toLowerCase());
    if (kind == null) continue;
    out.add(
      TranscriptSegmentView(
        startSec: int.parse(m.group(1)!) * 60 + double.parse(m.group(2)!),
        endSec: int.parse(m.group(3)!) * 60 + double.parse(m.group(4)!),
        kind: kind,
        section: parts.length > 1 ? parts[1] : '',
        text: parts.length > 2 ? parts.sublist(2).join(' | ') : '',
      ),
    );
  }
  return out;
}

/// True when [text] is in the ToneCraft Transcript Format (vs legacy text).
bool isTctText(String text) => text.trimLeft().startsWith('Type: transcript');
