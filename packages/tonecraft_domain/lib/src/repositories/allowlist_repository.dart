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

/// Port for admin management of the allowlist. Implemented against Firestore
/// (admin-only per rules) or a privileged Function.
abstract interface class AdminAllowlistRepository {
  Future<Result<List<AllowedUser>>> listAllowedUsers();

  Future<Result<AllowedUser>> addAllowedUser({
    required String email,
    required String displayName,
    required UserRole role,
  });

  Future<Result<AllowedUser>> updateAllowedUser(AllowedUser user);

  Future<Result<void>> removeAllowedUser(String email);
}
