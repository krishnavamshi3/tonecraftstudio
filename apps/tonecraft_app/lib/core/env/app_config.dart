/// Build-time configuration. Values come from `--dart-define` (never hard-coded
/// secrets; the client holds no AI keys — see CLAUDE.md golden rule 3).
///
/// Example:
///   flutter run --dart-define=TONECRAFT_API_BASE_URL=`http://127.0.0.1:5001/<project>/us-central1`
class AppConfig {
  const AppConfig({
    required this.apiBaseUrl,
    required this.adminEmail,
    this.useEmulator = false,
    this.emulatorHost = '127.0.0.1',
  });

  /// Route Auth/Firestore/Storage to the local Firebase emulators.
  final bool useEmulator;

  /// Host the emulators listen on (`10.0.2.2` from an Android emulator).
  final String emulatorHost;

  /// Base URL of the Functions API (emulator or deployed).
  final String apiBaseUrl;

  /// Bootstrapped studio admin (mirrors firestore.rules `isAdmin`).
  final String adminEmail;

  factory AppConfig.fromEnvironment() {
    const base = String.fromEnvironment(
      'TONECRAFT_API_BASE_URL',
      defaultValue: 'http://127.0.0.1:5001/demo-tonecraft/us-central1',
    );
    const admin = String.fromEnvironment(
      'TONECRAFT_ADMIN_EMAIL',
      defaultValue: 'vamshidude77@gmail.com',
    );
    const useEmulator = bool.fromEnvironment('USE_FIREBASE_EMULATOR');
    const emulatorHost = String.fromEnvironment(
      'FIREBASE_EMULATOR_HOST',
      defaultValue: '127.0.0.1',
    );
    return const AppConfig(
      apiBaseUrl: base,
      adminEmail: admin,
      useEmulator: useEmulator,
      emulatorHost: emulatorHost,
    );
  }
}
