import 'package:firebase_core/firebase_core.dart';

/// Initializes Firebase. Platform options come from `flutterfire configure`
/// (generates `firebase_options.dart` + native config). That step needs a real
/// Firebase project and is deferred (see docs/PROGRESS.md blockers); until then
/// the app runs its UI/tests with fakes and this init is a no-op-safe guard.
///
/// Web has no native config file, so `initializeApp()` with no options always
/// throws there until `firebase_options.dart` exists — the guard below swallows
/// that the same way it does a missing native config, so a web build loads and
/// runs the UI with fakes just like mobile.
class FirebaseBootstrap {
  static Future<void> ensureInitialized() async {
    if (Firebase.apps.isNotEmpty) return;
    try {
      // When firebase_options.dart exists, pass options on every platform
      // (required on web; recommended elsewhere):
      //   await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
      await Firebase.initializeApp();
    } catch (_) {
      // No config yet (pre-flutterfire). The sign-in screen surfaces a clear
      // error if a real auth call is attempted without configuration.
    }
  }
}
