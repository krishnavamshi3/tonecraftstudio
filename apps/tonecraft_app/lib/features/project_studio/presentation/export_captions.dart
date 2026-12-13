import 'package:tonecraft_domain/tonecraft_domain.dart';

/// "Name [style]: text" -> "text". Lines without a speaker are kept as they are.
final RegExp _speakerPrefix = RegExp(
  r'^\s*[^:\[\]\n]{1,40}?\s*(?:\[[^\]\n]{1,80}\])?\s*:\s*(\S.*)$',
);

/// The words actually said in a scene, one entry per line, with speaker names
/// and `[style]` directions removed: the creator's voice-over script when there
/// is one, otherwise the scene's own lines (lyrics / spoken lines).
List<String> spokenLines(Scene scene, SceneVoiceover? voiceover) {
  final script = (voiceover?.script ?? '').trim();
  final source = script.isNotEmpty ? script : scene.lyrics;
  return [
    for (final row in source.split('\n'))
      if (row.trim().isNotEmpty)
        (_speakerPrefix.firstMatch(row)?.group(1) ?? row).trim(),
  ];
}

String _timestamp(double seconds) {
  final ms = (seconds * 1000).round();
  String two(int n) => n.toString().padLeft(2, '0');
  final h = ms ~/ 3600000;
  final m = (ms ~/ 60000) % 60;
  final s = (ms ~/ 1000) % 60;
  final milli = (ms % 1000).toString().padLeft(3, '0');
  return '${two(h)}:${two(m)}:${two(s)},$milli';
}

/// One SubRip (.srt) file for the whole project: the scenes laid end to end in
/// timeline order — exactly how the clips line up in an editor — with each
/// scene's spoken lines spread across its duration in proportion to their
/// length. Scenes with nothing spoken are skipped. Returns '' when there is
/// nothing to caption.
String buildSrt(List<Scene> scenes, Map<String, SceneVoiceover> voiceovers) {
  final sorted = [...scenes]..sort((a, b) => a.index.compareTo(b.index));
  final out = StringBuffer();
  var cue = 0;
  var cursor = 0.0;
  for (final scene in sorted) {
    final length = scene.durationSec.toDouble();
    final lines = spokenLines(scene, voiceovers[scene.id]);
    if (lines.isNotEmpty && length > 0) {
      final weight = lines.fold<int>(
        0,
        (a, l) => a + l.length.clamp(1, 1 << 20),
      );
      var at = cursor;
      for (final line in lines) {
        final span = length * line.length.clamp(1, 1 << 20) / weight;
        cue++;
        out
          ..writeln(cue)
          ..writeln('${_timestamp(at)} --> ${_timestamp(at + span)}')
          ..writeln(line)
          ..writeln();
        at += span;
      }
    }
    cursor += length;
  }
  return out.toString();
}

/// The scenes as the YouTube-details writer reads them: title + what is said
/// (falling back to the visual prompt when nothing is said).
List<YoutubeSceneBrief> youtubeSceneBriefs(
  List<Scene> scenes,
  Map<String, SceneVoiceover> voiceovers,
) {
  final sorted = [...scenes]..sort((a, b) => a.index.compareTo(b.index));
  return [
    for (final s in sorted)
      YoutubeSceneBrief(
        index: s.index,
        title: s.title,
        text: () {
          final said = spokenLines(s, voiceovers[s.id]).join(' ');
          return said.isNotEmpty ? said : s.visualPrompt;
        }(),
      ),
  ];
}
