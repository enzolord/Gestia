import 'package:drift/drift.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/database/outbox_recorder.dart';
import 'package:gestia/core/database/tables/system_tables.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/audit/data/audit_log.dart';
import 'package:gestia/features/audit/domain/audit_action.dart';
import 'package:gestia/features/customers/data/loyalty_ledger.dart';
import 'package:gestia/features/inventory/data/stock_ledger.dart';
import 'package:gestia/features/kitchen/domain/kitchen_status.dart';
import 'package:gestia/features/payments/domain/mobile_money.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:gestia/features/pos/domain/order_totals.dart';
import 'package:gestia/features/pos/domain/pos_repository.dart';

/// Règles communes à tous les encaissements (espèces, Mobile Money) :
/// un ticket ne passe « payé » qu'avec un paiement correspondant, écrit
/// dans la même transaction et inscrit au journal de synchronisation.
///
/// Toutes les méthodes s'appellent dans une transaction drift.
class OrderSettlement {
  OrderSettlement({
    required this._db,
    required this._ids,
    required this._clock,
    required this._deviceId,
  });

  final AppDatabase _db;
  final IdGenerator _ids;
  final Clock _clock;
  final String _deviceId;

  OutboxRecorder get _outbox => OutboxRecorder(_db, _clock);

  late final _stock = StockLedger(
    db: _db,
    ids: _ids,
    clock: _clock,
    deviceId: _deviceId,
  );

  late final audit = AuditLog(
    db: _db,
    ids: _ids,
    clock: _clock,
    deviceId: _deviceId,
  );

  late final loyalty = LoyaltyLedger(
    db: _db,
    ids: _ids,
    clock: _clock,
    deviceId: _deviceId,
  );

  Future<OrderRow?> findOrder(String orderId) =>
      (_db.select(_db.orders)
            ..where((o) => o.id.equals(orderId) & o.deletedAt.isNull()))
          .getSingleOrNull();

  Future<List<OrderLineRow>> lines(String orderId) =>
      (_db.select(_db.orderLines)
            ..where((l) => l.orderId.equals(orderId) & l.deletedAt.isNull())
            ..orderBy([(l) => OrderingTerm.asc(l.createdAt)]))
          .get();

  /// Ticket ni payé ni annulé.
  Future<OrderRow> activeOrder(String orderId) async {
    final order = await findOrder(orderId);
    if (order == null) throw const PosException('Ticket introuvable.');
    if (order.status == OrderStatus.paid ||
        order.status == OrderStatus.cancelled) {
      throw const PosException('Ce ticket est clos.');
    }
    return order;
  }

  /// Total à encaisser ; un ticket vide ne s'encaisse pas.
  Future<int> payableTotal(String orderId) async {
    final rows = await lines(orderId);
    if (rows.isEmpty) throw const PosException('Le ticket est vide.');
    return OrderTotals.totalXaf(
      rows.map(
        (l) => PricedLine(unitPriceXaf: l.unitPriceXaf, quantity: l.quantity),
      ),
    );
  }

  /// Empêche un double encaissement tant qu'une demande Mobile Money
  /// attend la validation du client.
  Future<void> ensureNoPendingMobileMoney(
    String orderId, {
    String? exceptTransactionId,
  }) async {
    final t = _db.mobileMoneyTransactions;
    final query = _db.select(t)
      ..where(
        (x) =>
            x.orderId.equals(orderId) &
            x.deletedAt.isNull() &
            x.status.equals(MobileMoneyStatus.pending.name),
      );
    final pending = await query.get();
    if (pending.any((p) => p.id != exceptTransactionId)) {
      throw const PosException(
        'Une demande Mobile Money attend la validation du client : '
        'annulez-la avant tout autre encaissement.',
      );
    }
  }

  /// Marque les lignes brouillon comme envoyées. Les articles qui ne passent
  /// pas en cuisine (boissons...) sont directement considérés servis.
  Future<int> sendPendingLines(OrderRow order, DateTime now) async {
    final pending =
        await (_db.select(_db.orderLines).join([
              innerJoin(
                _db.menuItems,
                _db.menuItems.id.equalsExp(_db.orderLines.menuItemId),
              ),
            ])..where(
              _db.orderLines.orderId.equals(order.id) &
                  _db.orderLines.deletedAt.isNull() &
                  _db.orderLines.sentToKitchenAt.isNull(),
            ))
            .get();
    for (final row in pending) {
      final line = row.readTable(_db.orderLines);
      final viaKitchen = row.readTable(_db.menuItems).sendToKitchen;
      final sent = line.copyWith(
        sentToKitchenAt: Value(now),
        kitchenStatus: viaKitchen
            ? KitchenStatus.pending
            : KitchenStatus.served,
        updatedAt: now,
      );
      await _db.update(_db.orderLines).replace(sent);
      await _outbox.record(
        table: _db.orderLines.actualTableName,
        entityId: sent.id,
        operation: SyncOperation.upsert,
        payload: sent.toJson(),
      );
    }
    if (pending.isNotEmpty && order.status == OrderStatus.open) {
      final current = (await findOrder(order.id))!;
      final updated = current.copyWith(
        status: OrderStatus.sentToKitchen,
        updatedAt: now,
      );
      await _db.update(_db.orders).replace(updated);
      await recordOrder(updated);
    }
    return pending.length;
  }

  /// Encaisse le ticket : envoie les lignes restantes, débite les
  /// [redeemPoints] points de fidélité utilisés (paiement `loyalty`),
  /// enregistre le paiement du reste, clôt le ticket, crédite les points
  /// gagnés puis déduit du stock les ingrédients des fiches techniques.
  /// Renvoie le paiement principal créé (`null` s'il ne reste rien à payer).
  Future<PaymentRow?> settle(
    OrderRow order, {
    required int totalXaf,
    required PaymentMethod method,
    String? reference,
    int redeemPoints = 0,
  }) async {
    final now = _clock.now();
    await sendPendingLines(order, now);
    final customerId = order.customerId;
    var discountXaf = 0;
    if (redeemPoints > 0) {
      if (customerId == null) {
        throw const PosException(
          'Associez un client pour utiliser des points.',
        );
      }
      discountXaf = await loyalty.redeemOnOrder(
        customerId: customerId,
        orderId: order.id,
        points: redeemPoints,
        totalXaf: totalXaf,
      );
      await _insertPayment(
        order.id,
        method: PaymentMethod.loyalty,
        amountXaf: discountXaf,
        reference: '$redeemPoints pts',
        now: now,
      );
      await audit.record(
        AuditAction.discountGranted,
        entityTable: _db.orders.actualTableName,
        entityId: order.id,
        staffId: order.staffId,
        amountXaf: discountXaf,
        reason: 'Points de fidélité',
        details: {
          'ticketNumber': order.ticketNumber,
          'points': redeemPoints,
          'customerId': customerId,
        },
      );
    }
    final dueXaf = totalXaf - discountXaf;
    final payment = dueXaf > 0
        ? await _insertPayment(
            order.id,
            method: method,
            amountXaf: dueXaf,
            reference: reference,
            now: now,
          )
        : null;
    final current = (await findOrder(order.id))!;
    final paid = current.copyWith(
      status: OrderStatus.paid,
      totalXaf: totalXaf,
      closedAt: Value(now),
      updatedAt: now,
    );
    await _db.update(_db.orders).replace(paid);
    await recordOrder(paid);
    if (customerId != null) {
      await loyalty.earnForOrder(
        customerId: customerId,
        orderId: order.id,
        paidXaf: dueXaf,
      );
    }
    // Consommation théorique (fiches techniques), base du suivi du coulage.
    await _stock.consumeOrder(order.id);
    return payment;
  }

  Future<PaymentRow> _insertPayment(
    String orderId, {
    required PaymentMethod method,
    required int amountXaf,
    required DateTime now,
    String? reference,
  }) async {
    final payment = await _db
        .into(_db.payments)
        .insertReturning(
          PaymentsCompanion.insert(
            id: _ids.newId(),
            orderId: orderId,
            method: method,
            amountXaf: amountXaf,
            reference: Value(reference),
            createdAt: now,
            updatedAt: now,
            originDeviceId: _deviceId,
          ),
        );
    await _outbox.record(
      table: _db.payments.actualTableName,
      entityId: payment.id,
      operation: SyncOperation.upsert,
      payload: payment.toJson(),
    );
    return payment;
  }

  Future<void> recordOrder(OrderRow row) => _outbox.record(
    table: _db.orders.actualTableName,
    entityId: row.id,
    operation: SyncOperation.upsert,
    payload: row.toJson(),
  );
}
