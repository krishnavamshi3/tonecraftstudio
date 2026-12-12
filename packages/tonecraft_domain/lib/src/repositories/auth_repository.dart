import 'package:tonecraft_core/tonecraft_core.dart';

import '../entities/auth_user.dart';

/// Port for authentication (Google sign-in). Implemented in the client data
/// layer with firebase_auth; the domain never sees a Firebase type.
abstract interface class AuthRepository {
  /// Emits the current user (or null when signed out) and every change.
  Stream<AuthUser?> authStateChanges();

  /// The current user, if any.
  AuthUser? get currentUser;

  /// Interactive Google sign-in.
  Future<Result<AuthUser>> signInWithGoogle();

  Future<Result<void>> signOut();

  /// A fresh Firebase ID token for authenticating privileged Function calls.
  Future<Result<String>> idToken({bool forceRefresh = false});
}
