import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/audit/data/audit_log.dart';
import 'package:gestia/features/audit/domain/audit_action.dart';
import 'package:gestia/features/closing/data/drift_closing_repository.dart';
import 'package:gestia/features/customers/data/drift_customer_repository.dart';
import 'package:gestia/features/customers/data/loyalty_ledger.dart';
import 'package:gestia/features/inventory/data/drift_inventory_repository.dart';
import 'package:gestia/features/inventory/data/stock_ledger.dart';
import 'package:gestia/features/inventory/domain/stock_enums.dart';
import 'package:gestia/features/invoicing/data/drift_credit_note_repository.dart';
import 'package:gestia/features/invoicing/data/drift_invoice_repository.dart';
import 'package:gestia/features/invoicing/domain/tax_regime.dart';
import 'package:gestia/features/menu/data/demo_menu_seeder.dart';
import 'package:gestia/features/pos/data/drift_pos_repository.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:gestia/features/pos/domain/pos_order.dart';
import 'package:gestia/features/staff/data/staff_directory.dart';
import 'package:gestia/features/staff/domain/staff_authorization.dart';
import 'package:gestia/features/staff/domain/staff_role.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late DriftPosRepository pos;
  late DriftInvoiceRepository invoices;
  late DriftCreditNoteRepository creditNotes;
  late DriftClosingRepository closing;
  late StaffDirectory staff;
  late PosMenu menu;
  late String ownerId;
  const ids = UuidV7Generator();
  const device = 'device-1';

  setUp(() async {
    db = createTestDatabase();
    clock = FixedClock(DateTime.utc(2026, 12, 13, 12));
    await DemoMenuSeeder(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: device,
    ).seedIfEmpty();
    pos = DriftPosRepository(db: db, ids: ids, clock: clock, deviceId: device);
    invoices = DriftInvoiceRepository(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: device,
    );
    creditNotes = DriftCreditNoteRepository(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: device,
    );
    closing = DriftClosingRepository(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: device,
    );
    staff = StaffDirectory(db: db, ids: ids, clock: clock, deviceId: device);
    menu = await pos.watchMenu().first;
    ownerId = (await staff.createOwner('Mme Ngo')).id;
    await invoices.saveProfile(
      const BusinessProfileInput(
        legalName: 'Chez Mama SARL',
        niu: 'M012345678901A',
        address: 'Rue de la Joie',
        city: 'Douala',
        taxRegime: TaxRegime.simplified,
      ),
    );
  });

  tearDown(() => db.close());

  void tick() => clock.current = clock.current.add(const Duration(minutes: 1));

  Future<({String id, int total})> paidOrder({String? customerId}) async {
    final id = await pos.openOrder(type: OrderType.takeaway);
    await pos.addItem(id, menu.items.first.id);
    await pos.addItem(id, menu.items.first.id);
    await pos.addItem(id, menu.items.last.id);
    if (customerId != null) await pos.attachCustomer(id, customerId);
    final order = (await pos.watchOrder(id).first)!;
    await pos.payCash(id, receivedXaf: order.totalXaf);
    tick();
    return (id: id, total: order.totalXaf);
  }

  Future<String> cashierId() async =>
      (await (db.select(
            db.staffMembers,
          )..orderBy([(s) => OrderingTerm.asc(s.createdAt)])).get())
          .firstWhere((s) => s.displayName == 'Caisse')
          .id;

  group('avoirs', () {
    test('réservés au propriétaire et au gérant', () async {
      final order = await paidOrder();
      final invoice = await invoices.issue(order.id);
      await expectLater(
        creditNotes.issue(
          invoiceId: invoice.id,
          quantities: {0: 1},
          reason: 'Plat froid',
          refundMethod: PaymentMethod.cash,
          authorizedBy: await cashierId(),
        ),
        throwsA(isA<AuthorizationException>()),
      );
    });

    test('numérotation propre, liée à la facture, plafonnée', () async {
      final order = await paidOrder();
      final invoice = await invoices.issue(order.id);
      final first = await creditNotes.issue(
        invoiceId: invoice.id,
        quantities: {0: 1},
        reason: 'Plat froid',
        refundMethod: PaymentMethod.cash,
        authorizedBy: ownerId,
      );
      tick();
      expect(first.number, 'AC1-000001');
      expect(first.invoiceId, invoice.id);
      expect(first.totalInclTaxXaf, menu.items.first.priceXaf);
      expect(first.totalExclTaxXaf + first.vatXaf, first.totalInclTaxXaf);
      final doc = DriftCreditNoteRepository.documentOf(first);
      expect(doc.invoiceNumber, invoice.number);
      expect(doc.authorizedByName, 'Mme Ngo');

      expect(await creditNotes.remainingQuantities(invoice.id), {0: 1, 1: 1});
      await expectLater(
        creditNotes.issue(
          invoiceId: invoice.id,
          quantities: {0: 2},
          reason: 'Erreur',
          refundMethod: PaymentMethod.orangeMoney,
          authorizedBy: ownerId,
        ),
        throwsA(isA<InvoicingException>()),
      );
      final second = await creditNotes.issue(
        invoiceId: invoice.id,
        quantities: {0: 1, 1: 1},
        reason: 'Erreur de commande',
        refundMethod: PaymentMethod.mtnMobileMoney,
        authorizedBy: ownerId,
      );
      expect(second.number, 'AC1-000002');
      expect(second.previousHash, first.contentHash);
      expect(await creditNotes.verifyCreditNotes(), isEmpty);
      expect(await creditNotes.remainingQuantities(invoice.id), {0: 0, 1: 0});

      await expectLater(
        db.customStatement('UPDATE credit_notes SET total_incl_tax_xaf = 1'),
        throwsA(anything),
      );
      await expectLater(
        db.customStatement('DELETE FROM credit_notes'),
        throwsA(anything),
      );
      final audit = await (db.select(
        db.auditEntries,
      )..where((a) => a.action.equals(AuditAction.refund.name))).get();
      expect(audit, hasLength(2));
      expect(audit.first.staffId, ownerId);
      expect(audit.first.reason, 'Plat froid');
      final log = AuditLog(db: db, ids: ids, clock: clock, deviceId: device);
      expect((await log.verify()).isIntact, isTrue);
    });

    test('retour en stock et reprise des points de fidélité', () async {
      final inventory = DriftInventoryRepository(
        db: db,
        ids: ids,
        clock: clock,
        deviceId: device,
      );
      final rice = await inventory.createItem(name: 'Riz', unit: StockUnit.kg);
      await inventory.setRecipeIngredient(
        menuItemId: menu.items.first.id,
        stockItemId: rice,
        quantity: 0.2,
      );
      final customers = DriftCustomerRepository(
        db: db,
        ids: ids,
        clock: clock,
        deviceId: device,
      );
      final awa = await customers.create(fullName: 'Awa', phone: '699000001');
      final order = await paidOrder(customerId: awa.id);
      final invoice = await invoices.issue(order.id);
      final ledger = LoyaltyLedger(
        db: db,
        ids: ids,
        clock: clock,
        deviceId: device,
      );
      final stock = StockLedger(
        db: db,
        ids: ids,
        clock: clock,
        deviceId: device,
      );
      final pointsBefore = await ledger.balance(awa.id);
      expect((await stock.levels())[rice], closeTo(-0.4, 1e-9));

      final note = await creditNotes.issue(
        invoiceId: invoice.id,
        quantities: {0: 2},
        reason: 'Commande non servie',
        refundMethod: PaymentMethod.cash,
        authorizedBy: ownerId,
        restock: true,
      );
      expect((await stock.levels())[rice], closeTo(0, 1e-9));
      final reversed = ledger.program.pointsEarned(note.totalInclTaxXaf);
      expect(await ledger.balance(awa.id), pointsBefore - reversed);
    });
  });

  group('rapport Z', () {
    test('totaux, écart de caisse, numérotation et grand total', () async {
      final a = await paidOrder();
      final b = await paidOrder();
      final cancelled = await pos.openOrder(type: OrderType.takeaway);
      await pos.addItem(cancelled, menu.items.first.id);
      await pos.cancel(cancelled, reason: 'Client parti');
      final invoice = await invoices.issue(a.id);
      final note = await creditNotes.issue(
        invoiceId: invoice.id,
        quantities: {1: 1},
        reason: 'Boisson renversée',
        refundMethod: PaymentMethod.cash,
        authorizedBy: ownerId,
      );
      tick();

      final preview = await closing.preview(openingFloatXaf: 10000);
      expect(preview.number, 'ZC1-000001');
      expect(await db.select(db.zReports).get(), isEmpty);

      final expected = 10000 + a.total + b.total - note.totalInclTaxXaf;
      final z = await closing.close(
        closedBy: await cashierId(),
        openingFloatXaf: 10000,
        countedCashXaf: expected - 500,
      );
      final d = DriftClosingRepository.documentOf(z);
      expect(z.number, 'ZC1-000001');
      expect(d.periodStart, isNull);
      expect(d.ticketCount, 2);
      expect(d.grossSalesXaf, a.total + b.total);
      expect(d.payments.single.amountXaf, a.total + b.total);
      expect(d.creditNoteCount, 1);
      expect(d.refundsXaf, note.totalInclTaxXaf);
      expect(d.cancelledCount, 1);
      expect(d.cancelledXaf, menu.items.first.priceXaf);
      expect(d.netSalesXaf, a.total + b.total - note.totalInclTaxXaf);
      expect(d.tax.exclTaxXaf + d.tax.vatXaf, d.netSalesXaf);
      expect(d.expectedCashXaf, expected);
      expect(d.cashVarianceXaf, -500);
      expect(z.grandTotalXaf, d.netSalesXaf);

      // Rien de nouveau : la clôture suivante est vide mais continue.
      tick();
      final c = await paidOrder();
      final z2 = await closing.close(
        closedBy: ownerId,
        openingFloatXaf: 0,
        countedCashXaf: c.total,
      );
      final d2 = DriftClosingRepository.documentOf(z2);
      expect(z2.number, 'ZC1-000002');
      expect(z2.previousHash, z.contentHash);
      expect(d2.periodStart, z.closedAt);
      expect(d2.ticketCount, 1);
      expect(d2.cashVarianceXaf, 0);
      expect(z2.grandTotalXaf, z.grandTotalXaf + c.total);
      expect(await closing.verifyReports(), isEmpty);

      final audit = await (db.select(
        db.auditEntries,
      )..where((e) => e.action.equals(AuditAction.zReportClosed.name))).get();
      expect(audit, hasLength(2));
    });

    test('réservé aux caissiers et responsables', () async {
      final waiter = await db
          .into(db.staffMembers)
          .insertReturning(
            StaffMembersCompanion.insert(
              id: 'waiter',
              displayName: 'Paul',
              role: StaffRole.waiter,
              pinHash: '!',
              createdAt: clock.now(),
              updatedAt: clock.now(),
              originDeviceId: device,
            ),
          );
      await expectLater(
        closing.close(
          closedBy: waiter.id,
          openingFloatXaf: 0,
          countedCashXaf: 0,
        ),
        throwsA(isA<AuthorizationException>()),
      );
    });

    test('les tickets clôturés et le Z sont inaltérables', () async {
      final order = await paidOrder();
      final z = await closing.close(
        closedBy: ownerId,
        openingFloatXaf: 0,
        countedCashXaf: order.total,
      );
      await expectLater(
        db.customStatement(
          "UPDATE orders SET total_xaf = 1 WHERE id = '${order.id}'",
        ),
        throwsA(anything),
      );
      await expectLater(
        db.customStatement(
          "DELETE FROM payments WHERE order_id = '${order.id}'",
        ),
        throwsA(anything),
      );
      await expectLater(
        db.customStatement(
          "UPDATE order_lines SET quantity = 9 WHERE order_id = '${order.id}'",
        ),
        throwsA(anything),
      );
      // L'avancement en cuisine reste possible.
      await db.customStatement(
        "UPDATE order_lines SET kitchen_status = 'served' "
        "WHERE order_id = '${order.id}'",
      );
      await expectLater(
        db.customStatement(
          "UPDATE z_reports SET counted_cash_xaf = 0 WHERE id = '${z.id}'",
        ),
        throwsA(anything),
      );
      await expectLater(
        db.customStatement('DELETE FROM z_report_items'),
        throwsA(anything),
      );
      // Un ticket non clôturé reste libre.
      final open = await pos.openOrder(type: OrderType.takeaway);
      await pos.addItem(open, menu.items.first.id);
    });
  });
}
