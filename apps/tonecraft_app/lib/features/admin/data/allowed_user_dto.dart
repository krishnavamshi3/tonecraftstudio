import 'package:tonecraft_domain/tonecraft_domain.dart';

/// Maps the `admin_allowlist` wire contract `{email, role, active, note}`
/// to/from the domain [AllowedUser]. Unknown roles fall back to `viewer`.
abstract final class AllowedUserDto {
  static AllowedUser fromContract(Map<String, dynamic> json) {
    return AllowedUser(
      email: (json['email'] as String? ?? '').toLowerCase(),
      role: json['role'] == 'creator' ? UserRole.creator : UserRole.viewer,
      active: json['active'] == true,
      note: _nonEmpty(json['note']),
    );
  }

  /// POST body for an invite / pause-resume / role-or-note change.
  static Map<String, dynamic> toUpsertBody(AllowedUser user) {
    return {
      'email': user.email.trim().toLowerCase(),
      'role': user.role == UserRole.creator ? 'creator' : 'viewer',
      'active': user.active,
      if (user.note != null && user.note!.trim().isNotEmpty)
        'note': user.note!.trim(),
    };
  }

  static String? _nonEmpty(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}
