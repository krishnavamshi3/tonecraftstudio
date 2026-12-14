import 'package:equatable/equatable.dart';
import 'package:tonecraft_core/tonecraft_core.dart';

import '../entities/location.dart';
import 'cast_suggestion_repository.dart';

/// One scene of the AI's outline (what happens, camera, mood, continuity).
class OutlineScene extends Equatable {
  const OutlineScene({
    required this.title,
    required this.summary,
    this.mood = '',
    this.camera = '',
    this.audio = '',
    this.enter = '',
    this.exit = '',
    this.durationSec,
  });

  final String title;
  final String summary;
  final String mood;
  final String camera;
  final String audio;
  final String enter;
  final String exit;
  final int? durationSec;

  @override
  List<Object?> get props => [
    title,
    summary,
    mood,
    camera,
    audio,
    enter,
    exit,
    durationSec,
  ];
}

/// The one reviewable package the ideation step returns. Nothing is saved
/// until the creator accepts it.
class ConceptIdeation extends Equatable {
  const ConceptIdeation({
    required this.concept,
    required this.look,
    required this.outline,
    required this.outlineText,
    required this.cast,
  });

  /// The refined story (replaces the project's concept when accepted).
  final String concept;

  /// The look & continuity bible (stored as the project's `worldBible`).
  final String look;
  final List<OutlineScene> outline;

  /// The outline as compact numbered lines — what the script step is told to follow.
  final String outlineText;

  /// Characters, props and places the story needs (same shape as `suggest_cast`).
  final CastSuggestion cast;

  @override
  List<Object?> get props => [concept, look, outline, outlineText, cast];
}

/// Port for the `ideate_concept` Function.
abstract interface class IdeationRepository {
  Future<Result<ConceptIdeation>> ideate({
    required String idea,
    required String title,
    required String visualStyle,
    required String targetAge,
    required List<CastCandidate> candidates,
    int? targetDurationSec,
    String audioNotes = '',
    String? narrationMode,
    String? projectId,
    List<String> existingCast = const [],
    List<Location> places = const [],
  });
}
