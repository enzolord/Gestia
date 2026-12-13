import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/features/hotel/domain/hotel_enums.dart';
import 'package:gestia/features/hotel/domain/stay_period.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:gestia/features/reports/domain/hotel_report.dart';

void main() {
  DateTime d(int day) => DateTime.utc(2026, 12, day);

  HotelReportStay stay(
    String id,
    int from,
    int to, {
    int rate = 20000,
    ReservationStatus status = ReservationStatus.confirmed,
    ReservationSource source = ReservationSource.direct,
  }) => HotelReportStay(
    id: id,
    period: StayPeriod(d(from), d(to)),
    status: status,
    source: source,
    nightlyRateXaf: rate,
  );

  final rooms = [
    HotelReportRoom(id: 'a', createdAt: d(1)),
    HotelReportRoom(id: 'b', createdAt: d(1)),
    HotelReportRoom(id: 'c', createdAt: d(1)),
    HotelReportRoom(id: 'd', createdAt: d(1)),
  ];

  test('occupation, ADR et RevPAR sur les nuits de la période', () {
    // Nuits du 10 au 12 (3 nuits × 4 chambres = 12 nuitées disponibles).
    final r = HotelReportBuilder.build(
      from: d(10),
      to: d(13),
      rooms: rooms,
      stays: [
        // 2 nuits dans la période (10 et 11), la nuit du 9 est hors période.
        stay('1', 9, 12, source: ReservationSource.bookingCom),
        // 3 nuits, client parti : compte.
        stay('2', 10, 13, rate: 15000, status: ReservationStatus.checkedOut),
        // 1 nuit, en séjour.
        stay('3', 12, 14, rate: 30000, status: ReservationStatus.checkedIn),
        // Annulée et non présentée : aucune nuitée vendue.
        stay('4', 10, 12, status: ReservationStatus.cancelled),
        stay('5', 11, 12, status: ReservationStatus.noShow),
      ],
    );
    expect(r.availableRoomNights, 12);
    expect(r.soldRoomNights, 6);
    expect(r.occupancy, 0.5);
    expect(r.roomRevenueXaf, 2 * 20000 + 3 * 15000 + 30000);
    expect(r.adrXaf, (115000 / 6).round());
    expect(r.revParXaf, (115000 / 12).round());
    expect(r.cancelledCount, 1);
    expect(r.noShowCount, 1);
    expect([for (final n in r.byNight) n.soldRooms], [2, 2, 2]);
  });

  test('revenu par canal, trié par montant', () {
    final r = HotelReportBuilder.build(
      from: d(10),
      to: d(12),
      rooms: rooms,
      stays: [
        stay('1', 10, 12, rate: 25000, source: ReservationSource.bookingCom),
        stay('2', 10, 11, rate: 10000),
        stay('3', 11, 12, rate: 12000),
      ],
    );
    expect(r.byChannel.map((c) => c.source), [
      ReservationSource.bookingCom,
      ReservationSource.direct,
    ]);
    final direct = r.byChannel.last;
    expect(direct.reservations, 2);
    expect(direct.roomNights, 2);
    expect(direct.revenueXaf, 22000);
  });

  test('une chambre créée ou retirée en cours de période', () {
    final r = HotelReportBuilder.build(
      from: d(10),
      to: d(14),
      rooms: [
        HotelReportRoom(id: 'a', createdAt: d(1)),
        HotelReportRoom(id: 'b', createdAt: DateTime.utc(2026, 12, 12, 9)),
        HotelReportRoom(id: 'c', createdAt: d(1), deletedAt: d(11)),
      ],
      stays: const [],
    );
    // a : 4 nuits ; b : 12 et 13 ; c : 10 seulement.
    expect([for (final n in r.byNight) n.availableRooms], [2, 1, 2, 2]);
    expect(r.occupancy, 0);
    expect(r.adrXaf, 0);
    expect(r.revParXaf, 0);
  });

  test('encaissements de la réception dans la fenêtre', () {
    final r = HotelReportBuilder.build(
      from: d(10),
      to: d(11),
      rooms: rooms,
      stays: const [],
      payments: [
        HotelReportPayment(
          method: PaymentMethod.cash,
          amountXaf: 10000,
          at: DateTime.utc(2026, 12, 10, 8),
        ),
        HotelReportPayment(
          method: PaymentMethod.orangeMoney,
          amountXaf: 30000,
          at: DateTime.utc(2026, 12, 10, 20),
        ),
        HotelReportPayment(
          method: PaymentMethod.cash,
          amountXaf: 5000,
          at: DateTime.utc(2026, 12, 10, 21),
        ),
        // Hors période.
        HotelReportPayment(
          method: PaymentMethod.card,
          amountXaf: 99000,
          at: d(11),
        ),
      ],
    );
    expect(r.collectedXaf, 45000);
    expect(r.collections.first.method, PaymentMethod.orangeMoney);
    expect(r.collections.last.count, 2);
  });
}
