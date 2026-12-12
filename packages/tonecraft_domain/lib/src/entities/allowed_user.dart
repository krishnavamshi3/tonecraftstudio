import 'package:equatable/equatable.dart';

import 'access.dart';

/// An entry in the admin-managed `/allowedUsers/{email}` allowlist.
/// Mirrors the legacy `AllowedUserEntry` and firestore.rules `isValidAllowedUser`.
class AllowedUser extends Equatable {
  const AllowedUser({
    required this.email,
    required this.displayName,
    required this.role,
    required this.active,
    required this.addedBy,
    required this.createdAt,
    required this.updatedAt,
  });

  final String email; // doc id; lowercased email
  final String displayName;
  final UserRole role;
  final bool active;
  final String addedBy; // admin uid
  final DateTime createdAt;
  final DateTime updatedAt;

  AllowedUser copyWith({
    String? displayName,
    UserRole? role,
    bool? active,
    DateTime? updatedAt,
  }) {
    return AllowedUser(
      email: email,
      displayName: displayName ?? this.displayName,
      role: role ?? this.role,
      active: active ?? this.active,
      addedBy: addedBy,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  List<Object?> get props =>
      [email, displayName, role, active, addedBy, createdAt, updatedAt];
}
