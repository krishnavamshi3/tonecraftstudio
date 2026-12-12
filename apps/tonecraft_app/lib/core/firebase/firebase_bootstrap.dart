import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';

import '../../firebase_options.dart';
import '../env/app_config.dart';

/// Initializes Firebase against either the local emulators or a real project.
///
/// * **Emulator** (`USE_FIREBASE_EMULATOR=true`): initializes with placeholder
///   options for the `demo-tonecraft` project (no `google-services.json` /
///   `firebase_options.dart` needed) and points Auth, Firestore and Storage at
///   `AppConfig.emulatorHost`. The Functions API is reached via
///   `TONECRAFT_API_BASE_URL`, not a Firebase SDK.
/// * **Real project**: uses native config (`google-services.json` /
///   `GoogleService-Info.plist`) or, once `flutterfire configure` has been run,
///   pass `DefaultFirebaseOptions.currentPlatform` below (required on web).
class FirebaseBootstrap {
  static const _emulatorProjectId = 'demo-tonecraft';

  static Future<void> ensureInitialized([AppConfig? config]) async {
    final cfg = config ?? AppConfig.fromEnvironment();
    if (Firebase.apps.isNotEmpty) return;
    try {
      if (cfg.useEmulator) {
        await Firebase.initializeApp(
          options: const FirebaseOptions(
            apiKey: 'demo-api-key',
            appId: '1:000000000000:web:0000000000000000',
            messagingSenderId: '000000000000',
            projectId: _emulatorProjectId,
            storageBucket: '$_emulatorProjectId.appspot.com',
          ),
        );
        await _connectEmulators(cfg.emulatorHost);
      } else {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }
    } catch (_) {
      // No config yet (pre-flutterfire). The sign-in screen surfaces a clear
      // error if a real auth call is attempted without configuration.
    }
  }

  static Future<void> _connectEmulators(String host) async {
    await FirebaseAuth.instance.useAuthEmulator(host, 9099);
    FirebaseFirestore.instance.useFirestoreEmulator(host, 8080);
    await FirebaseStorage.instance.useStorageEmulator(host, 9199);
  }
}
