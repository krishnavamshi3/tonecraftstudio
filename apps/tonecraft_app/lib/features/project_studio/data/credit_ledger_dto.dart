import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

/// Maps a `/creditLedger/{id}` document to [CreditLedgerEntry]. Keys mirror
/// firestore.rules `isValidCreditLedgerEntry`.
class CreditLedgerDto {
  const CreditLedgerDto._();

  static CreditLedgerEntry fromFirestore(String id, Map<String, dynamic> data) {
    return CreditLedgerEntry(
      id: id,
      ownerId: data['ownerId'] as String? ?? '',
      projectId: data['projectId'] as String? ?? '',
      projectTitle: data['projectTitle'] as String? ?? '',
      action: data['action'] as String? ?? '',
      model: data['model'] as String? ?? '',
      credits: (data['credits'] as num?)?.toInt() ?? 0,
      estimatedUsd: (data['estimatedUsd'] as num?)?.toDouble() ?? 0,
      createdAt: _ts(data['createdAt']),
    );
  }

  static DateTime _ts(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return DateTime.fromMillisecondsSinceEpoch(0);
  }
}
