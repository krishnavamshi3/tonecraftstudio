import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import 'character_dto.dart';

/// Firestore implementation of [CharacterRepository]. CRUD runs client-side;
/// ownership + validation are enforced by firestore.rules. Results are sorted
/// newest-first in memory to avoid requiring a composite index.
class FirestoreCharacterRepository implements CharacterRepository {
  FirestoreCharacterRepository(this._db);

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _col =>
      _db.collection('characters');

  List<Character> _mapDocs(
    Iterable<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    final list = docs
        .map((d) => CharacterDto.fromFirestore(d.id, d.data()))
        .toList();
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  @override
  Stream<List<Character>> watchCharacters(String ownerId) {
    return _col
        .where('ownerId', isEqualTo: ownerId)
        .snapshots()
        .map((qs) => _mapDocs(qs.docs));
  }

  @override
  Future<Result<List<Character>>> listCharacters(String ownerId) async {
    try {
      final qs = await _col.where('ownerId', isEqualTo: ownerId).get();
      return Result.ok(_mapDocs(qs.docs));
    } on FirebaseException catch (e) {
      return Result.err(_map(e));
    }
  }

  @override
  Future<Result<Character>> createCharacter(Character character) async {
    try {
      await _col
          .doc(character.id)
          .set(CharacterDto.toCreateMap(character, character.ownerId));
      final saved = await _col.doc(character.id).get();
      return Result.ok(
        CharacterDto.fromFirestore(saved.id, saved.data() ?? const {}),
      );
    } on FirebaseException catch (e) {
      return Result.err(_map(e));
    }
  }

  @override
  Future<Result<Character>> updateCharacter(Character character) async {
    try {
      await _col.doc(character.id).update(CharacterDto.toUpdateMap(character));
      final saved = await _col.doc(character.id).get();
      return Result.ok(
        CharacterDto.fromFirestore(saved.id, saved.data() ?? const {}),
      );
    } on FirebaseException catch (e) {
      return Result.err(_map(e));
    }
  }

  @override
  Future<Result<void>> deleteCharacter(String id) async {
    try {
      await _col.doc(id).delete();
      return const Result.ok(null);
    } on FirebaseException catch (e) {
      return Result.err(_map(e));
    }
  }

  Failure _map(FirebaseException e) {
    if (e.code == 'permission-denied') {
      return PermissionFailure(
        'You do not have access to this character.',
        code: e.code,
        cause: e,
      );
    }
    return ServerFailure(
      e.message ?? 'Character store error.',
      code: e.code,
      cause: e,
    );
  }
}
