import 'package:drift/drift.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/features/hotel/domain/stay_period.dart';
import 'package:gestia/features/reports/domain/hotel_report.dart';

/// Lecture des chambres, réservations et encaissements de la réception pour
/// les rapports hôteliers (base locale, hors ligne).
class DriftHotelReportRepository {
  DriftHotelReportRepository(this._db);

  final AppDatabase _db;

  /// Se met à jour à chaque réservation, chambre ou encaissement.
  Stream<HotelReport> watch(DateTime from, DateTime to) async* {
    yield await load(from, to);
    yield* _db
        .tableUpdates(
          TableUpdateQuery.onAllTables([
            _db.rooms,
            _db.reservations,
            _db.reservationPayments,
          ]),
        )
        .asyncMap((_) => load(from, to));
  }

  /// Nuits de [from] (incluse) à [to] (exclue) ; encaissements reçus entre
  /// les mêmes instants.
  Future<HotelReport> load(DateTime from, DateTime to) async {
    final firstNight = StayPeriod.day(from.toLocal());
    final lastNight = StayPeriod.day(to.toLocal());
    final rooms = await _db.select(_db.rooms).get();
    final r = _db.reservations;
    final reservations =
        await (_db.select(r)..where(
              (x) =>
                  x.deletedAt.isNull() &
                  x.arrivalDate.isSmallerThanValue(lastNight) &
                  x.departureDate.isBiggerThanValue(firstNight),
            ))
            .get();
    final p = _db.reservationPayments;
    final payments =
        await (_db.select(p)..where(
              (x) =>
                  x.deletedAt.isNull() &
                  x.createdAt.isBiggerOrEqualValue(from) &
                  x.createdAt.isSmallerThanValue(to),
            ))
            .get();
    return HotelReportBuilder.build(
      from: firstNight,
      to: lastNight,
      collectedFrom: from,
      collectedTo: to,
      rooms: [
        for (final x in rooms)
          HotelReportRoom(
            id: x.id,
            createdAt: x.createdAt.toLocal(),
            deletedAt: x.deletedAt?.toLocal(),
          ),
      ],
      stays: [
        for (final x in reservations)
          HotelReportStay(
            id: x.id,
            period: StayPeriod(x.arrivalDate, x.departureDate),
            status: x.status,
            source: x.source,
            nightlyRateXaf: x.nightlyRateXaf,
          ),
      ],
      payments: [
        for (final x in payments)
          HotelReportPayment(
            method: x.method,
            amountXaf: x.amountXaf,
            at: x.createdAt,
          ),
      ],
    );
  }
}
