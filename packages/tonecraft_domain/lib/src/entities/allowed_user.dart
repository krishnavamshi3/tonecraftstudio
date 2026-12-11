import 'package:equatable/equatable.dart';

import 'access.dart';

/// An entry in the admin-managed `/allowedUsers/{email}` allowlist.
/// Mirrors the backend `admin_allowlist` contract `{email, role, active, note}`
/// (the server is the single source of truth; the Admin SDK writes the doc, so
/// the richer firestore.rules shape — timestamps, addedBy — is server-owned).
class AllowedUser extends Equatable {
  const AllowedUser({
    required this.email,
    required this.role,
    this.active = true,
    this.note,
  });

  final String email; // doc id; lowercased email
  final UserRole role;
  final bool active;
  final String? note;

  /// `true` for an invited, active account; `false` for a paused one.
  bool get isPaused => !active;

  AllowedUser copyWith({UserRole? role, bool? active, String? note}) {
    return AllowedUser(
      email: email,
      role: role ?? this.role,
      active: active ?? this.active,
      note: note ?? this.note,
    );
  }

  @override
  List<Object?> get props => [email, role, active, note];
}
