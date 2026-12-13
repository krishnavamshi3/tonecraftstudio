import 'package:equatable/equatable.dart';

/// A reusable place (Home, Living Room, Lawn): Global (projectId == null) or
/// scoped to one project. Referenced in scripts as its '@Tag'.
class Location extends Equatable {
  const Location({
    required this.id,
    required this.ownerId,
    required this.name,
    required this.tag,
    required this.description,
    required this.referenceImages,
    required this.createdAt,
    required this.updatedAt,
    this.projectId,
  });

  final String id;
  final String ownerId;
  final String? projectId; // null => Global
  final String name;
  final String tag;
  final String description;
  final List<String> referenceImages;
  final DateTime createdAt;
  final DateTime updatedAt;

  static const maxImages = 5;

  bool get isGlobal => projectId == null;

  Location copyWith({
    String? name,
    String? tag,
    String? description,
    List<String>? referenceImages,
    String? projectId,
    bool makeGlobal = false,
    DateTime? updatedAt,
  }) => Location(
    id: id,
    ownerId: ownerId,
    projectId: makeGlobal ? null : (projectId ?? this.projectId),
    name: name ?? this.name,
    tag: tag ?? this.tag,
    description: description ?? this.description,
    referenceImages: referenceImages ?? this.referenceImages,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  @override
  List<Object?> get props => [
    id,
    ownerId,
    projectId,
    name,
    tag,
    description,
    referenceImages,
    createdAt,
    updatedAt,
  ];
}
