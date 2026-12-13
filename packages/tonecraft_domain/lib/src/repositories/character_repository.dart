import 'dart:typed_data';

import 'package:tonecraft_core/tonecraft_core.dart';

import '../entities/character.dart';

/// Port for the Character Vault. CRUD runs client-side against Firestore
/// (ownership enforced by rules); AI generation goes through the Studio API
/// (see CharacterGenerationRepository). The domain never sees Firestore types.
abstract interface class CharacterRepository {
  /// Live stream of the owner's characters (Global Vault + project-scoped).
  Stream<List<Character>> watchCharacters(String ownerId);

  Future<Result<List<Character>>> listCharacters(String ownerId);

  Future<Result<Character>> createCharacter(Character character);

  Future<Result<Character>> updateCharacter(Character character);

  Future<Result<void>> deleteCharacter(String id);
}

/// Draft returned by server-side AI character generation (before persistence).
class GeneratedCharacter {
  const GeneratedCharacter({
    required this.referenceImageUrl,
    required this.modelUsed,
    required this.styleDna,
  });

  final String referenceImageUrl;
  final String modelUsed;
  final String styleDna;
}

/// Port for server-side AI character art generation (needs the Gemini key, so
/// it runs in a Function, not on-device). Implemented against the Studio API.
abstract interface class CharacterGenerationRepository {
  Future<Result<GeneratedCharacter>> generate({
    required String name,
    required String prompt,
    String? imageModel,
    String? imageSize,
    String? projectId,

    /// 'character' (default) or 'location' — picks the server prompt template.
    String kind = 'character',

    /// Edit mode (Flow-style "What do you want to change?"): the current image
    /// and the requested change. [prompt] may then be blank.
    String? baseImageUrl,
    String? editInstruction,

    /// Up to 3 uploaded images the result should resemble (guidance only; they
    /// are never saved as the character's image).
    List<String> referenceImageUrls = const [],
  });
}

/// Port for uploading a character's gallery image (main / back / side views)
/// and getting back a durable URL. Implemented against object storage.
abstract interface class CharacterImageUploader {
  Future<Result<String>> upload({
    required Uint8List bytes,
    required String ownerId,
    required String characterId,
    required CharacterImageView view,
    required String contentType,
  });
}
