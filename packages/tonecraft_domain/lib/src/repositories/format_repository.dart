import 'package:tonecraft_core/tonecraft_core.dart';

import '../entities/project.dart';
import '../entities/script_scene.dart';

/// One problem found in a script/transcript file, with its 1-based line
/// (0 = whole file).
class FormatIssue {
  const FormatIssue({required this.line, required this.message});

  final int line;
  final String message;

  @override
  String toString() => line > 0 ? 'Line $line: $message' : message;
}

/// Result of server-side validation of a ToneCraft script/transcript file.
class FormatReport {
  const FormatReport({
    required this.valid,
    this.issues = const [],
    this.summary = const {},
    this.scenes = const [],
  });

  final bool valid;
  final List<FormatIssue> issues;
  final Map<String, Object?> summary;

  /// Structured scenes of a valid script (empty otherwise / for transcripts).
  final List<ScriptScene> scenes;
}

enum FormatKind {
  script('script'),
  transcript('transcript');

  const FormatKind(this.wire);
  final String wire;
}

/// Port for the free `validate_format` Function (docs/FORMATS.md).
abstract interface class FormatValidationRepository {
  Future<Result<FormatReport>> validate({
    required FormatKind kind,
    required String text,
    List<String>? characters,
    List<String>? locations,
    ProjectType? projectType,
  });
}
