import 'package:equatable/equatable.dart';

/// Role an invited account holds (mirrors firestore.rules / AllowedUserEntry).
enum UserRole { creator, viewer }

/// Outcome of the private invite-only allowlist gate.
enum AccessStatus {
  /// Bootstrapped studio admin.
  admin,

  /// Invited and active.
  approved,

  /// Invited but paused (`active == false`).
  paused,

  /// Not on the allowlist.
  notApproved,
}

/// The gate decision for a signed-in user.
class AccessDecision extends Equatable {
  const AccessDecision({
    required this.status,
    this.role,
  });

  final AccessStatus status;

  /// Present for invited (non-admin) users.
  final UserRole? role;

  bool get isAllowed =>
      status == AccessStatus.admin || status == AccessStatus.approved;

  bool get isAdmin => status == AccessStatus.admin;

  const AccessDecision.admin() : this(status: AccessStatus.admin);
  const AccessDecision.notApproved() : this(status: AccessStatus.notApproved);

  @override
  List<Object?> get props => [status, role];
}
