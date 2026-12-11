import 'package:equatable/equatable.dart';

import 'credit.dart';

/// One append-only credit charge, written server-side after a billed action.
/// Mirrors firestore.rules `isValidCreditLedgerEntry` (`/creditLedger/{id}`).
class CreditLedgerEntry extends Equatable {
  const CreditLedgerEntry({
    required this.id,
    required this.ownerId,
    required this.projectId,
    required this.projectTitle,
    required this.action,
    required this.model,
    required this.credits,
    required this.estimatedUsd,
    required this.createdAt,
  });

  final String id;
  final String ownerId;
  final String projectId;
  final String projectTitle;
  final String action;
  final String model;
  final int credits;
  final double estimatedUsd;
  final DateTime createdAt;

  @override
  List<Object?> get props => [
    id,
    ownerId,
    projectId,
    projectTitle,
    action,
    model,
    credits,
    estimatedUsd,
    createdAt,
  ];
}

/// Aggregate spend over a set of ledger entries.
class CreditSummary {
  const CreditSummary({required this.totalCredits, required this.entryCount});

  factory CreditSummary.of(Iterable<CreditLedgerEntry> entries) {
    var credits = 0;
    var count = 0;
    for (final e in entries) {
      credits += e.credits;
      count += 1;
    }
    return CreditSummary(totalCredits: credits, entryCount: count);
  }

  final int totalCredits;
  final int entryCount;

  double get totalUsd => usdForCredits(totalCredits);
}
