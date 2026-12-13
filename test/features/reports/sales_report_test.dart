import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/menu/data/demo_menu_seeder.dart';
import 'package:gestia/features/pos/data/drift_pos_repository.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:gestia/features/reports/data/drift_report_repository.dart';
import 'package:gestia/features/reports/domain/remote_monitoring.dart';
import 'package:gestia/features/reports/domain/sales_report.dart';

import '../../helpers/test_database.dart';

void main() {
  group('SalesReportBuilder', () {
    final from = DateTime.utc(2026, 12, 10);
    final to = DateTime.utc(2026, 12, 13);
    ReportOrder order(
      String id,
      OrderStatus status,
      String staff,
      int total,
      DateTime at,
    ) => ReportOrder(
      id: id,
      ticketNumber: 'T-$id',
      status: status,
      staffId: staff,
      totalXaf: total,
      closedAt: at,
    );

    final report = SalesReportBuilder.build(
      from: from,
      to: to,
      orders: [
        order(
          '1',
          OrderStatus.paid,
          'awa',
          5000,
          DateTime.utc(2026, 12, 10, 12),
        ),
        order(
          '2',
          OrderStatus.paid,
          'paul',
          3000,
          DateTime.utc(2026, 12, 12, 20),
        ),
        order(
          '3',
          OrderStatus.cancelled,
          'paul',
          4000,
          DateTime.utc(2026, 12, 12, 21),
        ),
        order(
          '4',
          OrderStatus.paid,
          'awa',
          9999,
          DateTime.utc(2026, 12, 13, 1),
        ),
      ],
      lines: const [
        ReportLine(
          orderId: '1',
          name: 'Ndolé',
          quantity: 1,
          unitPriceXaf: 4000,
        ),
        ReportLine(orderId: '1', name: 'Jus', quantity: 1, unitPriceXaf: 1000),
        ReportLine(orderId: '2', name: 'Jus', quantity: 3, unitPriceXaf: 1000),
        ReportLine(
          orderId: '3',
          name: 'Poulet DG',
          quantity: 1,
          unitPriceXaf: 4000,
        ),
      ],
      payments: const [
        ReportPayment(
          orderId: '1',
          method: PaymentMethod.cash,
          amountXaf: 4800,
        ),
        ReportPayment(
          orderId: '1',
          method: PaymentMethod.loyalty,
          amountXaf: 200,
        ),
        ReportPayment(
          orderId: '2',
          method: PaymentMethod.orangeMoney,
          amountXaf: 3000,
        ),
      ],
      staffNames: const {'awa': 'Awa', 'paul': 'Paul'},
      cancellationReasons: const {'3': 'Client parti'},
    );

    test('totaux de la période (bornes exclues après la fin)', () {
      expect(report.revenueXaf, 8000);
      expect(report.ticketCount, 2);
      expect(report.averageTicketXaf, 4000);
      expect(report.discountXaf, 200);
      expect(report.cancelledXaf, 4000);
    });

    test('par jour, y compris les jours sans vente', () {
      expect(report.byDay.map((d) => d.revenueXaf), [5000, 0, 3000]);
    });

    test('par article, moyen de paiement et employé', () {
      expect(report.byItem.first.name, 'Ndolé');
      expect(report.byItem.last.name, 'Jus');
      expect(report.byItem.last.quantity, 4);
      expect(report.byItem.any((i) => i.name == 'Poulet DG'), isFalse);
      expect(report.byPayment.map((p) => p.method), [
        PaymentMethod.cash,
        PaymentMethod.orangeMoney,
        PaymentMethod.loyalty,
      ]);
      final paul = report.byStaff.firstWhere((s) => s.name == 'Paul');
      expect(paul.cancelledCount, 1);
      expect(paul.cancelledXaf, 4000);
      expect(report.byStaff.first.discountXaf, 200);
      expect(report.cancellations.single.reason, 'Client parti');
    });

    test('aller-retour JSON (vue à distance)', () {
      final copy = SalesReport.fromJson(report.toJson());
      expect(copy.toJson(), report.toJson());
    });
  });

  group('DriftReportRepository', () {
    late AppDatabase db;
    late FixedClock clock;
    late DriftPosRepository pos;

    setUp(() async {
      db = createTestDatabase();
      clock = FixedClock(DateTime.utc(2026, 12, 13, 12));
      const ids = UuidV7Generator();
      await DemoMenuSeeder(
        db: db,
        ids: ids,
        clock: clock,
        deviceId: 'device-1',
      ).seedIfEmpty();
      pos = DriftPosRepository(
        db: db,
        ids: ids,
        clock: clock,
        deviceId: 'device-1',
      );
    });

    tearDown(() => db.close());

    test('lit les ventes, annulations et motifs du journal', () async {
      final menu = await pos.watchMenu().first;
      final paid = await pos.openOrder(type: OrderType.takeaway);
      await pos.addItem(paid, menu.items.first.id);
      final total = (await pos.watchOrder(paid).first)!.totalXaf;
      await pos.payCash(paid, receivedXaf: total);
      final cancelled = await pos.openOrder(type: OrderType.takeaway);
      await pos.addItem(cancelled, menu.items.first.id);
      await pos.cancel(cancelled, reason: 'Erreur de saisie');
      // Ticket de la veille : hors période.
      clock.current = DateTime.utc(2026, 12, 12, 9);
      final yesterday = await pos.openOrder(type: OrderType.takeaway);
      await pos.addItem(yesterday, menu.items.first.id);
      await pos.payCash(yesterday, receivedXaf: total);

      final report = await DriftReportRepository(db)
          .load(DateTime.utc(2026, 12, 13), DateTime.utc(2026, 12, 14));
      expect(report.ticketCount, 1);
      expect(report.revenueXaf, total);
      expect(report.byItem.single.name, menu.items.first.name);
      expect(report.byPayment.single.method, PaymentMethod.cash);
      expect(report.cancellations.single.reason, 'Erreur de saisie');
      expect(report.cancellations.single.amountXaf, total);
    });
  });

  test('publie au cloud seulement avec Internet', () async {
    final probe = StaticInternetProbe(online: false);
    final service = RemoteMonitoringService(
      gateway: InMemoryCloudReportGateway(),
      probe: probe,
    );
    final snapshot = OwnerSnapshot(
      restaurantName: 'Chez Mama',
      publishedAt: DateTime.utc(2026, 12, 13, 18),
      report: SalesReportBuilder.build(
        from: DateTime.utc(2026, 12, 13),
        to: DateTime.utc(2026, 12, 14),
        orders: const [],
        lines: const [],
        payments: const [],
        staffNames: const {},
      ),
      auditIntact: true,
      auditEntries: 4,
      invoiceIssues: 0,
    );
    expect(await service.publish('niu', snapshot), PublishOutcome.offline);
    probe.online = true;
    expect(await service.fetchLatest('niu'), isNull);
    expect(await service.publish('niu', snapshot), PublishOutcome.published);
    final remote = await service.fetchLatest('niu');
    expect(remote!.toJson(), snapshot.toJson());
  });
}
