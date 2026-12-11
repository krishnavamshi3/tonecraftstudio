import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';
import 'package:tonecraft_app/features/admin/presentation/admin_providers.dart';

import '../../support/fakes.dart';

void main() {
  ProviderContainer containerWith(FakeAdminAllowlistRepository repo) {
    final container = ProviderContainer(
      overrides: [adminAllowlistRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);
    return container;
  }

  AdminAllowlistController controllerOf(ProviderContainer container) =>
      container.read(adminAllowlistControllerProvider.notifier);

  test('invite upserts an active user with the chosen role and note', () async {
    final repo = FakeAdminAllowlistRepository();
    final container = containerWith(repo);

    final result = await controllerOf(container).invite(
      email: '  Person@Example.com ',
      role: UserRole.creator,
      note: 'Beta tester',
    );

    expect(result.isOk, isTrue);
    expect(repo.upserted, hasLength(1));
    final u = repo.upserted.single;
    expect(u.email, 'person@example.com'); // trimmed + lowercased
    expect(u.role, UserRole.creator);
    expect(u.active, isTrue);
    expect(u.note, 'Beta tester');
  });

  test('invite rejects a malformed email and writes nothing', () async {
    final repo = FakeAdminAllowlistRepository();
    final container = containerWith(repo);

    final result = await controllerOf(
      container,
    ).invite(email: 'nope', role: UserRole.viewer);

    expect(result.isErr, isTrue);
    expect(repo.upserted, isEmpty);
  });

  test('pause sets active=false, preserving role and email', () async {
    const user = AllowedUser(
      email: 'p@example.com',
      role: UserRole.creator,
      active: true,
      note: 'VIP',
    );
    final repo = FakeAdminAllowlistRepository(seed: const [user]);
    final container = containerWith(repo);

    final result = await controllerOf(container).pause(user);

    expect(result.isOk, isTrue);
    final saved = repo.upserted.single;
    expect(saved.active, isFalse);
    expect(saved.role, UserRole.creator);
    expect(saved.email, 'p@example.com');
    expect(saved.note, 'VIP');
  });

  test('resume sets active=true', () async {
    const user = AllowedUser(
      email: 'p@example.com',
      role: UserRole.viewer,
      active: false,
    );
    final repo = FakeAdminAllowlistRepository(seed: const [user]);
    final container = containerWith(repo);

    final result = await controllerOf(container).resume(user);

    expect(result.isOk, isTrue);
    expect(repo.upserted.single.active, isTrue);
  });

  test('changeRole flips the role only', () async {
    const user = AllowedUser(
      email: 'p@example.com',
      role: UserRole.viewer,
      active: true,
    );
    final repo = FakeAdminAllowlistRepository(seed: const [user]);
    final container = containerWith(repo);

    final result = await controllerOf(
      container,
    ).changeRole(user, UserRole.creator);

    expect(result.isOk, isTrue);
    final saved = repo.upserted.single;
    expect(saved.role, UserRole.creator);
    expect(saved.active, isTrue);
  });

  test('revoke removes the invite by email', () async {
    const user = AllowedUser(email: 'p@example.com', role: UserRole.creator);
    final repo = FakeAdminAllowlistRepository(seed: const [user]);
    final container = containerWith(repo);

    final result = await controllerOf(container).revoke('p@example.com');

    expect(result.isOk, isTrue);
    expect(repo.removed, ['p@example.com']);
  });

  test(
    'a failing upsert surfaces the failure and leaves state in error',
    () async {
      final repo = FakeAdminAllowlistRepository()
        ..upsertResult = const Result.err(
          AuthFailure('Admin access required.'),
        );
      final container = containerWith(repo);

      final result = await controllerOf(
        container,
      ).invite(email: 'x@example.com', role: UserRole.viewer);

      expect(result.isErr, isTrue);
      expect(container.read(adminAllowlistControllerProvider).hasError, isTrue);
    },
  );
}
