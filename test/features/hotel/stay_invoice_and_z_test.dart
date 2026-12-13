import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/closing/data/drift_closing_repository.dart';
import 'package:gestia/features/hotel/data/drift_hotel_repository.dart';
import 'package:gestia/features/hotel/domain/folio.dart';
import 'package:gestia/features/hotel/domain/hotel.dart';
import 'package:gestia/features/hotel/domain/hotel_enums.dart';
import 'package:gestia/features/hotel/domain/stay_period.dart';
import 'package:gestia/features/invoicing/data/drift_credit_note_repository.dart';
import 'package:gestia/features/invoicing/data/drift_invoice_repository.dart';
import 'package:gestia/features/invoicing/domain/invoice_text.dart';
import 'package:gestia/features/invoicing/domain/tax_regime.dart';
import 'package:gestia/features/menu/data/demo_menu_seeder.dart';
import 'package:gestia/features/pos/data/drift_pos_repository.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:gestia/features/staff/data/staff_directory.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late DriftHotelRepository hotel;
  late DriftPosRepository pos;
  late DriftInvoiceRepository invoices;
  late DriftClosingRepository closing;
  late String ownerId;
  late Reservation stay;
  late int pouletXaf;
  final clock = FixedClock(DateTime.utc(2026, 12, 13, 14));
  const ids = UuidV7Generator();
  const device = 'caisse-1';
  DateTime d(int day) => DateTime.utc(2026, 12, day);

  const card = GuestRegistration(
    fullName: 'Awa Ngono',
    nationality: 'Camerounaise',
    idDocumentType: IdDocumentType.nationalId,
    idDocumentNumber: '112233445',
  );

  Future<Folio> folio() async => (await hotel.watchFolio(stay.id).first)!;

  /// Ticket d'un poulet DG mis sur la chambre.
  Future<String> chargeTicket() async {
    final menu = await pos.watchMenu().first;
    final poulet = menu.items.firstWhere((i) => i.name == 'Poulet DG');
    pouletXaf = poulet.priceXaf;
    final id = await pos.openOrder(type: OrderType.dineIn);
    await pos.addItem(id, poulet.id);
    await hotel.chargeOrderToRoom(id, stay.id);
    return id;
  }

  /// Séjour de 2 nuits à 15 000, un ticket sur la chambre, soldé par un
  /// acompte Orange Money et le reste en espèces, puis départ.
  Future<String> settledStay({int extraCashXaf = 0}) async {
    await hotel.checkIn(stay.id, card);
    final orderId = await chargeTicket();
    await hotel.recordPayment(
      stay.id,
      method: PaymentMethod.orangeMoney,
      amountXaf: 10000,
      reference: 'OM-1',
    );
    await hotel.recordPayment(
      stay.id,
      method: PaymentMethod.cash,
      amountXaf: (await folio()).balanceXaf + extraCashXaf,
    );
    await hotel.checkOut(stay.id);
    return orderId;
  }

  setUp(() async {
    db = createTestDatabase();
    await DemoMenuSeeder(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: device,
    ).seedIfEmpty();
    pos = DriftPosRepository(db: db, ids: ids, clock: clock, deviceId: device);
    hotel = DriftHotelRepository(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: device,
    );
    invoices = DriftInvoiceRepository(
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
    ownerId = (await StaffDirectory(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: device,
    ).createOwner('Mme Ngo')).id;
    await invoices.saveProfile(
      const BusinessProfileInput(
        legalName: 'Hôtel du Wouri SARL',
        niu: 'M012345678901A',
        address: 'Bd de la Liberté',
        city: 'Douala',
        taxRegime: TaxRegime.real,
      ),
    );
    final type = await hotel.saveRoomType(
      name: 'Standard',
      nightlyRateXaf: 15000,
      capacity: 2,
    );
    final room = await hotel.saveRoom(number: '101', roomTypeId: type.id);
    stay = await hotel.createReservation(
      ReservationDraft(
        roomId: room.id,
        guestName: 'Awa Ngono',
        guestPhone: '699000001',
        stay: StayPeriod(d(13), d(15)),
      ),
    );
  });

  tearDown(() => db.close());

  group('facture du séjour', () {
    test('hébergement et tickets de la chambre, scellée et chaînée', () async {
      await settledStay();
      final row = await invoices.issueForStay(stay.id, customerNiu: 'p0123');
      final doc = DriftInvoiceRepository.documentOf(row);

      expect(row.number, 'FC1-000001');
      expect(row.reservationId, stay.id);
      expect(row.orderId, isNull);
      expect(doc.stay, contains(stay.reference));
      expect(doc.stay, contains('chambre 101'));
      expect(doc.sourceLine, startsWith('Séjour : '));
      expect(doc.customerName, 'Awa Ngono');
      expect(doc.customerNiu, 'P0123');
      expect(doc.lines.first.name, contains('Hébergement chambre 101'));
      expect(doc.lines.first.quantity, 2);
      expect(doc.lines.first.unitPriceXaf, 15000);
      expect(doc.lines[1].name, startsWith('Poulet DG (ticket '));
      expect(doc.tax.inclTaxXaf, 30000 + pouletXaf);
      expect(doc.tax.exclTaxXaf + doc.tax.vatXaf, doc.tax.inclTaxXaf);
      expect(
        doc.payments.fold(0, (s, p) => s + p.amountXaf),
        doc.tax.inclTaxXaf,
      );
      expect(await invoices.verifyInvoices(), isEmpty);
      final queued = await db.select(db.eInvoiceSubmissions).get();
      expect(queued.single.invoiceId, row.id);
      expect(
        ThermalInvoiceLayout.render(doc, contentHash: row.contentHash),
        contains(startsWith('Séjour : ')),
      );
      expect((await invoices.watchStayInvoice(stay.id).first)?.row.id, row.id);
    });

    test('trop-perçu rendu : les paiements égalent le total', () async {
      await settledStay(extraCashXaf: 2000);
      final doc = DriftInvoiceRepository.documentOf(
        await invoices.issueForStay(stay.id),
      );
      expect(doc.payments.last.method, 'Rendu au client');
      expect(doc.payments.last.amountXaf, -2000);
      expect(
        doc.payments.fold(0, (s, p) => s + p.amountXaf),
        doc.tax.inclTaxXaf,
      );
    });

    test('une seule facture, après le départ seulement', () async {
      await hotel.checkIn(stay.id, card);
      await expectLater(
        invoices.issueForStay(stay.id),
        throwsA(isA<InvoicingException>()),
      );
      await hotel.recordPayment(
        stay.id,
        method: PaymentMethod.cash,
        amountXaf: 30000,
      );
      await hotel.checkOut(stay.id);
      await invoices.issueForStay(stay.id);
      await expectLater(
        invoices.issueForStay(stay.id),
        throwsA(isA<InvoicingException>()),
      );
      expect(await db.select(db.invoices).get(), hasLength(1));
    });

    test('un ticket mis sur la chambre ne se facture pas à part', () async {
      final orderId = await settledStay();
      expect(await invoices.watchInvoiceableOrders().first, isEmpty);
      await expectLater(
        invoices.issue(orderId),
        throwsA(isA<InvoicingException>()),
      );
    });

    test('ticket déjà facturé à part : repris une seule fois', () async {
      final orderId = await settledStay();
      // Situation antérieure à la v13 : facture du ticket déjà émise.
      final apart = DriftInvoiceRepository.documentOf(
        await _legacyTicketInvoice(db, invoices, orderId),
      );
      final doc = DriftInvoiceRepository.documentOf(
        await invoices.issueForStay(stay.id),
      );
      expect(doc.lines, hasLength(1));
      expect(doc.tax.inclTaxXaf, 30000);
      expect(apart.tax.inclTaxXaf, pouletXaf);
      expect(
        doc.payments.fold(0, (s, p) => s + p.amountXaf),
        doc.tax.inclTaxXaf,
      );
      expect(await invoices.verifyInvoices(), isEmpty);
    });

    test('pas d’avoir sur une facture de séjour', () async {
      await settledStay();
      final row = await invoices.issueForStay(stay.id);
      final notes = DriftCreditNoteRepository(
        db: db,
        ids: ids,
        clock: clock,
        deviceId: device,
      );
      await expectLater(
        notes.issue(
          invoiceId: row.id,
          quantities: {0: 1},
          reason: 'Erreur',
          refundMethod: PaymentMethod.cash,
          authorizedBy: ownerId,
        ),
        throwsA(isA<InvoicingException>()),
      );
    });
  });

  group('rapport Z', () {
    test('la réception apparaît par moyen et entre dans les espèces', () async {
      await settledStay();
      final cashAtDesk = 30000 + pouletXaf - 10000;
      final x = await closing.preview(openingFloatXaf: 5000);
      expect(x.receptionCount, 2);
      expect(
        {for (final r in x.reception) r.method: r.amountXaf},
        {'Espèces': cashAtDesk, 'Orange Money': 10000},
      );
      expect(x.receptionCashXaf, cashAtDesk);
      // Le ticket mis sur la chambre reste une vente (pas un encaissement).
      expect(x.grossSalesXaf, pouletXaf);
      expect(x.cashSalesXaf, 0);
      expect(x.expectedCashXaf, 5000 + cashAtDesk);

      final z = await closing.close(
        closedBy: ownerId,
        openingFloatXaf: 5000,
        countedCashXaf: 5000 + cashAtDesk,
      );
      final doc = DriftClosingRepository.documentOf(z);
      expect(doc.receptionCount, 2);
      expect(doc.cashVarianceXaf, 0);
      final linked = await (db.select(
        db.zReportItems,
      )..where((i) => i.entityTable.equals('reservation_payments'))).get();
      expect(linked, hasLength(2));

      // Déjà clôturés : la période suivante repart de zéro.
      final next = await closing.preview();
      expect(next.receptionCount, 0);
      expect(next.toJson().containsKey('reception'), isFalse);
      expect(await closing.verifyReports(), isEmpty);
    });
  });
}

/// Facture d'un ticket mis sur la chambre, émise comme avant la v13
/// (la règle actuelle la refuse) : même scellement, même série.
Future<InvoiceRow> _legacyTicketInvoice(
  AppDatabase db,
  DriftInvoiceRepository invoices,
  String orderId,
) async {
  final charge = await (db.select(
    db.roomCharges,
  )..where((c) => c.orderId.equals(orderId))).getSingle();
  // `room_charges` est en ajout seul : le déclencheur est levé, le temps
  // de masquer le lien et de reproduire une facture émise avant la v13.
  await db.customStatement('DROP TRIGGER trg_room_charges_no_update');
  await (db.update(db.roomCharges)..where((c) => c.id.equals(charge.id))).write(
    RoomChargesCompanion(deletedAt: Value(DateTime.utc(2026))),
  );
  final row = await invoices.issue(orderId);
  await (db.update(db.roomCharges)..where((c) => c.id.equals(charge.id))).write(
    const RoomChargesCompanion(deletedAt: Value(null)),
  );
  return row;
}
