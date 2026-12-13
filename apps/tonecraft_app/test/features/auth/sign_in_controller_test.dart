import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_app/features/auth/presentation/auth_providers.dart';

import '../../support/fakes.dart';

void main() {
  test('successful Google sign-in maps to AsyncData', () async {
    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(
          FakeAuthRepository(signInResult: const Result.ok(tUser)),
        ),
      ],
    );
    addTearDown(container.dispose);

    await container.read(signInControllerProvider.notifier).signInWithGoogle();

    expect(container.read(signInControllerProvider), isA<AsyncData<void>>());
  });

  test('failed sign-in maps to AsyncError carrying the Failure', () async {
    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(
          FakeAuthRepository(
            signInResult: const Result.err(AuthFailure('cancelled')),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    await container.read(signInControllerProvider.notifier).signInWithGoogle();

    final state = container.read(signInControllerProvider);
    expect(state, isA<AsyncError<void>>());
    expect((state as AsyncError).error, isA<AuthFailure>());
  });
}
