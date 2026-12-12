import 'package:tonecraft_core/tonecraft_core.dart';

import '../entities/access.dart';
import '../entities/allowed_user.dart';
import '../entities/auth_user.dart';

/// Port for the invite-only allowlist gate (the user's own self-check).
/// Implemented against Firestore `/allowedUsers/{email}` (rules permit self-get).
abstract interface class AllowlistRepository {
  /// Resolve the access decision for a signed-in user (admin / approved /
  /// paused / not-approved).
  Future<Result<AccessDecision>> checkAccess(AuthUser user);
}

/// Port for admin management of the allowlist. Implemented against the
/// privileged, admin-gated `admin_allowlist` Function (the server verifies the
/// caller is the admin and validates every field).
abstract interface class AdminAllowlistRepository {
  /// Every invited account (active and paused).
  Future<Result<List<AllowedUser>>> listAllowedUsers();

  /// Invite a new account, or update an existing one — pause/resume (`active`),
  /// change `role`, or edit the `note`. Keyed by lowercased email.
  Future<Result<AllowedUser>> upsertAllowedUser(AllowedUser user);

  /// Revoke an invite entirely (removes the allowlist doc).
  Future<Result<void>> removeAllowedUser(String email);
}
