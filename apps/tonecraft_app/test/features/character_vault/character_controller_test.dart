import 'dart:typed_data';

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
          );

      expect(result.isOk, isTrue);
      expect(repo.created, hasLength(1));
      final c = repo.created.single;
      expect(c.ownerId, 'uid-1');
      expect(c.name, 'Luna');
      expect(c.source, CharacterSource.uploaded);
      expect(c.isGlobal, isTrue);
      expect(c.images, isEmpty);
      expect(c.mainImage, isNull);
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
    source: CharacterSource.uploaded,
    styleDna: 'Teal cloak',
    lipSyncStyle: 'Expressive',
    accentColor: '#2563EB',
    images: const [
      CharacterImage(url: 'https://img/1.png', view: CharacterImageView.main),
    ],
    usedInProjects: 2,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  test('updateDetails persists edited name and style DNA', () async {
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
          styleDna: 'Teal cloak, silver hem',
        );

    expect(result.isOk, isTrue);
    final saved = repo.updated.single;
    expect(saved.id, 'char_abc123'); // id preserved
    expect(saved.name, 'Luna Star');
    expect(saved.styleDna, 'Teal cloak, silver hem');
    // Untouched fields carry over.
    expect(saved.referenceImages, ['https://img/1.png']);
    expect(saved.mainImage?.view, CharacterImageView.main);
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
          styleDna: 'something',
        );

    expect(result.isErr, isTrue);
    expect(repo.updated, isEmpty);
  });

  ProviderContainer galleryContainer(
    FakeCharacterRepository repo,
    FakeCharacterImageUploader up,
  ) {
    final c = ProviderContainer(
      overrides: [
        authStateProvider.overrideWith((ref) => Stream.value(tUser)),
        characterRepositoryProvider.overrideWithValue(repo),
        characterImageUploaderProvider.overrideWithValue(up),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('createFromDescription uploads the optional main image', () async {
    final repo = FakeCharacterRepository();
    final up = FakeCharacterImageUploader();
    final container = galleryContainer(repo, up);
    await container.read(authStateProvider.future);

    await container
        .read(characterVaultControllerProvider.notifier)
        .createFromDescription(
          name: 'Luna',
          description: 'owl',
          mainImageBytes: validCharacterPng(),
        );

    final c = repo.created.single;
    expect(up.views, [CharacterImageView.main]);
    expect(up.contentTypes, ['image/png']); // from the bytes, not a guess
    expect(c.mainImage?.view, CharacterImageView.main);
    expect(c.images, hasLength(1));
  });

  test('createFromDescription rejects a GIF with the exact reason', () async {
    final repo = FakeCharacterRepository();
    final up = FakeCharacterImageUploader();
    final container = galleryContainer(repo, up);
    await container.read(authStateProvider.future);

    final r = await container
        .read(characterVaultControllerProvider.notifier)
        .createFromDescription(
          name: 'Luna',
          description: 'owl',
          mainImageBytes: Uint8List.fromList('GIF89a............'.codeUnits),
        );

    expect(r.isOk, isFalse);
    expect(r.fold((f) => f.message, (_) => ''), contains('a GIF'));
    expect(up.views, isEmpty);
    expect(repo.created, isEmpty);
  });

  test('setImage rejects a too-small image and states the size', () async {
    final repo = FakeCharacterRepository();
    final up = FakeCharacterImageUploader();
    final container = galleryContainer(repo, up);
    await container.read(authStateProvider.future);
    final r = await container
        .read(characterVaultControllerProvider.notifier)
        .setImage(
          character: existing(),
          view: CharacterImageView.back,
          bytes: validCharacterPng(width: 300, height: 400),
        );
    expect(r.fold((f) => f.message, (_) => ''), contains('300×400'));
    expect(up.views, isEmpty);
  });

  test('setImage adds a back view and keeps main first', () async {
    final repo = FakeCharacterRepository();
    final up = FakeCharacterImageUploader();
    final container = galleryContainer(repo, up);
    await container.read(authStateProvider.future);

    final result = await container
        .read(characterVaultControllerProvider.notifier)
        .setImage(
          character: existing(),
          view: CharacterImageView.back,
          bytes: validCharacterPng(),
        );

    expect(result.isOk, isTrue);
    final saved = repo.updated.single;
    expect(saved.images.map((i) => i.view), [
      CharacterImageView.main,
      CharacterImageView.back,
    ]);
    // API consumers read plain URLs, main first.
    expect(saved.referenceImages.first, 'https://img/1.png');
  });

  test(
    'setImage on an existing view replaces it instead of duplicating',
    () async {
      final repo = FakeCharacterRepository();
      final up = FakeCharacterImageUploader();
      final container = galleryContainer(repo, up);
      await container.read(authStateProvider.future);

      await container
          .read(characterVaultControllerProvider.notifier)
          .setImage(
            character: existing(),
            view: CharacterImageView.main,
            bytes: validCharacterPng(),
          );

      final saved = repo.updated.single;
      expect(saved.images, hasLength(1));
      expect(saved.mainImage!.url, isNot('https://img/1.png'));
    },
  );

  test('removeImage drops only that view', () async {
    final repo = FakeCharacterRepository();
    final container = galleryContainer(repo, FakeCharacterImageUploader());
    await container.read(authStateProvider.future);

    await container
        .read(characterVaultControllerProvider.notifier)
        .removeImage(character: existing(), view: CharacterImageView.main);

    expect(repo.updated.single.images, isEmpty);
  });
}
