import 'package:drift/drift.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/features/audit/domain/audit_action.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:gestia/features/reports/domain/sales_report.dart';

/// Lecture des ventes pour les rapports (base locale, hors ligne).
class DriftReportRepository {
  DriftReportRepository(this._db);

  final AppDatabase _db;

  /// Se met à jour à chaque vente, annulation ou paiement.
  Stream<SalesReport> watch(DateTime from, DateTime to) => _db
      .tableUpdates(
        TableUpdateQuery.onAllTables([
          _db.orders,
          _db.orderLines,
          _db.payments,
          _db.auditEntries,
        ]),
      )
      .asyncMap((_) => load(from, to))
      .startWith(() => load(from, to));

  Future<SalesReport> load(DateTime from, DateTime to) async {
    final o = _db.orders;
    final orders =
        await (_db.select(o)..where(
              (x) =>
                  x.deletedAt.isNull() &
                  x.closedAt.isBiggerOrEqualValue(from) &
                  x.closedAt.isSmallerThanValue(to) &
                  x.status.isIn([
                    OrderStatus.paid.name,
                    OrderStatus.cancelled.name,
                  ]),
            ))
            .get();
    final ids = [for (final x in orders) x.id];
    final lines = ids.isEmpty
        ? <OrderLineRow>[]
        : await (_db.select(
            _db.orderLines,
          )..where((l) => l.orderId.isIn(ids) & l.deletedAt.isNull())).get();
    final payments = ids.isEmpty
        ? <PaymentRow>[]
        : await (_db.select(
            _db.payments,
          )..where((p) => p.orderId.isIn(ids) & p.deletedAt.isNull())).get();
    final staff = await _db.select(_db.staffMembers).get();
    final cancelledIds = [
      for (final x in orders)
        if (x.status == OrderStatus.cancelled) x.id,
    ];
    final reasons = cancelledIds.isEmpty
        ? <AuditEntryRow>[]
        : await (_db.select(_db.auditEntries)..where(
                (a) =>
                    a.action.equals(AuditAction.orderCancelled.name) &
                    a.entityId.isIn(cancelledIds),
              ))
              .get();
    return SalesReportBuilder.build(
      from: from,
      to: to,
      orders: [
        for (final x in orders)
          ReportOrder(
            id: x.id,
            ticketNumber: x.ticketNumber,
            status: x.status,
            staffId: x.staffId,
            totalXaf: x.totalXaf,
            closedAt: x.closedAt!,
          ),
      ],
      lines: [
        for (final l in lines)
          ReportLine(
            orderId: l.orderId,
            name: l.nameSnapshot,
            quantity: l.quantity,
            unitPriceXaf: l.unitPriceXaf,
          ),
      ],
      payments: [
        for (final p in payments)
          ReportPayment(
            orderId: p.orderId,
            method: p.method,
            amountXaf: p.amountXaf,
          ),
      ],
      staffNames: {for (final s in staff) s.id: s.displayName},
      cancellationReasons: {
        for (final a in reasons)
          if (a.reason != null) a.entityId!: a.reason!,
      },
    );
  }
}

extension<T> on Stream<T> {
  /// Émet d'abord le résultat de [first], puis les valeurs du flux.
  Stream<T> startWith(Future<T> Function() first) async* {
    yield await first();
    yield* this;
  }
}
