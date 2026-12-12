import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import 'credit_ledger_dto.dart';

/// Firestore implementation of [LedgerRepository] over `/creditLedger`. The
/// rules only permit an owner to list their own entries, so every query filters
/// `ownerId == ownerId`; results are sorted newest-first in memory (no composite
/// index needed when a `projectId` filter is added).
class FirestoreLedgerRepository implements LedgerRepository {
  FirestoreLedgerRepository(this._db);

  final FirebaseFirestore _db;

  @override
  Stream<List<CreditLedgerEntry>> watchLedger(
    String ownerId, {
    String? projectId,
  }) {
    Query<Map<String, dynamic>> query = _db
        .collection('creditLedger')
        .where('ownerId', isEqualTo: ownerId);
    if (projectId != null) {
      query = query.where('projectId', isEqualTo: projectId);
    }
    return query.snapshots().map((qs) {
      final list = qs.docs
          .map((d) => CreditLedgerDto.fromFirestore(d.id, d.data()))
          .toList();
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    });
  }
}
