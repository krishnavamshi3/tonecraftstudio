import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../core/di/core_providers.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../location_vault/presentation/location_providers.dart'
    show tagConflict, locationsStreamProvider;
import '../../../design_system/asset_editor/asset_editor_view.dart'
    show kAssetInfoMaxLength;
import '../data/api_character_generation_repository.dart';
import '../data/firebase_character_image_uploader.dart';
import '../data/firestore_character_repository.dart';
import '../data/image_package_character_image_processor.dart';

final characterRepositoryProvider = Provider<CharacterRepository>((ref) {
  return FirestoreCharacterRepository(FirebaseFirestore.instance);
});

final characterImageUploaderProvider = Provider<CharacterImageUploader>((ref) {
  return FirebaseCharacterImageUploader(FirebaseStorage.instance);
});

/// Validates + shrinks picked images against [CharacterImagePolicy].
final characterImagePreparerProvider = Provider<CharacterImagePreparer>(
  (ref) => const CharacterImagePreparer(ImagePackageCharacterImageProcessor()),
);

final characterGenerationRepositoryProvider =
    Provider<CharacterGenerationRepository>((ref) {
      return ApiCharacterGenerationRepository(ref.watch(apiClientProvider));
    });

/// Live list of the signed-in owner's characters.
final charactersStreamProvider = StreamProvider.autoDispose<List<Character>>((
  ref,
) {
  final uid = ref.watch(authStateProvider).valueOrNull?.uid;
  if (uid == null) return Stream.value(const []);
  return ref.watch(characterRepositoryProvider).watchCharacters(uid);
});

/// Generate a URL-safe character id (matches firestore.rules `isValidId`).
String newCharacterId() {
  final rand = Random.secure();
  final hex = List.generate(
    5,
    (_) => rand.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
  return 'char_$hex';
}

/// Create / generate / delete actions for the vault.
class CharacterVaultController extends AutoDisposeAsyncNotifier<void> {
  @override
  FutureOr<void> build() {}

  CharacterRepository get _repo => ref.read(characterRepositoryProvider);
  CharacterGenerationRepository get _gen =>
      ref.read(characterGenerationRepositoryProvider);
  CharacterImageUploader get _uploader =>
      ref.read(characterImageUploaderProvider);
  CharacterImagePreparer get _preparer =>
      ref.read(characterImagePreparerProvider);

  /// Create a character from a written description (no AI image).
  Future<Result<Character>> createFromDescription({
    required String name,
    required String description,
    String? projectId,
    Uint8List? mainImageBytes,
  }) async {
    final uid = ref.read(authStateProvider).valueOrNull?.uid;
    if (uid == null) {
      return const Result.err(AuthFailure('You must be signed in.'));
    }
    final now = DateTime.now();
    final id = newCharacterId();
    return _withState(() async {
      final images = <CharacterImage>[];
      if (mainImageBytes != null) {
        final prepared = await _preparer.prepare(
          mainImageBytes,
          CharacterImageView.main,
        );
        if (prepared case Err<PreparedCharacterImage>(:final failure)) {
          return Result.err(failure);
        }
        final img = (prepared as Ok<PreparedCharacterImage>).value;
        final up = await _uploader.upload(
          bytes: img.bytes,
          ownerId: uid,
          characterId: id,
          view: CharacterImageView.main,
          contentType: img.contentType,
        );
        switch (up) {
          case Ok<String>(:final value):
            images.add(
              CharacterImage(url: value, view: CharacterImageView.main),
            );
          case Err<String>(:final failure):
            return Result.err(failure);
        }
      }
      return _repo.createCharacter(
        Character(
          id: id,
          ownerId: uid,
          projectId: projectId,
          name: name.trim(),
          source: CharacterSource.uploaded,
          styleDna: description.trim(),
          lipSyncStyle:
              'Expressive actions, playful gestures, and clear reactions responding to the rhyme.',
          accentColor: '#2563EB',
          images: images,
          usedInProjects: 0,
          createdAt: now,
          updatedAt: now,
        ),
      );
    });
  }

  /// Generate AI reference art (server-side) then persist the character.
  Future<Result<Character>> generateAndSave({
    required String name,
    required String prompt,
    String? imageModel,
    String? imageSize,
    String? projectId,

    /// 'character' (default) or 'prop' (a recurring object, e.g. a red toy).
    String kind = 'character',
  }) async {
    final uid = ref.read(authStateProvider).valueOrNull?.uid;
    if (uid == null) {
      return const Result.err(AuthFailure('You must be signed in.'));
    }
    return _withState(() async {
      final gen = await _gen.generate(
        name: name,
        prompt: prompt,
        imageModel: imageModel,
        imageSize: imageSize,
        projectId: projectId,
        kind: kind,
      );
      return gen.flatMapFuture((draft) {
        final now = DateTime.now();
        return _repo.createCharacter(
          Character(
            id: newCharacterId(),
            ownerId: uid,
            projectId: projectId,
            name: name.trim(),
            source: CharacterSource.aiGenerated,
            styleDna: draft.styleDna,
            lipSyncStyle:
                'Expressive actions, playful gestures, and clear reactions responding to the rhyme.',
            accentColor: '#2563EB',
            images: [
              CharacterImage(
                url: draft.referenceImageUrl,
                view: CharacterImageView.main,
              ),
            ],
            usedInProjects: 0,
            createdAt: now,
            updatedAt: now,
          ),
        );
      });
    });
  }

  /// Persist the Flow-style editor: create (when [existing] is null) or update.
  /// [imageUrl] becomes the main image; other gallery views are kept. Tags are
  /// unique across the owner's characters AND locations.
  Future<Result<Character>> saveFromEditor({
    required String id,
    Character? existing,
    required String name,
    required String info,
    required String? projectId,
    required String? imageUrl,
    required bool aiGenerated,
    String? parentCharacterId,
    List<String> memberCharacterIds = const [],
  }) async {
    final uid = ref.read(authStateProvider).valueOrNull?.uid;
    if (uid == null) {
      return const Result.err(AuthFailure('You must be signed in.'));
    }
    final trimmed = name.trim();
    if (trimmed.isEmpty || info.trim().isEmpty) {
      return const Result.err(
        ValidationFailure('Name and character info are required.'),
      );
    }
    if (info.trim().length > kAssetInfoMaxLength) {
      return Result.err(
        ValidationFailure(
          'Character info is ${info.trim().length} characters; the limit is '
          '$kAssetInfoMaxLength. Please shorten it.',
        ),
      );
    }
    final tag = (existing?.tag.isNotEmpty ?? false)
        ? existing!.tag
        : Tag.make(trimmed);
    final conflict = tagConflict(
      tag: tag,
      characters: ref.read(charactersStreamProvider).valueOrNull ?? const [],
      locations: ref.read(locationsStreamProvider).valueOrNull ?? const [],
      exceptId: id,
    );
    if (conflict != null) return Result.err(ValidationFailure(conflict));
    final others = [
      for (final i in existing?.images ?? const <CharacterImage>[])
        if (i.view != CharacterImageView.main) i,
    ];
    final images = [
      if (imageUrl != null)
        CharacterImage(url: imageUrl, view: CharacterImageView.main),
      ...others,
    ];
    final now = DateTime.now();
    return _withState(() {
      if (existing != null) {
        return _repo.updateCharacter(
          existing.copyWith(
            name: trimmed,
            tag: tag,
            styleDna: info.trim(),
            images: images,
            updatedAt: now,
          ),
        );
      }
      return _repo.createCharacter(
        Character(
          id: id,
          ownerId: uid,
          projectId: projectId,
          parentCharacterId: parentCharacterId,
          memberCharacterIds: memberCharacterIds,
          name: trimmed,
          tag: tag,
          source: aiGenerated
              ? CharacterSource.aiGenerated
              : CharacterSource.uploaded,
          styleDna: info.trim(),
          lipSyncStyle:
              'Expressive actions, playful gestures, and clear reactions responding to the rhyme.',
          accentColor: '#2563EB',
          images: images,
          usedInProjects: 0,
          createdAt: now,
          updatedAt: now,
        ),
      );
    });
  }

  /// Edit an existing character's details (name, style DNA). Ownership is
  /// enforced by firestore.rules; the entity keeps its id, source and images.
  Future<Result<Character>> updateDetails({
    required Character character,
    required String name,
    required String styleDna,
  }) async {
    final trimmedName = name.trim();
    final trimmedDna = styleDna.trim();
    if (trimmedName.isEmpty || trimmedDna.isEmpty) {
      return const Result.err(
        ValidationFailure('Name and description are required.'),
      );
    }
    return _withState(
      () => _repo.updateCharacter(
        character.copyWith(
          name: trimmedName,
          styleDna: trimmedDna,
          updatedAt: DateTime.now(),
        ),
      ),
    );
  }

  /// Promote a project-scoped character to the Global Vault so other projects
  /// can use it. It keeps its id, so it stays in the project's cast.
  Future<Result<Character>> makeGlobal(Character character) {
    if (character.isGlobal) return Future.value(Result.ok(character));
    return _withState(
      () => _repo.updateCharacter(
        character.copyWith(makeGlobal: true, updatedAt: DateTime.now()),
      ),
    );
  }

  /// Upload [bytes] as the [view] image of [character], replacing any existing
  /// image for that view, and persist the gallery (main image always first).
  Future<Result<Character>> setImage({
    required Character character,
    required CharacterImageView view,
    required Uint8List bytes,
  }) {
    return _withState(() async {
      final prepared = await _preparer.prepare(bytes, view);
      if (prepared case Err<PreparedCharacterImage>(:final failure)) {
        return Result.err(failure);
      }
      final img = (prepared as Ok<PreparedCharacterImage>).value;
      final up = await _uploader.upload(
        bytes: img.bytes,
        ownerId: character.ownerId,
        characterId: character.id,
        view: view,
        contentType: img.contentType,
      );
      if (up case Err<String>(:final failure)) return Result.err(failure);
      final url = (up as Ok<String>).value;
      return _repo.updateCharacter(
        character.copyWith(
          images: [
            ...character.images.where((i) => i.view != view),
            CharacterImage(url: url, view: view),
          ],
          updatedAt: DateTime.now(),
        ),
      );
    });
  }

  /// Remove the [view] image from [character]'s gallery.
  Future<Result<Character>> removeImage({
    required Character character,
    required CharacterImageView view,
  }) {
    return _withState(
      () => _repo.updateCharacter(
        character.copyWith(
          images: character.images.where((i) => i.view != view).toList(),
          updatedAt: DateTime.now(),
        ),
      ),
    );
  }

  Future<Result<void>> delete(String id) async {
    return _withState(() => _repo.deleteCharacter(id));
  }

  Future<Result<T>> _withState<T>(Future<Result<T>> Function() action) async {
    // Auto-dispose notifiers are only `read` by sheets/buttons, so nothing
    // listens during the await; hold the provider alive until state is written.
    final link = ref.keepAlive();
    try {
      state = const AsyncLoading();
      final result = await action();
      state = result.fold(
        (f) => AsyncError(f, StackTrace.current),
        (_) => const AsyncData(null),
      );
      return result;
    } finally {
      link.close();
    }
  }
}

final characterVaultControllerProvider =
    AutoDisposeAsyncNotifierProvider<CharacterVaultController, void>(
      CharacterVaultController.new,
    );

/// Small async chaining helper over [Result].
extension on Result<GeneratedCharacter> {
  Future<Result<T>> flatMapFuture<T>(
    Future<Result<T>> Function(GeneratedCharacter) next,
  ) async {
    return switch (this) {
      Ok<GeneratedCharacter>(:final value) => await next(value),
      Err<GeneratedCharacter>(:final failure) => Result.err(failure),
    };
  }
}
