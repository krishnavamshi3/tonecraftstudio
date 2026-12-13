import 'package:equatable/equatable.dart';
import 'package:tonecraft_core/tonecraft_core.dart';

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

/// A character the concept needs that no existing character fits.
class NewCharacterSuggestion extends Equatable {
  const NewCharacterSuggestion({
    required this.name,
    required this.role,
    required this.description,
  });

  final String name;
  final CastRole? role;
  final String description;

  @override
  List<Object?> get props => [name, role, description];
}

/// What the AI proposes for a project's cast. Nothing is saved.
class CastSuggestion extends Equatable {
  const CastSuggestion({
    required this.matches,
    required this.newCharacters,
    this.creditsUsed = 0,
  });

  final List<CastMatchSuggestion> matches;
  final List<NewCharacterSuggestion> newCharacters;
  final int creditsUsed;

  bool get isEmpty => matches.isEmpty && newCharacters.isEmpty;

  @override
  List<Object?> get props => [matches, newCharacters, creditsUsed];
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
  });
}
