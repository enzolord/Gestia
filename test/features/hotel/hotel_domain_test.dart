import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/features/hotel/domain/hotel.dart';
import 'package:gestia/features/hotel/domain/hotel_enums.dart';
import 'package:gestia/features/hotel/domain/room_planning.dart';
import 'package:gestia/features/hotel/domain/stay_period.dart';

void main() {
  DateTime d(int day) => DateTime.utc(2026, 12, day);

  group('StayPeriod', () {
    test('compte les nuits et refuse un départ avant l’arrivée', () {
      expect(StayPeriod(d(13), d(16)).nights, 3);
      expect(() => StayPeriod(d(13), d(13)), throwsArgumentError);
    });

    test('ramène les dates au jour calendaire', () {
      final stay = StayPeriod(
        DateTime.utc(2026, 12, 13, 22, 30),
        DateTime.utc(2026, 12, 14, 9),
      );
      expect(stay.arrival, d(13));
      expect(stay.nights, 1);
    });

    test('un départ le matin libère la chambre pour une arrivée le soir', () {
      final first = StayPeriod(d(13), d(15));
      expect(first.overlaps(StayPeriod(d(15), d(17))), isFalse);
      expect(first.overlaps(StayPeriod(d(14), d(16))), isTrue);
      expect(first.overlaps(StayPeriod(d(10), d(20))), isTrue);
      expect(first.coversNight(d(14)), isTrue);
      expect(first.coversNight(d(15)), isFalse);
    });
  });

  group('planning', () {
    const type = RoomType(
      id: 't',
      name: 'Standard',
      nightlyRateXaf: 15000,
      capacity: 2,
    );
    const r101 = Room(id: 'r1', number: '101', roomType: type);
    const r102 = Room(id: 'r2', number: '102', roomType: type);

    Reservation booking(
      String id,
      String roomId,
      int from,
      int to, {
      ReservationStatus status = ReservationStatus.confirmed,
    }) => Reservation(
      id: id,
      reference: 'RC1-$id',
      roomId: roomId,
      roomNumber: roomId,
      guestName: 'Client $id',
      stay: StayPeriod(d(from), d(to)),
      adults: 1,
      status: status,
      source: ReservationSource.phone,
      nightlyRateXaf: 15000,
      createdAt: d(1),
    );

    test('place chaque séjour sur ses nuits, annulations exclues', () {
      final rows = buildPlanning(
        rooms: const [r101, r102],
        reservations: [
          booking('a', 'r1', 12, 15),
          booking('b', 'r2', 14, 15, status: ReservationStatus.cancelled),
        ],
        from: d(13),
        days: 4,
      );
      final cells = rows.first.cells;
      expect(cells.map((c) => c?.reservation.id), ['a', 'a', null, null]);
      // Séjour commencé avant la fenêtre : le bandeau démarre au 1er jour.
      expect(cells.first!.isArrival, isTrue);
      expect(cells[1]!.isArrival, isFalse);
      expect(rows.last.occupiedNights, 0);
      expect(occupancyRate(rows), 2 / 8);
    });

    test('calcule l’hébergement et le reste à payer', () {
      final r = Reservation(
        id: 'x',
        reference: 'RC1-0001',
        roomId: 'r1',
        roomNumber: '101',
        guestName: 'Awa',
        stay: StayPeriod(d(13), d(16)),
        adults: 2,
        status: ReservationStatus.confirmed,
        source: ReservationSource.whatsapp,
        nightlyRateXaf: 20000,
        paidXaf: 25000,
        createdAt: d(1),
      );
      expect(r.lodgingXaf, 60000);
      expect(r.balanceXaf, 35000);
    });
  });
}
