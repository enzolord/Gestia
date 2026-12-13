import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/printing/printable.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/hotel/data/drift_hotel_repository.dart';
import 'package:gestia/features/hotel/domain/folio.dart';
import 'package:gestia/features/hotel/domain/folio_printable.dart';
import 'package:gestia/features/hotel/domain/hotel.dart';
import 'package:gestia/features/hotel/domain/hotel_enums.dart';
import 'package:gestia/features/hotel/domain/stay_period.dart';
import 'package:gestia/features/menu/data/demo_menu_seeder.dart';
import 'package:gestia/features/pos/data/drift_pos_repository.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late DriftHotelRepository hotel;
  late DriftPosRepository pos;
  late Reservation stay;
  final clock = FixedClock(DateTime.utc(2026, 12, 13, 14));
  const ids = UuidV7Generator();
  DateTime d(int day) => DateTime.utc(2026, 12, day);

  const card = GuestRegistration(
    fullName: 'Awa Ngono',
    nationality: 'Camerounaise',
    idDocumentType: IdDocumentType.nationalId,
    idDocumentNumber: '112233445',
  );

  Future<Folio> folio() async => (await hotel.watchFolio(stay.id).first)!;

  Future<String> ticket() async {
    final menu = await pos.watchMenu().first;
    final id = await pos.openOrder(type: OrderType.dineIn);
    await pos.addItem(
      id,
      menu.items.firstWhere((i) => i.name == 'Poulet DG').id,
    );
    return id;
  }

  setUp(() async {
    db = createTestDatabase();
    await DemoMenuSeeder(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: 'caisse-1',
    ).seedIfEmpty();
    pos = DriftPosRepository(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: 'caisse-1',
    );
    hotel = DriftHotelRepository(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: 'caisse-1',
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

  test('arrivée : fiche de police, client en séjour', () async {
    await hotel.checkIn(stay.id, card);
    final f = await folio();
    expect(f.reservation.status, ReservationStatus.checkedIn);
    expect(f.reservation.checkedInAt, clock.now());
    expect(f.registration?.idDocumentNumber, '112233445');
    expect(await hotel.watchInHouse().first, hasLength(1));
  });

  test('refuse l’arrivée avant la date ou sans pièce d’identité', () async {
    final later = await hotel.createReservation(
      ReservationDraft(
        roomId: stay.roomId,
        guestName: 'Paul',
        stay: StayPeriod(d(20), d(21)),
      ),
    );
    expect(() => hotel.checkIn(later.id, card), throwsA(isA<HotelException>()));
    expect(
      () => hotel.checkIn(
        stay.id,
        const GuestRegistration(
          fullName: 'Awa',
          nationality: 'Camerounaise',
          idDocumentType: IdDocumentType.passport,
          idDocumentNumber: ' ',
        ),
      ),
      throwsA(isA<HotelException>()),
    );
  });

  test(
    'note unique : hébergement + ticket du restaurant, départ soldé',
    () async {
      await hotel.recordPayment(
        stay.id,
        method: PaymentMethod.cash,
        amountXaf: 10000,
      );
      await hotel.checkIn(stay.id, card);
      final orderId = await ticket();
      await hotel.chargeOrderToRoom(orderId, stay.id);

      final order = await (db.select(
        db.orders,
      )..where((o) => o.id.equals(orderId))).getSingle();
      expect(order.status, OrderStatus.paid);
      expect(order.customerId, stay.customerId);
      final payment = await (db.select(
        db.payments,
      )..where((p) => p.orderId.equals(orderId))).getSingle();
      expect(payment.method, PaymentMethod.roomCharge);
      expect(payment.reference, stay.reference);

      var f = await folio();
      expect(f.charges, hasLength(2));
      final restaurant = f.charges.last.amountXaf;
      expect(f.totalXaf, 30000 + restaurant);
      expect(f.balanceXaf, 20000 + restaurant);
      expect(f.canCheckOut, isFalse);
      await expectLater(
        hotel.checkOut(stay.id),
        throwsA(isA<HotelException>()),
      );

      await hotel.recordPayment(
        stay.id,
        method: PaymentMethod.mtnMobileMoney,
        amountXaf: f.balanceXaf,
        reference: 'MP123',
      );
      await hotel.checkOut(stay.id);
      f = await folio();
      expect(f.reservation.status, ReservationStatus.checkedOut);
      expect(f.balanceXaf, 0);
      expect(await hotel.watchInHouse().first, isEmpty);

      final lines = ThermalLayout.render(
        FolioPrintable.of(f, header: const ['Hôtel du Wouri']),
      ).join('\n');
      expect(lines, contains('NOTE DE SÉJOUR ${stay.reference}'));
      expect(lines, contains('Reste à payer'));
    },
  );

  test(
    'un ticket ne va que sur une chambre en séjour, une seule fois',
    () async {
      final orderId = await ticket();
      expect(
        () => hotel.chargeOrderToRoom(orderId, stay.id),
        throwsA(isA<HotelException>()),
      );
      await hotel.checkIn(stay.id, card);
      await hotel.chargeOrderToRoom(orderId, stay.id);
      expect(
        () => hotel.chargeOrderToRoom(orderId, stay.id),
        throwsA(
          isA<HotelException>().having(
            (e) => e.message,
            'message',
            'Ce ticket est clos.',
          ),
        ),
      );
    },
  );

  test('en séjour : prolongation permise, chambre et arrivée figées', () async {
    await hotel.checkIn(stay.id, card);
    final longer = await hotel.updateReservation(
      stay.id,
      ReservationDraft(
        roomId: stay.roomId,
        guestName: stay.guestName,
        guestPhone: stay.guestPhone,
        stay: StayPeriod(d(13), d(17)),
      ),
    );
    expect(longer.stay.nights, 4);
    expect(
      () => hotel.updateReservation(
        stay.id,
        ReservationDraft(
          roomId: stay.roomId,
          guestName: stay.guestName,
          stay: StayPeriod(d(14), d(17)),
        ),
      ),
      throwsA(isA<HotelException>()),
    );
  });

  test('« Sur la chambre » n’est pas un moyen de régler la note', () {
    expect(
      () => hotel.recordPayment(
        stay.id,
        method: PaymentMethod.roomCharge,
        amountXaf: 1000,
      ),
      throwsA(isA<HotelException>()),
    );
  });
}
