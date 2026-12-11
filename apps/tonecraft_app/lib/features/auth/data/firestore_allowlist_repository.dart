import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

/// Resolves the allowlist gate against Firestore `/allowedUsers/{email}`.
/// Rules permit a verified user to self-`get` their own doc, and the admin email
/// short-circuits to admin (mirrors firestore.rules `isAdmin` / `isApprovedUser`).
class FirestoreAllowlistRepository implements AllowlistRepository {
  FirestoreAllowlistRepository(this._db, {required this.adminEmail});

  final FirebaseFirestore _db;
  final String adminEmail;

  @override
  Future<Result<AccessDecision>> checkAccess(AuthUser user) async {
    // Rules require a verified email for any approved access.
    if (!user.emailVerified || user.email.isEmpty) {
      return const Result.ok(AccessDecision.notApproved());
    }
    if (user.emailLower == adminEmail.toLowerCase()) {
      return const Result.ok(AccessDecision.admin());
    }
    try {
      final snap = await _db
          .collection('allowedUsers')
          .doc(user.emailLower)
          .get();
      if (!snap.exists) {
        return const Result.ok(AccessDecision.notApproved());
      }
      final data = snap.data() ?? const {};
      final active = data['active'] == true;
      final role = data['role'] == 'viewer'
          ? UserRole.viewer
          : UserRole.creator;
      return Result.ok(
        AccessDecision(
          status: active ? AccessStatus.approved : AccessStatus.paused,
          role: role,
        ),
      );
    } on FirebaseException catch (e) {
      return Result.err(
        PermissionFailure(
          'Could not verify studio access.',
          code: e.code,
          cause: e,
        ),
      );
    }
  }
}
