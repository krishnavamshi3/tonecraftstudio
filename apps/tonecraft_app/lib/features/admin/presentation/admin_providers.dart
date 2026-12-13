import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../core/di/core_providers.dart';
import '../../auth/presentation/auth_providers.dart';
import '../data/api_admin_allowlist_repository.dart';

/// Composition root for admin allowlist management. Binds the port to the
/// server-side, admin-gated `admin_allowlist` Function.
final adminAllowlistRepositoryProvider = Provider<AdminAllowlistRepository>((
  ref,
) {
  return ApiAdminAllowlistRepository(ref.watch(apiClientProvider));
});

/// Whether the current signed-in user is the studio admin (drives nav + guard).
final isAdminProvider = Provider<bool>((ref) {
  return ref.watch(accessDecisionProvider).valueOrNull?.isAdmin ?? false;
});

/// The invited accounts, newest-managed first isn't meaningful here so the list
/// is returned in the server's order, then sorted by email in the UI.
final allowlistProvider = FutureProvider.autoDispose<List<AllowedUser>>((
  ref,
) async {
  final result = await ref
      .watch(adminAllowlistRepositoryProvider)
      .listAllowedUsers();
  return result.fold((failure) => throw failure, (users) => users);
});

/// Invite / pause / resume / revoke actions. Each one refreshes [allowlistProvider].
class AdminAllowlistController extends AutoDisposeAsyncNotifier<void> {
  @override
  FutureOr<void> build() {}

  AdminAllowlistRepository get _repo =>
      ref.read(adminAllowlistRepositoryProvider);

  /// Invite a new account (or re-invite one that was revoked).
  Future<Result<AllowedUser>> invite({
    required String email,
    required UserRole role,
    String? note,
  }) {
    final trimmed = email.trim().toLowerCase();
    if (!_looksLikeEmail(trimmed)) {
      return Future.value(
        const Result.err(ValidationFailure('Enter a valid email address.')),
      );
    }
    return _run(
      () => _repo.upsertAllowedUser(
        AllowedUser(email: trimmed, role: role, active: true, note: note),
      ),
    );
  }

  /// Pause (suspend) an invited account without removing it.
  Future<Result<AllowedUser>> pause(AllowedUser user) {
    return _run(() => _repo.upsertAllowedUser(user.copyWith(active: false)));
  }

  /// Resume a paused account.
  Future<Result<AllowedUser>> resume(AllowedUser user) {
    return _run(() => _repo.upsertAllowedUser(user.copyWith(active: true)));
  }

  /// Change an invited account's role (creator ↔ viewer).
  Future<Result<AllowedUser>> changeRole(AllowedUser user, UserRole role) {
    return _run(() => _repo.upsertAllowedUser(user.copyWith(role: role)));
  }

  /// Revoke an invite entirely.
  Future<Result<void>> revoke(String email) {
    return _run(() => _repo.removeAllowedUser(email));
  }

  Future<Result<T>> _run<T>(Future<Result<T>> Function() action) async {
    // Auto-dispose notifiers are only `read` by sheets/buttons, so nothing
    // listens during the await; hold the provider alive until state is written.
    final link = ref.keepAlive();
    try {
      state = const AsyncLoading();
      final result = await action();
      state = result.fold(
        (f) => AsyncError(f, StackTrace.current),
        (_) => const AsyncData(null),
      );
      // Any successful mutation invalidates the cached list.
      if (result.isOk) ref.invalidate(allowlistProvider);
      return result;
    } finally {
      link.close();
    }
  }

  static bool _looksLikeEmail(String value) {
    final at = value.indexOf('@');
    if (at <= 0 || at != value.lastIndexOf('@')) return false;
    final domain = value.substring(at + 1);
    return domain.contains('.') && !domain.startsWith('.');
  }
}

final adminAllowlistControllerProvider =
    AutoDisposeAsyncNotifierProvider<AdminAllowlistController, void>(
      AdminAllowlistController.new,
    );
