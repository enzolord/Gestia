import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/audit/data/audit_log.dart';
import 'package:gestia/features/audit/domain/audit_action.dart';
import 'package:gestia/features/invoicing/data/drift_invoice_repository.dart';
import 'package:gestia/features/invoicing/domain/e_invoicing.dart';
import 'package:gestia/features/invoicing/domain/tax_regime.dart';
import 'package:gestia/features/menu/data/demo_menu_seeder.dart';
import 'package:gestia/features/pos/data/drift_pos_repository.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:gestia/features/pos/domain/pos_order.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late DriftPosRepository pos;
  late DriftInvoiceRepository invoices;
  late PosMenu menu;
  const ids = UuidV7Generator();

  setUp(() async {
    db = createTestDatabase();
    clock = FixedClock(DateTime.utc(2026, 12, 13, 12));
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
    invoices = DriftInvoiceRepository(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: 'device-1',
    );
    menu = await pos.watchMenu().first;
  });

  tearDown(() => db.close());

  Future<void> saveProfile({TaxRegime regime = TaxRegime.simplified}) =>
      invoices.saveProfile(
        BusinessProfileInput(
          legalName: 'Chez Mama SARL',
          niu: ' m012345678901a ',
          address: 'Rue de la Joie',
          city: 'Douala',
          taxRegime: regime,
        ),
      );

  Future<({String id, int total})> paidOrder() async {
    final id = await pos.openOrder(type: OrderType.takeaway);
    await pos.addItem(id, menu.items.first.id);
    await pos.addItem(id, menu.items.last.id);
    final order = (await pos.watchOrder(id).first)!;
    await pos.payCash(id, receivedXaf: order.totalXaf);
    clock.current = clock.current.add(const Duration(minutes: 1));
    return (id: id, total: order.totalXaf);
  }

  test('exige l’identité fiscale avant de facturer', () async {
    final order = await paidOrder();
    await expectLater(
      invoices.issue(order.id),
      throwsA(isA<InvoicingException>()),
    );
  });

  test('refuse un ticket non payé et une double facturation', () async {
    await saveProfile();
    final open = await pos.openOrder(type: OrderType.takeaway);
    await expectLater(invoices.issue(open), throwsA(isA<InvoicingException>()));
    final order = await paidOrder();
    await invoices.issue(order.id);
    await expectLater(
      invoices.issue(order.id),
      throwsA(isA<InvoicingException>()),
    );
  });

  test('numérote sans trou, ventile la TVA et scelle le contenu', () async {
    await saveProfile();
    final a = await paidOrder();
    final b = await paidOrder();
    final first = await invoices.issue(a.id, customerNiu: 'p0987');
    final second = await invoices.issue(b.id);
    expect(first.number, 'FC1-000001');
    expect(second.number, 'FC1-000002');
    expect(second.previousHash, first.contentHash);
    expect(first.totalInclTaxXaf, a.total);
    expect(first.totalExclTaxXaf + first.vatXaf, a.total);
    expect(first.vatXaf, greaterThan(0));
    final doc = DriftInvoiceRepository.documentOf(first);
    expect(doc.seller.niu, 'M012345678901A');
    expect(doc.customerNiu, 'P0987');
    expect(doc.payments.single.method, 'Espèces');
    expect(doc.lines, hasLength(2));
    expect(await invoices.verifyInvoices(), isEmpty);
    expect(
      await invoices.watchInvoiceableOrders().first,
      isEmpty,
      reason: 'les deux tickets sont facturés',
    );
  });

  test('régime forfaitaire : pas de TVA', () async {
    await saveProfile(regime: TaxRegime.flat);
    final order = await paidOrder();
    final invoice = await invoices.issue(order.id);
    expect(invoice.vatXaf, 0);
    expect(invoice.totalExclTaxXaf, order.total);
  });

  test('une facture ne se modifie ni ne se supprime', () async {
    await saveProfile();
    await invoices.issue((await paidOrder()).id);
    await expectLater(
      db.customStatement('UPDATE invoices SET total_incl_tax_xaf = 1'),
      throwsA(anything),
    );
    await expectLater(
      db.customStatement('DELETE FROM invoices'),
      throwsA(anything),
    );
    await db.customStatement('DROP TRIGGER trg_invoices_no_update');
    await db.customStatement(
      "UPDATE invoices SET content = replace(content, 'Douala', 'Yaoundé')",
    );
    expect(await invoices.verifyInvoices(), hasLength(1));
  });

  test('journalise l’émission et l’identité fiscale', () async {
    await saveProfile();
    final invoice = await invoices.issue((await paidOrder()).id);
    final entries = await db.select(db.auditEntries).get();
    expect(entries.map((e) => e.action), [
      AuditAction.businessProfileChanged,
      AuditAction.invoiceIssued,
    ]);
    expect(entries.last.entityId, invoice.id);
    expect(entries.last.amountXaf, invoice.totalInclTaxXaf);
    final log = AuditLog(db: db, ids: ids, clock: clock, deviceId: 'device-1');
    expect((await log.verify()).isIntact, isTrue);
  });

  test('file de transmission DGI hors ligne', () async {
    await saveProfile();
    await invoices.issue((await paidOrder()).id);
    await invoices.issue((await paidOrder()).id);

    expect(await invoices.submitPending(const PendingRegulationGateway()), 0);
    var issued = await invoices.watchInvoices().first;
    expect(issued.every((i) => i.status == EInvoiceStatus.queued), isTrue);

    final gateway = MockEInvoicingGateway();
    expect(await invoices.submitPending(gateway), 2);
    expect(gateway.submitted, ['FC1-000001', 'FC1-000002']);
    issued = await invoices.watchInvoices().first;
    expect(issued.every((i) => i.status == EInvoiceStatus.accepted), isTrue);
    expect(await invoices.submitPending(gateway), 0);
  });
}
