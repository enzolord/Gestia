import 'package:drift/drift.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/database/outbox_recorder.dart';
import 'package:gestia/core/database/tables/system_tables.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/audit/domain/audit_action.dart';
import 'package:gestia/features/payments/domain/cameroon_phone.dart';
import 'package:gestia/features/payments/domain/mobile_money.dart';
import 'package:gestia/features/payments/domain/mobile_money_gateway.dart';
import 'package:gestia/features/payments/domain/mobile_money_repository.dart';
import 'package:gestia/features/pos/data/order_settlement.dart';
import 'package:gestia/features/pos/domain/pos_repository.dart';

/// Mobile Money sur la base locale, avec un [MobileMoneyGateway] pour
/// joindre les opérateurs.
///
/// Les écritures en base sont faites en transaction ; les appels réseau,
/// jamais à l'intérieur d'une transaction, pour ne pas bloquer la caisse.
class DriftMobileMoneyRepository implements MobileMoneyRepository {
  DriftMobileMoneyRepository({
    required this._db,
    required this._ids,
    required this._clock,
    required this._deviceId,
    required this._gateway,
  });

  final AppDatabase _db;
  final IdGenerator _ids;
  final Clock _clock;
  final String _deviceId;
  final MobileMoneyGateway _gateway;

  OutboxRecorder get _outbox => OutboxRecorder(_db, _clock);

  late final _settlement = OrderSettlement(
    db: _db,
    ids: _ids,
    clock: _clock,
    deviceId: _deviceId,
  );

  $MobileMoneyTransactionsTable get _table => _db.mobileMoneyTransactions;

  static final _referencePattern = RegExp(r'^[A-Z0-9.\-]{6,40}$');

  // --- Encaissement par demande sur le téléphone du client ----------------

  @override
  Future<MobileMoneyTransaction> requestPayment(
    String orderId, {
    required MobileMoneyOperator operator,
    required String phone,
  }) async {
    final e164 = CameroonPhone.normalize(phone);
    if (e164 == null) {
      throw const PosException('Numéro de téléphone camerounais invalide.');
    }
    final row = await _db.transaction(() async {
      final order = await _settlement.activeOrder(orderId);
      final total = await _settlement.payableTotal(orderId);
      if (total <= 0) {
        throw const PosException('Rien à encaisser sur ce ticket.');
      }
      await _settlement.ensureNoPendingMobileMoney(orderId);
      final now = _clock.now();
      final created = await _db
          .into(_table)
          .insertReturning(
            MobileMoneyTransactionsCompanion.insert(
              id: _ids.newId(),
              orderId: order.id,
              operator: operator,
              mode: MobileMoneyMode.push,
              status: MobileMoneyStatus.pending,
              amountXaf: total,
              phone: Value(e164),
              createdAt: now,
              updatedAt: now,
              originDeviceId: _deviceId,
            ),
          );
      await _record(created);
      return (created, order.ticketNumber);
    });
    final (pending, ticketNumber) = row;
    try {
      final reference = await _gateway.requestPayment(
        operator: operator,
        phone: e164,
        amountXaf: pending.amountXaf,
        externalId: pending.id,
        description: 'Gestia ticket $ticketNumber',
      );
      return _toDomain(
        await _update(
          pending.id,
          (r) => r.copyWith(providerReference: Value(reference)),
        ),
      );
    } on MobileMoneyUnavailable catch (e) {
      await _update(
        pending.id,
        (r) => r.copyWith(
          status: MobileMoneyStatus.failed,
          failureReason: Value(e.message),
          resolvedAt: Value(_clock.now()),
        ),
      );
      throw const PosException(
        'Opérateur injoignable. Faites payer le client par USSD puis '
        'saisissez la référence du SMS.',
      );
    } on MobileMoneyRequestRefused catch (e) {
      await _update(
        pending.id,
        (r) => r.copyWith(
          status: MobileMoneyStatus.failed,
          failureReason: Value(e.message),
          resolvedAt: Value(_clock.now()),
        ),
      );
      throw PosException('Demande refusée : ${e.message}');
    }
  }

  @override
  Future<MobileMoneyTransaction> refresh(String transactionId) async {
    final row = await _find(transactionId);
    if (row.status != MobileMoneyStatus.pending ||
        row.providerReference == null) {
      return _toDomain(row);
    }
    final GatewayStatus status;
    try {
      status = await _gateway.status(
        operator: row.operator,
        providerReference: row.providerReference!,
      );
    } on MobileMoneyUnavailable {
      return _toDomain(row);
    }
    return _toDomain(await _apply(row.id, status));
  }

  @override
  Future<MobileMoneyTransaction> cancelRequest(String transactionId) async {
    return _toDomain(
      await _db.transaction(() async {
        final row = await _find(transactionId);
        if (row.status != MobileMoneyStatus.pending) {
          throw const PosException('Cette demande n’est plus en attente.');
        }
        return await _update(
          row.id,
          (r) => r.copyWith(
            status: MobileMoneyStatus.failed,
            failureReason: const Value('Annulée depuis la caisse.'),
            resolvedAt: Value(_clock.now()),
          ),
        );
      }),
    );
  }

  /// Applique la réponse de l'opérateur à une demande en attente.
  Future<MobileMoneyTransactionRow> _apply(String id, GatewayStatus status) {
    return _db.transaction(() async {
      final row = await _find(id);
      if (row.status != MobileMoneyStatus.pending) return row;
      switch (status.outcome) {
        case GatewayOutcome.pending:
          return row;
        case GatewayOutcome.failed:
          return await _update(
            id,
            (r) => r.copyWith(
              status: MobileMoneyStatus.failed,
              failureReason: Value(status.reason),
              resolvedAt: Value(_clock.now()),
            ),
          );
        case GatewayOutcome.successful:
          final order = await _settlement.activeOrder(row.orderId);
          final payment = await _settlement.settle(
            order,
            totalXaf: row.amountXaf,
            method: row.operator.paymentMethod,
            reference: row.providerReference,
          );
          return await _update(
            id,
            (r) => r.copyWith(
              status: MobileMoneyStatus.successful,
              paymentId: Value(payment?.id),
              resolvedAt: Value(_clock.now()),
            ),
          );
      }
    });
  }

  // --- Encaissement hors ligne avec référence -----------------------------

  @override
  Future<MobileMoneyTransaction> confirmManually(
    String orderId, {
    required MobileMoneyOperator operator,
    required String reference,
    String? phone,
  }) async {
    final normalized = reference.trim().toUpperCase().replaceAll(' ', '');
    if (!_referencePattern.hasMatch(normalized)) {
      throw const PosException(
        'Référence invalide : recopiez l’identifiant de transaction du SMS.',
      );
    }
    String? e164;
    if (phone != null && phone.trim().isNotEmpty) {
      e164 = CameroonPhone.normalize(phone);
      if (e164 == null) {
        throw const PosException('Numéro de téléphone camerounais invalide.');
      }
    }
    return await _db.transaction(() async {
      final order = await _settlement.activeOrder(orderId);
      final total = await _settlement.payableTotal(orderId);
      if (total <= 0) {
        throw const PosException('Rien à encaisser sur ce ticket.');
      }
      await _settlement.ensureNoPendingMobileMoney(orderId);
      await _ensureReferenceUnused(operator, normalized);
      final payment = await _settlement.settle(
        order,
        totalXaf: total,
        method: operator.paymentMethod,
        reference: normalized,
      );
      final now = _clock.now();
      final created = await _db
          .into(_table)
          .insertReturning(
            MobileMoneyTransactionsCompanion.insert(
              id: _ids.newId(),
              orderId: order.id,
              operator: operator,
              mode: MobileMoneyMode.manual,
              status: MobileMoneyStatus.toReconcile,
              amountXaf: total,
              phone: Value(e164),
              providerReference: Value(normalized),
              paymentId: Value(payment?.id),
              createdAt: now,
              updatedAt: now,
              originDeviceId: _deviceId,
            ),
          );
      await _record(created);
      return _toDomain(created);
    });
  }

  @override
  Future<MobileMoneyTransaction> verifyByHand(
    String transactionId, {
    required bool received,
    String? note,
  }) async {
    final reason = note?.trim();
    return _toDomain(
      await _db.transaction(() async {
        final row = await _find(transactionId);
        if (row.status != MobileMoneyStatus.toReconcile) {
          throw const PosException('Ce paiement n’est plus à vérifier.');
        }
        final updated = await _update(
          row.id,
          (r) => r.copyWith(
            status: received
                ? MobileMoneyStatus.successful
                : MobileMoneyStatus.rejected,
            failureReason: Value(
              received
                  ? null
                  : (reason == null || reason.isEmpty)
                  ? 'Non reçu sur le téléphone marchand.'
                  : reason,
            ),
            resolvedAt: Value(_clock.now()),
          ),
        );
        await _settlement.audit.record(
          AuditAction.mobileMoneyVerified,
          entityTable: _table.actualTableName,
          entityId: row.id,
          amountXaf: row.amountXaf,
          reason: reason == null || reason.isEmpty ? null : reason,
          details: {
            'operator': row.operator.name,
            'reference': row.providerReference,
            'received': received,
          },
        );
        return updated;
      }),
    );
  }

  /// Une même référence ne peut payer qu'un seul ticket (anti-fraude).
  Future<void> _ensureReferenceUnused(
    MobileMoneyOperator operator,
    String reference,
  ) async {
    final used =
        await (_db.select(_table)
              ..where(
                (t) =>
                    t.deletedAt.isNull() &
                    t.operator.equals(operator.name) &
                    t.providerReference.equals(reference) &
                    t.status.equals(MobileMoneyStatus.failed.name).not(),
              )
              ..limit(1))
            .getSingleOrNull();
    if (used != null) {
      throw const PosException(
        'Cette référence a déjà servi à payer un autre ticket.',
      );
    }
  }

  // --- Rapprochement ------------------------------------------------------

  @override
  Future<ReconciliationReport> reconcile() async {
    final open =
        await (_db.select(_table)..where(
              (t) =>
                  t.deletedAt.isNull() &
                  t.status.isIn([
                    MobileMoneyStatus.pending.name,
                    MobileMoneyStatus.toReconcile.name,
                  ]),
            ))
            .get();
    var confirmed = 0;
    var rejected = 0;
    var failed = 0;
    var unreachable = 0;
    for (final row in open) {
      try {
        if (row.status == MobileMoneyStatus.pending) {
          if (row.providerReference == null) continue;
          final status = await _gateway.status(
            operator: row.operator,
            providerReference: row.providerReference!,
          );
          final updated = await _apply(row.id, status);
          if (updated.status == MobileMoneyStatus.successful) confirmed++;
          if (updated.status == MobileMoneyStatus.failed) failed++;
        } else {
          final status = await _gateway.verifyReference(
            operator: row.operator,
            reference: row.providerReference!,
            amountXaf: row.amountXaf,
          );
          if (status.outcome == GatewayOutcome.pending) continue;
          final ok = status.outcome == GatewayOutcome.successful;
          await _db.transaction(
            () => _update(
              row.id,
              (r) => r.copyWith(
                status: ok
                    ? MobileMoneyStatus.successful
                    : MobileMoneyStatus.rejected,
                failureReason: Value(ok ? null : status.reason),
                resolvedAt: Value(_clock.now()),
              ),
            ),
          );
          ok ? confirmed++ : rejected++;
        }
      } on MobileMoneyUnavailable {
        unreachable++;
      } on PosException {
        // Ticket clos entre-temps par un autre moyen : la demande reste en
        // attente pour vérification par un responsable.
        unreachable++;
      }
    }
    return ReconciliationReport(
      confirmed: confirmed,
      rejected: rejected,
      failed: failed,
      unreachable: unreachable,
    );
  }

  // --- Lecture ------------------------------------------------------------

  @override
  Stream<MobileMoneyTransaction?> watchTransaction(String transactionId) =>
      (_db.select(_table)..where((t) => t.id.equals(transactionId)))
          .watchSingleOrNull()
          .map((r) => r == null ? null : _toDomain(r));

  @override
  Stream<List<MobileMoneyTransaction>> watchNeedingAttention() =>
      (_db.select(_table)
            ..where(
              (t) =>
                  t.deletedAt.isNull() &
                  t.status.isIn([
                    MobileMoneyStatus.toReconcile.name,
                    MobileMoneyStatus.rejected.name,
                  ]),
            )
            ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
          .watch()
          .map((rows) => rows.map(_toDomain).toList());

  // --- Outils internes ----------------------------------------------------

  Future<MobileMoneyTransactionRow> _find(String id) async {
    final row = await (_db.select(
      _table,
    )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).getSingleOrNull();
    if (row == null) throw const PosException('Transaction introuvable.');
    return row;
  }

  Future<MobileMoneyTransactionRow> _update(
    String id,
    MobileMoneyTransactionRow Function(MobileMoneyTransactionRow) change,
  ) async {
    final current = await _find(id);
    final updated = change(current).copyWith(updatedAt: _clock.now());
    await _db.update(_table).replace(updated);
    await _record(updated);
    return updated;
  }

  Future<void> _record(MobileMoneyTransactionRow row) => _outbox.record(
    table: _table.actualTableName,
    entityId: row.id,
    operation: SyncOperation.upsert,
    payload: row.toJson(),
  );

  static MobileMoneyTransaction _toDomain(MobileMoneyTransactionRow r) =>
      MobileMoneyTransaction(
        id: r.id,
        orderId: r.orderId,
        operator: r.operator,
        mode: r.mode,
        status: r.status,
        amountXaf: r.amountXaf,
        createdAt: r.createdAt,
        phone: r.phone,
        providerReference: r.providerReference,
        failureReason: r.failureReason,
        paymentId: r.paymentId,
        resolvedAt: r.resolvedAt,
      );
}
