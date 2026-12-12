import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

/// firebase_auth + google_sign_in implementation of [AuthRepository].
/// Maps Firebase/Google types to the domain [AuthUser] so nothing leaks outward.
class FirebaseAuthRepository implements AuthRepository {
  FirebaseAuthRepository(this._auth, this._googleSignIn);

  final fb.FirebaseAuth _auth;
  final GoogleSignIn _googleSignIn;
  bool _googleReady = false;

  AuthUser? _map(fb.User? u) {
    if (u == null) return null;
    return AuthUser(
      uid: u.uid,
      email: u.email ?? '',
      emailVerified: u.emailVerified,
      displayName: u.displayName,
      photoUrl: u.photoURL,
    );
  }

  @override
  Stream<AuthUser?> authStateChanges() => _auth.authStateChanges().map(_map);

  @override
  AuthUser? get currentUser => _map(_auth.currentUser);

  @override
  Future<Result<AuthUser>> signInWithGoogle() async {
    try {
      if (!_googleReady) {
        await _googleSignIn.initialize();
        _googleReady = true;
      }
      final account = await _googleSignIn.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null) {
        return const Result.err(
          AuthFailure(
            'Google did not return an ID token.',
            code: 'no_id_token',
          ),
        );
      }
      final credential = fb.GoogleAuthProvider.credential(idToken: idToken);
      final result = await _auth.signInWithCredential(credential);
      final user = _map(result.user);
      if (user == null) {
        return const Result.err(AuthFailure('Sign-in returned no user.'));
      }
      return Result.ok(user);
    } on GoogleSignInException catch (e) {
      return Result.err(
        AuthFailure(
          'Google sign-in was canceled or failed.',
          code: 'google_signin',
          cause: e,
        ),
      );
    } on fb.FirebaseAuthException catch (e) {
      return Result.err(
        AuthFailure(
          e.message ?? 'Authentication failed.',
          code: e.code,
          cause: e,
        ),
      );
    } catch (e) {
      return Result.err(UnexpectedFailure('Sign-in failed.', cause: e));
    }
  }

  @override
  Future<Result<void>> signOut() async {
    try {
      await _googleSignIn.signOut();
      await _auth.signOut();
      return const Result.ok(null);
    } catch (e) {
      return Result.err(UnexpectedFailure('Sign-out failed.', cause: e));
    }
  }

  @override
  Future<Result<String>> idToken({bool forceRefresh = false}) async {
    final user = _auth.currentUser;
    if (user == null) {
      return const Result.err(AuthFailure('Not signed in.'));
    }
    try {
      final token = await user.getIdToken(forceRefresh);
      if (token == null || token.isEmpty) {
        return const Result.err(AuthFailure('Could not obtain an ID token.'));
      }
      return Result.ok(token);
    } catch (e) {
      return Result.err(
        UnexpectedFailure('Could not obtain an ID token.', cause: e),
      );
    }
  }
}
