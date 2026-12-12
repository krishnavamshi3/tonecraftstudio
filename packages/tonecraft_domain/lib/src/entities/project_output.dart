import 'package:equatable/equatable.dart';

/// One finished export produced by `assemble_video` (the stored MP4 + metadata).
class ProjectOutput extends Equatable {
  const ProjectOutput({
    required this.url,
    required this.filename,
    required this.durationSec,
    required this.mode,
    required this.renderedAt,
    this.isAnimaticPreview = false,
  });

  final String url;
  final String filename;
  final int durationSec;

  /// Human label of how it was rendered (e.g. "16:9 YouTube Long Master").
  final String mode;
  final String renderedAt;
  final bool isAnimaticPreview;

  @override
  List<Object?> get props => [
    url,
    filename,
    durationSec,
    mode,
    renderedAt,
    isAnimaticPreview,
  ];
}

/// The project's two export slots. Mirrors firestore.rules `outputs` map, whose
/// keys are limited to `long16x9` + `short9x16`.
class ProjectOutputs extends Equatable {
  const ProjectOutputs({this.long16x9, this.short9x16});

  final ProjectOutput? long16x9;
  final ProjectOutput? short9x16;

  bool get isEmpty => long16x9 == null && short9x16 == null;

  /// Return a copy with the [aspectRatio]'s slot replaced by [output].
  ProjectOutputs withOutput(String aspectRatio, ProjectOutput output) {
    return aspectRatio == '9:16'
        ? ProjectOutputs(long16x9: long16x9, short9x16: output)
        : ProjectOutputs(long16x9: output, short9x16: short9x16);
  }

  @override
  List<Object?> get props => [long16x9, short9x16];
}
