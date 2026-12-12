import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../core/di/core_providers.dart';
import '../../auth/presentation/auth_providers.dart';
import '../data/api_character_generation_repository.dart';
import '../data/firestore_character_repository.dart';

final characterRepositoryProvider = Provider<CharacterRepository>((ref) {
  return FirestoreCharacterRepository(FirebaseFirestore.instance);
});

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

  /// Create a character from a written description (no AI image).
  Future<Result<Character>> createFromDescription({
    required String name,
    required String description,
    CharacterRole role = CharacterRole.actionPerformer,
    String? projectId,
  }) async {
    final uid = ref.read(authStateProvider).valueOrNull?.uid;
    if (uid == null) {
      return const Result.err(AuthFailure('You must be signed in.'));
    }
    final now = DateTime.now();
    final character = Character(
      id: newCharacterId(),
      ownerId: uid,
      projectId: projectId,
      name: name.trim(),
      role: role,
      source: CharacterSource.uploaded,
      styleDna: description.trim(),
      lipSyncStyle:
          'Expressive actions, playful gestures, and clear reactions responding to the rhyme.',
      accentColor: '#2563EB',
      referenceImages: const [],
      usedInProjects: 0,
      createdAt: now,
      updatedAt: now,
    );
    return _withState(() => _repo.createCharacter(character));
  }

  /// Generate AI reference art (server-side) then persist the character.
  Future<Result<Character>> generateAndSave({
    required String name,
    required String prompt,
    CharacterRole role = CharacterRole.actionPerformer,
    String? imageModel,
    String? imageSize,
    String? projectId,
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
      );
      return gen.flatMapFuture((draft) {
        final now = DateTime.now();
        return _repo.createCharacter(
          Character(
            id: newCharacterId(),
            ownerId: uid,
            projectId: projectId,
            name: name.trim(),
            role: role,
            source: CharacterSource.aiGenerated,
            styleDna: draft.styleDna,
            lipSyncStyle:
                'Expressive actions, playful gestures, and clear reactions responding to the rhyme.',
            accentColor: '#2563EB',
            referenceImages: [draft.referenceImageUrl],
            usedInProjects: 0,
            createdAt: now,
            updatedAt: now,
          ),
        );
      });
    });
  }

  /// Edit an existing character's details (name, role, style DNA). Ownership is
  /// enforced by firestore.rules; the entity keeps its id, source and images.
  Future<Result<Character>> updateDetails({
    required Character character,
    required String name,
    required CharacterRole role,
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
          role: role,
          styleDna: trimmedDna,
          updatedAt: DateTime.now(),
        ),
      ),
    );
  }

  Future<Result<void>> delete(String id) async {
    return _withState(() => _repo.deleteCharacter(id));
  }

  Future<Result<T>> _withState<T>(Future<Result<T>> Function() action) async {
    state = const AsyncLoading();
    final result = await action();
    state = result.fold(
      (f) => AsyncError(f, StackTrace.current),
      (_) => const AsyncData(null),
    );
    return result;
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
