import 'package:equatable/equatable.dart';

/// Casting role a character plays (mirrors firestore.rules enum).
enum CharacterRole {
  actionPerformer('Action Performer'),
  leadCharacter('Lead Character'),
  leadSinger('Lead Singer'),
  coStar('Co-Star'),
  narrator('Narrator'),
  sidekick('Sidekick');

  const CharacterRole(this.wire);

  /// The on-the-wire / Firestore string.
  final String wire;

  static CharacterRole fromWire(String? value) => CharacterRole.values
      .firstWhere((r) => r.wire == value, orElse: () => CharacterRole.actionPerformer);
}

/// Where a character came from.
enum CharacterSource {
  uploaded('uploaded'),
  aiGenerated('ai_generated'),
  starterVault('starter_vault'),
  googleFlow('google_flow');

  const CharacterSource(this.wire);

  final String wire;

  static CharacterSource fromWire(String? value) => CharacterSource.values
      .firstWhere((s) => s.wire == value, orElse: () => CharacterSource.uploaded);
}

/// A reusable character in the Global Vault (projectId == null) or scoped to a
/// project. Mirrors legacy `CharacterProfile` + firestore.rules `isValidCharacter`.
class Character extends Equatable {
  const Character({
    required this.id,
    required this.ownerId,
    required this.name,
    required this.role,
    required this.source,
    required this.styleDna,
    required this.lipSyncStyle,
    required this.accentColor,
    required this.referenceImages,
    required this.usedInProjects,
    required this.createdAt,
    required this.updatedAt,
    this.projectId,
  });

  final String id;
  final String ownerId;
  final String? projectId; // null => Global Vault
  final String name;
  final CharacterRole role;
  final CharacterSource source;
  final String styleDna;
  final String lipSyncStyle;
  final String accentColor;
  final List<String> referenceImages; // max 4 (rules)
  final int usedInProjects;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isGlobal => projectId == null;

  Character copyWith({
    String? name,
    CharacterRole? role,
    String? styleDna,
    String? lipSyncStyle,
    String? accentColor,
    List<String>? referenceImages,
    int? usedInProjects,
    String? projectId,
    DateTime? updatedAt,
  }) {
    return Character(
      id: id,
      ownerId: ownerId,
      projectId: projectId ?? this.projectId,
      name: name ?? this.name,
      role: role ?? this.role,
      source: source,
      styleDna: styleDna ?? this.styleDna,
      lipSyncStyle: lipSyncStyle ?? this.lipSyncStyle,
      accentColor: accentColor ?? this.accentColor,
      referenceImages: referenceImages ?? this.referenceImages,
      usedInProjects: usedInProjects ?? this.usedInProjects,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  List<Object?> get props => [
        id,
        ownerId,
        projectId,
        name,
        role,
        source,
        styleDna,
        lipSyncStyle,
        accentColor,
        referenceImages,
        usedInProjects,
        createdAt,
        updatedAt,
      ];
}
