import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../auth/presentation/auth_providers.dart';
import '../../character_vault/presentation/character_providers.dart'
    show characterGenerationRepositoryProvider, charactersStreamProvider;
import '../../character_vault/data/firebase_character_image_uploader.dart';
import '../../../design_system/asset_editor/asset_editor_view.dart'
    show kAssetInfoMaxLength;
import '../data/location_wire.dart';
import '../data/firestore_location_repository.dart';

final locationRepositoryProvider = Provider<LocationRepository>(
  (ref) => FirestoreLocationRepository(FirebaseFirestore.instance),
);

/// Live list of the signed-in owner's locations (Global + project-scoped).
/// Kept alive so the API repositories can read the latest snapshot synchronously.
final locationsStreamProvider = StreamProvider<List<Location>>((ref) {
  final uid = ref.watch(authStateProvider).valueOrNull?.uid;
  if (uid == null) return Stream.value(const []);
  return ref.watch(locationRepositoryProvider).watchLocations(uid);
});

/// Uploads location reference images to Storage `locations/{uid}/{id}/...`.
final locationImageUploaderProvider = Provider<CharacterImageUploader>(
  (ref) => FirebaseCharacterImageUploader(
    FirebaseStorage.instance,
    folder: 'locations',
  ),
);

/// Synchronous snapshot of the owner's locations for the API repositories.
final locationSupplierProvider = Provider<LocationSupplier>(
  (ref) =>
      () => ref.read(locationsStreamProvider).valueOrNull ?? const [],
);

String newLocationId() {
  final rand = Random.secure();
  final hex = List.generate(
    5,
    (_) => rand.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
  return 'loc_$hex';
}

/// Why a tag cannot be used, or null if it is free. Tags are unique across the
/// owner's characters AND locations (case-insensitive) so '@Tag' is unambiguous.
String? tagConflict({
  required String tag,
  required Iterable<Character> characters,
  required Iterable<Location> locations,
  String? exceptId,
}) {
  if (!Tag.isValid(tag)) {
    return 'Use letters, digits or _ and start with a letter (e.g. @Mimi).';
  }
  final k = Tag.key(tag);
  final taken =
      characters.any((c) => c.id != exceptId && Tag.key(c.handle) == k) ||
      locations.any((l) => l.id != exceptId && Tag.key(l.tag) == k);
  return taken
      ? '$tag is already used by another character or location.'
      : null;
}

/// A [ValidationFailure] naming every '@Tag' in [texts] that is neither a
/// character nor a location (project or global), or null when all resolve.
/// Returns null while the libraries are still loading so a slow stream never
/// blocks the user with a false positive.
ValidationFailure? unresolvedTagFailure(
  Iterable<String> texts, {
  required AsyncValue<List<Character>> characters,
  required AsyncValue<List<Location>> locations,
  String? projectId,
}) {
  if (!characters.hasValue || !locations.hasValue) return null;
  // With a [projectId], only global items and that project's own count: a
  // character or place private to another project is not available here.
  bool visible(bool isGlobal, String? owner) =>
      projectId == null || isGlobal || owner == projectId;
  final known = <String>{
    for (final c in characters.requireValue)
      if (visible(c.isGlobal, c.projectId)) Tag.key(c.handle),
    for (final l in locations.requireValue)
      if (visible(l.isGlobal, l.projectId)) Tag.key(l.tag),
  };
  final bad = <String>{};
  for (final t in texts) {
    bad.addAll(Tag.unresolved(t, known));
  }
  if (bad.isEmpty) return null;
  return ValidationFailure(
    'Unknown ${bad.length == 1 ? 'tag' : 'tags'}: ${bad.join(', ')}. Add '
    '${bad.length == 1 ? 'it' : 'them'} as a character or location (this '
    'project or global), or fix the script.',
    code: 'unknown_tag',
  );
}

/// Create / update / delete locations.
class LocationController extends AutoDisposeAsyncNotifier<void> {
  @override
  Future<void> build() async {}

  LocationRepository get _repo => ref.read(locationRepositoryProvider);

  Future<Result<Location>> save({
    Location? existing,
    required String name,
    required String description,
    required List<String> referenceImages,
    String? projectId,
    required List<Character> characters,
    required List<Location> locations,
  }) async {
    final uid = ref.read(authStateProvider).valueOrNull?.uid;
    if (uid == null) {
      return Result.err(const PermissionFailure('Sign in first.'));
    }
    if (description.trim().length > kAssetInfoMaxLength) {
      return Result.err(
        ValidationFailure(
          'Location info is ${description.trim().length} characters; the '
          'limit is $kAssetInfoMaxLength. Please shorten it.',
        ),
      );
    }
    final tag = existing?.tag.isNotEmpty == true
        ? existing!.tag
        : Tag.make(name);
    final conflict = tagConflict(
      tag: tag,
      characters: characters,
      locations: locations,
      exceptId: existing?.id,
    );
    if (conflict != null) return Result.err(ValidationFailure(conflict));
    final now = DateTime.now();
    if (existing != null) {
      return _repo.updateLocation(
        existing.copyWith(
          name: name.trim(),
          description: description.trim(),
          referenceImages: referenceImages,
          updatedAt: now,
        ),
      );
    }
    return _repo.createLocation(
      Location(
        id: newLocationId(),
        ownerId: uid,
        projectId: projectId,
        name: name.trim(),
        tag: tag,
        description: description.trim(),
        referenceImages: referenceImages,
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  /// Create a project place from an AI suggestion. With [generate] the AI also
  /// paints its reference image (uses image credits); otherwise only the
  /// written description is saved and art can be added later.
  Future<Result<Location>> createSuggested({
    required String name,
    required String description,
    required String projectId,
    bool generate = false,
  }) async {
    final characters =
        ref.read(charactersStreamProvider).valueOrNull ?? const [];
    final locations = ref.read(locationsStreamProvider).valueOrNull ?? const [];
    var images = <String>[];
    if (generate) {
      final gen = await ref
          .read(characterGenerationRepositoryProvider)
          .generate(
            name: name,
            prompt: description.isEmpty ? name : description,
            projectId: projectId,
            kind: 'location',
          );
      switch (gen) {
        case Ok<GeneratedCharacter>(:final value):
          images = [value.referenceImageUrl];
        case Err<GeneratedCharacter>(:final failure):
          return Result.err(failure);
      }
    }
    return save(
      name: name,
      description: description.isEmpty ? name : description,
      referenceImages: images,
      projectId: projectId,
      characters: characters,
      locations: locations,
    );
  }

  Future<Result<Location>> makeGlobal(Location l) => _repo.updateLocation(
    l.copyWith(makeGlobal: true, updatedAt: DateTime.now()),
  );

  Future<Result<void>> delete(String id) => _repo.deleteLocation(id);
}

final locationControllerProvider =
    AutoDisposeAsyncNotifierProvider<LocationController, void>(
      LocationController.new,
    );
