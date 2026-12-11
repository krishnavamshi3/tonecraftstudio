import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';
import 'package:tonecraft_app/features/auth/presentation/auth_providers.dart';
import 'package:tonecraft_app/features/character_vault/presentation/character_providers.dart';

import '../../support/fakes.dart';

void main() {
  test('newCharacterId matches the firestore.rules id pattern', () {
    final id = newCharacterId();
    expect(id, startsWith('char_'));
    expect(RegExp(r'^[a-zA-Z0-9_\-]+$').hasMatch(id), isTrue);
    expect(id.length, lessThanOrEqualTo(128));
  });

  test(
    'createFromDescription persists a valid character for the owner',
    () async {
      final repo = FakeCharacterRepository();
      final container = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(tUser)),
          characterRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authStateProvider.future);

      final result = await container
          .read(characterVaultControllerProvider.notifier)
          .createFromDescription(
            name: 'Luna',
            description: 'Starry meadow owl girl, teal cloak',
            role: CharacterRole.leadSinger,
          );

      expect(result.isOk, isTrue);
      expect(repo.created, hasLength(1));
      final c = repo.created.single;
      expect(c.ownerId, 'uid-1');
      expect(c.name, 'Luna');
      expect(c.role, CharacterRole.leadSinger);
      expect(c.source, CharacterSource.uploaded);
      expect(c.isGlobal, isTrue);
      expect(c.referenceImages, isEmpty);
    },
  );

  test('createFromDescription without a signed-in user fails', () async {
    final repo = FakeCharacterRepository();
    final container = ProviderContainer(
      overrides: [
        authStateProvider.overrideWith((ref) => Stream.value(null)),
        characterRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    final result = await container
        .read(characterVaultControllerProvider.notifier)
        .createFromDescription(name: 'X', description: 'y');

    expect(result.isErr, isTrue);
    expect(repo.created, isEmpty);
  });

  Character existing() => Character(
    id: 'char_abc123',
    ownerId: 'uid-1',
    name: 'Luna',
    role: CharacterRole.actionPerformer,
    source: CharacterSource.uploaded,
    styleDna: 'Teal cloak',
    lipSyncStyle: 'Expressive',
    accentColor: '#2563EB',
    referenceImages: const ['https://img/1.png'],
    usedInProjects: 2,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  test('updateDetails persists edited name, role and style DNA', () async {
    final repo = FakeCharacterRepository();
    final container = ProviderContainer(
      overrides: [
        authStateProvider.overrideWith((ref) => Stream.value(tUser)),
        characterRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    final result = await container
        .read(characterVaultControllerProvider.notifier)
        .updateDetails(
          character: existing(),
          name: 'Luna Star',
          role: CharacterRole.leadSinger,
          styleDna: 'Teal cloak, silver hem',
        );

    expect(result.isOk, isTrue);
    final saved = repo.updated.single;
    expect(saved.id, 'char_abc123'); // id preserved
    expect(saved.name, 'Luna Star');
    expect(saved.role, CharacterRole.leadSinger);
    expect(saved.styleDna, 'Teal cloak, silver hem');
    // Untouched fields carry over.
    expect(saved.referenceImages, ['https://img/1.png']);
    expect(saved.source, CharacterSource.uploaded);
  });

  test('updateDetails rejects an empty name and writes nothing', () async {
    final repo = FakeCharacterRepository();
    final container = ProviderContainer(
      overrides: [
        authStateProvider.overrideWith((ref) => Stream.value(tUser)),
        characterRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);

    final result = await container
        .read(characterVaultControllerProvider.notifier)
        .updateDetails(
          character: existing(),
          name: '   ',
          role: CharacterRole.leadSinger,
          styleDna: 'something',
        );

    expect(result.isErr, isTrue);
    expect(repo.updated, isEmpty);
  });
}
