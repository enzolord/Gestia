import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/database/outbox_recorder.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/sync/sync_applier.dart';
import 'package:gestia/core/sync/sync_message.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/audit/domain/audit_action.dart';
import 'package:gestia/features/hotel/data/drift_hotel_repository.dart';
import 'package:gestia/features/hotel/domain/hotel.dart';
import 'package:gestia/features/hotel/domain/hotel_enums.dart';
import 'package:gestia/features/hotel/domain/stay_period.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late DriftHotelRepository hotel;
  late Room room;
  final clock = FixedClock(DateTime.utc(2026, 12, 13, 10));
  DateTime d(int day) => DateTime.utc(2026, 12, day);

  DriftHotelRepository repo(String device) => DriftHotelRepository(
    db: db,
    ids: const UuidV7Generator(),
    clock: clock,
    deviceId: device,
  );

  ReservationDraft draft({
    int from = 13,
    int to = 15,
    String name = 'Awa Ngono',
    String? phone,
    int adults = 1,
    int? rate,
    String? roomId,
  }) => ReservationDraft(
    roomId: roomId ?? room.id,
    guestName: name,
    guestPhone: phone,
    stay: StayPeriod(d(from), d(to)),
    adults: adults,
    source: ReservationSource.phone,
    nightlyRateXaf: rate,
  );

  setUp(() async {
    db = createTestDatabase();
    hotel = repo('caisse-1');
    final type = await hotel.saveRoomType(
      name: 'Standard',
      nightlyRateXaf: 15000,
      capacity: 2,
    );
    room = await hotel.saveRoom(number: '101', roomTypeId: type.id);
  });

  tearDown(() => db.close());

  test('crée une réservation au tarif du type, numérotée', () async {
    final r = await hotel.createReservation(draft());
    expect(r.reference, 'RC1-0001');
    expect(r.roomNumber, '101');
    expect(r.status, ReservationStatus.confirmed);
    expect(r.lodgingXaf, 30000);
    final second = await hotel.createReservation(draft(from: 20, to: 21));
    expect(second.reference, 'RC1-0002');
  });

  test(
    'refuse la surréservation, accepte un départ / arrivée le même jour',
    () async {
      await hotel.createReservation(draft());
      await expectLater(
        hotel.createReservation(draft(from: 14, to: 16, name: 'Paul')),
        throwsA(
          isA<HotelException>().having(
            (e) => e.message,
            'message',
            contains('déjà réservée du 13/12 au 15/12'),
          ),
        ),
      );
      final next = await hotel.createReservation(draft(from: 15, to: 16));
      expect(next.stay.arrival, d(15));
    },
  );

  test('une réservation annulée libère la chambre', () async {
    final r = await hotel.createReservation(draft());
    await hotel.cancelReservation(r.id, reason: 'Mission reportée');
    await hotel.createReservation(draft(name: 'Paul'));
    final audit =
        await (db.select(db.auditEntries)..where(
              (a) => a.action.equals(AuditAction.reservationCancelled.name),
            ))
            .getSingle();
    expect(audit.reason, 'Mission reportée');
    expect(audit.entityId, r.id);
  });

  test('refuse une annulation sans motif', () async {
    final r = await hotel.createReservation(draft());
    expect(
      () => hotel.cancelReservation(r.id, reason: ' '),
      throwsA(isA<HotelException>()),
    );
  });

  test('modifier une réservation ne la bloque pas contre elle-même', () async {
    final r = await hotel.createReservation(draft());
    final moved = await hotel.updateReservation(
      r.id,
      draft(to: 16, rate: 12000),
    );
    expect(moved.stay.nights, 3);
    expect(moved.lodgingXaf, 36000);
    expect(moved.reference, r.reference);
  });

  test('refuse plus de personnes que la capacité', () {
    expect(
      () => hotel.createReservation(draft(adults: 3)),
      throwsA(isA<HotelException>()),
    );
  });

  test('relie la réservation à la fiche client par le téléphone', () async {
    final r = await hotel.createReservation(draft(phone: '699 00 00 01'));
    expect(r.guestPhone, '+237699000001');
    final customer = await (db.select(
      db.customers,
    )..where((c) => c.id.equals(r.customerId!))).getSingle();
    expect(customer.fullName, 'Awa Ngono');
    final again = await hotel.createReservation(
      draft(from: 20, to: 22, phone: '+237699000001'),
    );
    expect(again.customerId, r.customerId);
  });

  test('enregistre les acomptes ; Mobile Money exige une référence', () async {
    final r = await hotel.createReservation(draft());
    expect(
      () => hotel.recordPayment(
        r.id,
        method: PaymentMethod.orangeMoney,
        amountXaf: 10000,
      ),
      throwsA(isA<HotelException>()),
    );
    await hotel.recordPayment(
      r.id,
      method: PaymentMethod.orangeMoney,
      amountXaf: 10000,
      reference: 'OM123',
    );
    final list = await hotel.watchReservations(from: d(13), to: d(14)).first;
    expect(list.single.paidXaf, 10000);
    expect(list.single.balanceXaf, 20000);
    // Acomptes en ajout seul, même en SQL direct.
    expect(
      () => db.customStatement('DELETE FROM reservation_payments'),
      throwsA(anything),
    );
  });

  test('non présenté : seulement une fois l’arrivée passée', () async {
    final future = await hotel.createReservation(draft(from: 20, to: 21));
    expect(() => hotel.markNoShow(future.id), throwsA(isA<HotelException>()));
    final today = await hotel.createReservation(draft());
    await hotel.markNoShow(today.id);
    final active = await hotel.watchReservations(from: d(13), to: d(14)).first;
    expect(active, isEmpty);
  });

  test('ne retire pas une chambre réservée ; numéro unique', () async {
    await hotel.createReservation(draft());
    expect(() => hotel.archiveRoom(room.id), throwsA(isA<HotelException>()));
    expect(
      () => hotel.saveRoom(number: '101', roomTypeId: room.roomType.id),
      throwsA(isA<HotelException>()),
    );
  });

  test('inscrit chambres et réservations au journal de synchro', () async {
    await hotel.createReservation(draft());
    final tables = (await OutboxRecorder(
      db,
      clock,
    ).pending()).map((e) => e.entityTable).toSet();
    expect(tables, containsAll(['room_types', 'rooms', 'reservations']));
  });

  test(
    'la caisse serveur refuse une réservation concurrente hors ligne',
    () async {
      await hotel.createReservation(draft());
      // Réservation faite sur une tablette déconnectée pour la même nuit.
      final tablet = createTestDatabase();
      addTearDown(tablet.close);
      final now = clock.now();
      final row = ReservationRow(
        id: 'tablette-1',
        reference: 'RT1-0001',
        roomId: room.id,
        guestName: 'Paul',
        arrivalDate: d(14),
        departureDate: d(15),
        adults: 1,
        children: 0,
        status: ReservationStatus.confirmed,
        source: ReservationSource.walkIn,
        nightlyRateXaf: 15000,
        createdAt: now,
        updatedAt: now,
        originDeviceId: 'tablette',
      );
      final result = await SyncApplier(db, clock, authority: true).apply(
        SyncChange(
          seq: 1,
          table: 'reservations',
          entityId: row.id,
          operation: 'upsert',
          data: row.toJson(),
        ),
        originDeviceId: 'tablette',
      );
      expect(result.status, ApplyStatus.rejected);
      expect(result.correction?['deletedAt'], isNotNull);
      final stored = await (db.select(
        db.reservations,
      )..where((r) => r.id.equals('tablette-1'))).getSingleOrNull();
      expect(stored, isNull);
    },
  );
}
