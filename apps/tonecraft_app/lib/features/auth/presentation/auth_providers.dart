import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../core/di/core_providers.dart';
import '../data/firebase_auth_repository.dart';
import '../data/firestore_allowlist_repository.dart';

/// Composition root for auth. Binds ports to Firebase implementations.
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return FirebaseAuthRepository(
    fb.FirebaseAuth.instance,
    GoogleSignIn.instance,
  );
});

final allowlistRepositoryProvider = Provider<AllowlistRepository>((ref) {
  final config = ref.watch(appConfigProvider);
  return FirestoreAllowlistRepository(
    FirebaseFirestore.instance,
    adminEmail: config.adminEmail,
  );
});

/// Current signed-in user (null when signed out), live.
final authStateProvider = StreamProvider<AuthUser?>((ref) {
  return ref.watch(authRepositoryProvider).authStateChanges();
});

/// The allowlist decision for the current user.
final accessDecisionProvider = FutureProvider<AccessDecision>((ref) async {
  final user = ref.watch(authStateProvider).valueOrNull;
  if (user == null) return const AccessDecision.notApproved();
  final result = await ref.watch(allowlistRepositoryProvider).checkAccess(user);
  return result.fold((_) => const AccessDecision.notApproved(), (d) => d);
});

/// Drives the interactive Google sign-in action.
class SignInController extends AutoDisposeAsyncNotifier<void> {
  @override
  FutureOr<void> build() {}

  Future<void> signInWithGoogle() async {
    final link = ref.keepAlive(); // see _withState in the other controllers
    try {
      state = const AsyncLoading();
      final result = await ref.read(authRepositoryProvider).signInWithGoogle();
      state = result.fold(
        (failure) => AsyncError(failure, StackTrace.current),
        (_) => const AsyncData(null),
      );
    } finally {
      link.close();
    }
  }

  Future<void> signOut() async {
    await ref.read(authRepositoryProvider).signOut();
  }
}

final signInControllerProvider =
    AutoDisposeAsyncNotifierProvider<SignInController, void>(
      SignInController.new,
    );

/// Where the auth guard should send the user. Pure function so it is unit-testable
/// without Firebase or a running app. Returns a path to redirect to, or null to stay.
String? resolveAuthRedirect({
  required String location,
  required bool authResolved,
  required bool signedIn,
  required bool accessResolved,
  required bool accessAllowed,
}) {
  const signIn = '/sign-in';
  const denied = '/access-denied';

  // Wait until auth state is known before redirecting.
  if (!authResolved) return null;

  if (!signedIn) {
    return location == signIn ? null : signIn;
  }

  // Signed in: resolve the allowlist gate.
  if (!accessResolved) return null;
  if (!accessAllowed) {
    return location == denied ? null : denied;
  }

  // Allowed: bounce away from the gate screens to the studio home.
  if (location == signIn || location == denied) return '/projects';
  return null;
}
