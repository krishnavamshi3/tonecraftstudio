import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import 'location_dto.dart';

/// Firestore implementation of [LocationRepository]; ownership + validation are
/// enforced by firestore.rules. Sorted newest-first in memory (no index).
class FirestoreLocationRepository implements LocationRepository {
  FirestoreLocationRepository(this._db);

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _col =>
      _db.collection('locations');

  @override
  Stream<List<Location>> watchLocations(String ownerId) {
    return _col.where('ownerId', isEqualTo: ownerId).snapshots().map((qs) {
      final list = qs.docs
          .map((d) => LocationDto.fromFirestore(d.id, d.data()))
          .toList();
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    });
  }

  @override
  Future<Result<Location>> createLocation(Location location) =>
      _write(location.id, () async {
        await _col
            .doc(location.id)
            .set(LocationDto.toCreateMap(location, location.ownerId));
      });

  @override
  Future<Result<Location>> updateLocation(Location location) =>
      _write(location.id, () async {
        await _col.doc(location.id).update(LocationDto.toUpdateMap(location));
      });

  @override
  Future<Result<void>> deleteLocation(String id) async {
    try {
      await _col.doc(id).delete();
      return const Result.ok(null);
    } on FirebaseException catch (e) {
      return Result.err(_map(e));
    }
  }

  Future<Result<Location>> _write(
    String id,
    Future<void> Function() action,
  ) async {
    try {
      await action();
      final saved = await _col.doc(id).get();
      return Result.ok(
        LocationDto.fromFirestore(saved.id, saved.data() ?? const {}),
      );
    } on FirebaseException catch (e) {
      return Result.err(_map(e));
    }
  }

  Failure _map(FirebaseException e) => e.code == 'permission-denied'
      ? PermissionFailure(
          'You do not have access to this location.',
          code: e.code,
          cause: e,
        )
      : ServerFailure(
          e.message ?? 'Location store error.',
          code: e.code,
          cause: e,
        );
}
