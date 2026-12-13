import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/hotel/data/drift_hotel_repository.dart';
import 'package:gestia/features/hotel/domain/hotel.dart';
import 'package:gestia/features/hotel/domain/hotel_enums.dart';
import 'package:gestia/features/hotel/domain/stay_period.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:gestia/features/reports/data/drift_hotel_report_repository.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late DriftHotelRepository hotel;
  DateTime d(int day) => DateTime.utc(2026, 12, day);
  final clock = FixedClock(DateTime.utc(2026, 12, 2, 10));

  setUp(() async {
    db = createTestDatabase();
    hotel = DriftHotelRepository(
      db: db,
      ids: const UuidV7Generator(),
      clock: clock,
      deviceId: 'caisse-1',
    );
  });

  tearDown(() => db.close());

  test('lit chambres, réservations et encaissements de la base', () async {
    final type = await hotel.saveRoomType(
      name: 'Standard',
      nightlyRateXaf: 20000,
      capacity: 2,
    );
    final r101 = await hotel.saveRoom(number: '101', roomTypeId: type.id);
    await hotel.saveRoom(number: '102', roomTypeId: type.id);
    final booking = await hotel.createReservation(
      ReservationDraft(
        roomId: r101.id,
        guestName: 'Awa Ngono',
        stay: StayPeriod(d(10), d(12)),
        source: ReservationSource.bookingCom,
      ),
    );
    final cancelled = await hotel.createReservation(
      ReservationDraft(
        roomId: r101.id,
        guestName: 'Paul Etoa',
        stay: StayPeriod(d(12), d(13)),
        source: ReservationSource.phone,
      ),
    );
    await hotel.cancelReservation(cancelled.id, reason: 'Vol annulé');
    await hotel.recordPayment(
      booking.id,
      method: PaymentMethod.cash,
      amountXaf: 15000,
    );

    final report = await DriftHotelReportRepository(db).load(d(1), d(15));
    // Chambres créées le 2 : 13 nuits chacune.
    expect(report.availableRoomNights, 2 * 13);
    expect(report.soldRoomNights, 2);
    expect(report.roomRevenueXaf, 40000);
    expect(report.byChannel.single.source, ReservationSource.bookingCom);
    expect(report.cancelledCount, 1);
    expect(report.collectedXaf, 15000);
  });
}
