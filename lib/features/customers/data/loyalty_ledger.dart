import 'package:drift/drift.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/database/outbox_recorder.dart';
import 'package:gestia/core/database/tables/system_tables.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/customers/domain/loyalty.dart';
import 'package:gestia/features/pos/domain/pos_repository.dart';

/// Journal des points de fidélité, partagé par la fiche client et la caisse.
///
/// Écritures en ajout seul, chacune inscrite au journal de
/// synchronisation. Les méthodes d'écriture s'appellent dans une
/// transaction drift.
class LoyaltyLedger {
  LoyaltyLedger({
    required this._db,
    required this._ids,
    required this._clock,
    required this._deviceId,
    this.program = const LoyaltyProgram(),
  });

  final AppDatabase _db;
  final IdGenerator _ids;
  final Clock _clock;
  final String _deviceId;
  final LoyaltyProgram program;

  /// Solde de points du client.
  Future<int> balance(String customerId) {
    final t = _db.loyaltyTransactions;
    final sum = t.points.sum();
    return (_db.selectOnly(t)
          ..addColumns([sum])
          ..where(t.customerId.equals(customerId) & t.deletedAt.isNull()))
        .map((r) => r.read(sum) ?? 0)
        .getSingle();
  }

  /// Crédite les points d'un ticket payé. Une seule fois par ticket.
  Future<LoyaltyTransactionRow?> earnForOrder({
    required String customerId,
    required String orderId,
    required int paidXaf,
  }) async {
    final points = program.pointsEarned(paidXaf);
    if (points == 0) return null;
    final t = _db.loyaltyTransactions;
    final already =
        await (_db.select(t)..where(
              (x) =>
                  x.orderId.equals(orderId) &
                  x.kind.equals(LoyaltyKind.earn.name) &
                  x.deletedAt.isNull(),
            ))
            .get();
    if (already.isNotEmpty) return null;
    return await _add(
      customerId: customerId,
      orderId: orderId,
      kind: LoyaltyKind.earn,
      points: points,
    );
  }

  /// Débite [points] du solde en réduction d'un ticket. Renvoie la
  /// réduction en FCFA.
  Future<int> redeemOnOrder({
    required String customerId,
    required String orderId,
    required int points,
    required int totalXaf,
  }) async {
    if (points <= 0) return 0;
    final max = program.maxRedeemable(
      balance: await balance(customerId),
      totalXaf: totalXaf,
    );
    if (points > max) {
      throw PosException(
        max == 0
            ? 'Points insuffisants (minimum ${program.minRedeemPoints}).'
            : 'Au plus $max points utilisables sur ce ticket.',
      );
    }
    await _add(
      customerId: customerId,
      orderId: orderId,
      kind: LoyaltyKind.redeem,
      points: -points,
    );
    return program.discountXaf(points);
  }

  /// Reprend les points gagnés sur un ticket remboursé (avoir) : ceux que
  /// rapporte [refundedXaf], sans jamais reprendre plus que ce que le ticket
  /// a rapporté. Renvoie le nombre de points repris.
  Future<int> reverseForOrder({
    required String customerId,
    required String orderId,
    required int refundedXaf,
    String? note,
  }) async {
    final t = _db.loyaltyTransactions;
    final sum = t.points.sum();
    final net =
        await (_db.selectOnly(t)
              ..addColumns([sum])
              ..where(
                t.orderId.equals(orderId) &
                    t.deletedAt.isNull() &
                    t.kind.isIn([
                      LoyaltyKind.earn.name,
                      LoyaltyKind.reversal.name,
                    ]),
              ))
            .map((r) => r.read(sum) ?? 0)
            .getSingle();
    final points = program.pointsEarned(refundedXaf).clamp(0, net);
    if (points == 0) return 0;
    await _add(
      customerId: customerId,
      orderId: orderId,
      kind: LoyaltyKind.reversal,
      points: -points,
      note: note,
    );
    return points;
  }

  Future<LoyaltyTransactionRow> _add({
    required String customerId,
    required LoyaltyKind kind,
    required int points,
    String? orderId,
    String? note,
  }) async {
    final now = _clock.now();
    final row = await _db
        .into(_db.loyaltyTransactions)
        .insertReturning(
          LoyaltyTransactionsCompanion.insert(
            id: _ids.newId(),
            customerId: customerId,
            orderId: Value(orderId),
            kind: kind,
            points: points,
            note: Value(note),
            createdAt: now,
            updatedAt: now,
            originDeviceId: _deviceId,
          ),
        );
    await OutboxRecorder(_db, _clock).record(
      table: _db.loyaltyTransactions.actualTableName,
      entityId: row.id,
      operation: SyncOperation.upsert,
      payload: row.toJson(),
    );
    return row;
  }
}
