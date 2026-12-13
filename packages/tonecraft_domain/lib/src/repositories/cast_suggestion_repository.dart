import 'package:equatable/equatable.dart';
import 'package:tonecraft_core/tonecraft_core.dart';

import '../entities/location.dart';
import '../entities/project.dart';

/// A global character the AI picked for the concept, with a role and a reason.
class CastMatchSuggestion extends Equatable {
  const CastMatchSuggestion({
    required this.characterId,
    required this.role,
    required this.reason,
  });

  final String characterId;

  /// Null when the server sent a role this client doesn't know.
  final CastRole? role;
  final String reason;

  @override
  List<Object?> get props => [characterId, role, reason];
}

/// What a suggested newcomer is: a person/creature, or a recurring object that
/// must look identical in every scene (a red toy, a basket).
enum SuggestionKind { character, prop }

/// A character or prop the story needs that nothing in the vault fits.
class NewCharacterSuggestion extends Equatable {
  const NewCharacterSuggestion({
    required this.name,
    required this.role,
    required this.description,
    this.kind = SuggestionKind.character,
  });

  final String name;

  /// Null for props, or when the server sent a role this client doesn't know.
  final CastRole? role;
  final String description;
  final SuggestionKind kind;

  bool get isProp => kind == SuggestionKind.prop;

  @override
  List<Object?> get props => [name, role, description, kind];
}

/// A recurring setting (kitchen, garden) the story needs that the place
/// library lacks.
class PlaceSuggestion extends Equatable {
  const PlaceSuggestion({required this.name, required this.description});

  final String name;
  final String description;

  @override
  List<Object?> get props => [name, description];
}

/// What the AI proposes for a project's cast. Nothing is saved.
class CastSuggestion extends Equatable {
  const CastSuggestion({
    required this.matches,
    required this.newCharacters,
    this.newPlaces = const [],
    this.creditsUsed = 0,
  });

  final List<CastMatchSuggestion> matches;
  final List<NewCharacterSuggestion> newCharacters;
  final List<PlaceSuggestion> newPlaces;
  final int creditsUsed;

  bool get isEmpty =>
      matches.isEmpty && newCharacters.isEmpty && newPlaces.isEmpty;

  @override
  List<Object?> get props => [matches, newCharacters, newPlaces, creditsUsed];
}

/// A global character offered to the matcher (kept minimal: no images).
class CastCandidate {
  const CastCandidate({
    required this.id,
    required this.name,
    this.tag = '',
    this.styleDna = '',
  });

  final String id;
  final String name;
  final String tag;
  final String styleDna;
}

/// Port for the server-side "concept → cast" suggestion (needs the Gemini key).
abstract interface class CastSuggestionRepository {
  Future<Result<CastSuggestion>> suggest({
    required String title,
    required String concept,
    required String visualStyle,
    required String targetAge,
    required List<CastCandidate> candidates,
    String? projectId,

    /// The saved script/lyrics, when there is one, so props and extra
    /// characters named there are caught too.
    String? scriptText,

    /// Names already in the cast (never suggested again).
    List<String> existingCast = const [],

    /// The place library (Global + this project's): suggested places are
    /// always ones it lacks.
    List<Location> places = const [],
  });
}
