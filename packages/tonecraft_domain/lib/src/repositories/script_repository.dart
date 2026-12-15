import 'package:tonecraft_core/tonecraft_core.dart';

/// A cast member passed to the script generator (name + role + style hint).
class ScriptCastMember {
  const ScriptCastMember({
    required this.name,
    required this.role,
    this.styleDna = '',
    this.tag = '',
  });

  final String name;
  final String role;
  final String styleDna;

  /// '@Mimi' handle the script should use for this character.
  final String tag;
}

/// A script/lyrics draft returned by the server-side generator.
class GeneratedScript {
  const GeneratedScript({
    required this.scriptText,
    required this.docType,
    required this.modelUsed,
    required this.creditsUsed,
  });

  final String scriptText;
  final String docType; // 'lyric' | 'storyscript'
  final String modelUsed;
  final int creditsUsed;
}

/// Port for server-side AI script/lyrics generation (needs the Gemini key, so it
/// runs in a Function). Implemented against the Studio API.
abstract interface class ScriptGenerationRepository {
  Future<Result<GeneratedScript>> generate({
    required String docType,
    required String title,
    required String concept,
    required String visualStyle,
    required String targetAge,
    String vocalMode = 'mixed',
    String narrationMode = 'mixed',
    String? agentModel,
    String? userNotes,

    /// Existing script to revise (story re-ideation); [userNotes] are the changes.
    String? currentScript,
    String? projectId,
    List<ScriptCastMember> cast = const [],
  });
}
