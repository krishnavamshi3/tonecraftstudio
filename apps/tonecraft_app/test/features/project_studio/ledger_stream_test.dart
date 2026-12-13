import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';
import 'package:tonecraft_app/features/auth/presentation/auth_providers.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_providers.dart';

import '../../support/fakes.dart';

CreditLedgerEntry _entry({
  required String id,
  required String projectId,
  int credits = 8,
}) => CreditLedgerEntry(
  id: id,
  ownerId: 'uid-1',
  projectId: projectId,
  projectTitle: 'Twinkle',
  action: 'Scene charge',
  model: 'gemini-omni-1.2-flash',
  credits: credits,
  estimatedUsd: usdForCredits(credits),
  createdAt: DateTime(2026, 12, 11),
);

void main() {
  test(
    'accountLedgerStreamProvider returns all of the owner\'s entries',
    () async {
      final ledger = FakeLedgerRepository(
        entries: [
          _entry(id: 'led_1', projectId: 'proj_abc123'),
          _entry(id: 'led_2', projectId: 'vault'),
        ],
      );
      final container = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(tUser)),
          ledgerRepositoryProvider.overrideWithValue(ledger),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authStateProvider.future);

      final entries = await container.read(accountLedgerStreamProvider.future);

      expect(entries.map((e) => e.id), ['led_1', 'led_2']);
      expect(ledger.lastProjectId, isNull);
      expect(ledger.lastOwnerId, 'uid-1');
    },
  );

  test('projectLedgerStreamProvider scopes to owner + project', () async {
    final ledger = FakeLedgerRepository(
      entries: [
        _entry(id: 'led_1', projectId: 'proj_abc123'),
        _entry(id: 'led_2', projectId: 'proj_other'),
      ],
    );
    final container = ProviderContainer(
      overrides: [
        authStateProvider.overrideWith((ref) => Stream.value(tUser)),
        ledgerRepositoryProvider.overrideWithValue(ledger),
      ],
    );
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    final entries = await container.read(
      projectLedgerStreamProvider('proj_abc123').future,
    );

    expect(entries.map((e) => e.id), ['led_1']);
    expect(ledger.lastProjectId, 'proj_abc123');
    expect(ledger.lastOwnerId, 'uid-1');
  });

  test('signed-out yields an empty ledger', () async {
    final ledger = FakeLedgerRepository(
      entries: [_entry(id: 'led_1', projectId: 'proj_abc123')],
    );
    final container = ProviderContainer(
      overrides: [
        authStateProvider.overrideWith((ref) => Stream.value(null)),
        ledgerRepositoryProvider.overrideWithValue(ledger),
      ],
    );
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    final entries = await container.read(
      projectLedgerStreamProvider('proj_abc123').future,
    );
    expect(entries, isEmpty);
  });
}
