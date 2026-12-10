import 'package:firebase_core/firebase_core.dart';

/// Initializes Firebase. Platform options come from `flutterfire configure`
/// (generates `firebase_options.dart` + native config). That step needs a real
/// Firebase project and is deferred (see docs/PROGRESS.md blockers); until then
/// the app runs its UI/tests with fakes and this init is a no-op-safe guard.
class FirebaseBootstrap {
  static Future<void> ensureInitialized() async {
    if (Firebase.apps.isNotEmpty) return;
    try {
      // When firebase_options.dart exists:
      //   await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
      await Firebase.initializeApp();
    } catch (_) {
      // No native config yet (pre-flutterfire). The sign-in screen will surface
      // a clear error if a real auth call is attempted without configuration.
    }
  }
}
