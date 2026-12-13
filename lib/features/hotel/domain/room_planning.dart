import 'package:gestia/features/hotel/domain/hotel.dart';
import 'package:gestia/features/hotel/domain/stay_period.dart';
import 'package:meta/meta.dart';

/// Case du planning : la réservation qui occupe la chambre cette nuit-là.
@immutable
class PlanningCell {
  const PlanningCell({required this.reservation, required this.isArrival});

  final Reservation reservation;

  /// Première nuit visible du séjour (début du bandeau).
  final bool isArrival;
}

/// Ligne du planning : une chambre et ses nuits, une case par jour.
@immutable
class PlanningRow {
  const PlanningRow({required this.room, required this.cells});

  final Room room;

  /// Une entrée par jour affiché ; `null` = chambre libre cette nuit-là.
  final List<PlanningCell?> cells;

  int get occupiedNights => cells.whereType<PlanningCell>().length;
}

/// Planning des chambres sur [days] nuits à partir de [from].
///
/// Seules les réservations qui bloquent la chambre (confirmées ou en
/// séjour) apparaissent.
List<PlanningRow> buildPlanning({
  required List<Room> rooms,
  required List<Reservation> reservations,
  required DateTime from,
  required int days,
}) {
  final start = StayPeriod.day(from);
  final byRoom = <String, List<Reservation>>{};
  for (final r in reservations) {
    if (r.status.holdsRoom) (byRoom[r.roomId] ??= []).add(r);
  }
  return [
    for (final room in rooms)
      PlanningRow(
        room: room,
        cells: [
          for (var i = 0; i < days; i++)
            _cell(byRoom[room.id], start.add(Duration(days: i)), i == 0),
        ],
      ),
  ];
}

PlanningCell? _cell(List<Reservation>? list, DateTime night, bool firstDay) {
  if (list == null) return null;
  for (final r in list) {
    if (r.stay.coversNight(night)) {
      return PlanningCell(
        reservation: r,
        isArrival: firstDay || r.stay.arrival == night,
      );
    }
  }
  return null;
}

/// Taux d'occupation (0 à 1) du planning.
double occupancyRate(List<PlanningRow> rows) {
  final total = rows.fold(0, (sum, r) => sum + r.cells.length);
  if (total == 0) return 0;
  return rows.fold(0, (sum, r) => sum + r.occupiedNights) / total;
}
