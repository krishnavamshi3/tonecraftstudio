import '../entities/credit_ledger_entry.dart';

/// Read access to the signed-in owner's append-only credit ledger
/// (`/creditLedger`). Entries are written server-side (Admin SDK) after each
/// billed action; the client only reads its own, newest first.
abstract interface class LedgerRepository {
  /// Live ledger for [ownerId], optionally narrowed to one [projectId].
  Stream<List<CreditLedgerEntry>> watchLedger(
    String ownerId, {
    String? projectId,
  });
}
