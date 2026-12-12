import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_app/features/auth/presentation/auth_providers.dart';

void main() {
  group('resolveAuthRedirect', () {
    test('stays put while auth is still resolving', () {
      final r = resolveAuthRedirect(
        location: '/vault',
        authResolved: false,
        signedIn: false,
        accessResolved: false,
        accessAllowed: false,
      );
      expect(r, isNull);
    });

    test('signed-out user is sent to sign-in', () {
      final r = resolveAuthRedirect(
        location: '/vault',
        authResolved: true,
        signedIn: false,
        accessResolved: false,
        accessAllowed: false,
      );
      expect(r, '/sign-in');
    });

    test('signed-out user already on sign-in stays', () {
      final r = resolveAuthRedirect(
        location: '/sign-in',
        authResolved: true,
        signedIn: false,
        accessResolved: false,
        accessAllowed: false,
      );
      expect(r, isNull);
    });

    test('signed-in but not approved goes to access-denied', () {
      final r = resolveAuthRedirect(
        location: '/vault',
        authResolved: true,
        signedIn: true,
        accessResolved: true,
        accessAllowed: false,
      );
      expect(r, '/access-denied');
    });

    test('signed-in and approved is bounced off the gate screens', () {
      final r = resolveAuthRedirect(
        location: '/sign-in',
        authResolved: true,
        signedIn: true,
        accessResolved: true,
        accessAllowed: true,
      );
      expect(r, '/projects');
    });

    test('approved user on a normal route stays', () {
      final r = resolveAuthRedirect(
        location: '/vault',
        authResolved: true,
        signedIn: true,
        accessResolved: true,
        accessAllowed: true,
      );
      expect(r, isNull);
    });

    test('waits for access to resolve before deciding', () {
      final r = resolveAuthRedirect(
        location: '/vault',
        authResolved: true,
        signedIn: true,
        accessResolved: false,
        accessAllowed: false,
      );
      expect(r, isNull);
    });
  });
}
