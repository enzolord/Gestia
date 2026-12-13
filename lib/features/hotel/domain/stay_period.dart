import 'package:meta/meta.dart';

/// Séjour d'une date d'arrivée (incluse) à une date de départ (exclue).
///
/// Les dates sont des jours calendaires, représentés à minuit UTC pour
/// éviter tout décalage de fuseau ou d'heure d'été. Une nuit = un jour
/// entre l'arrivée et le départ : un client qui part le matin libère la
/// chambre pour un client qui arrive le soir même.
@immutable
class StayPeriod {
  StayPeriod(DateTime arrival, DateTime departure)
    : arrival = day(arrival),
      departure = day(departure) {
    if (!this.departure.isAfter(this.arrival)) {
      throw ArgumentError('Le départ doit suivre l’arrivée.');
    }
  }

  final DateTime arrival;
  final DateTime departure;

  /// Jour calendaire de [date] (sa date locale si elle n'est pas en UTC).
  static DateTime day(DateTime date) =>
      DateTime.utc(date.year, date.month, date.day);

  /// Nombre de nuits facturées.
  int get nights => departure.difference(arrival).inDays;

  /// Vrai si les deux séjours partagent au moins une nuit.
  bool overlaps(StayPeriod other) =>
      arrival.isBefore(other.departure) && other.arrival.isBefore(departure);

  /// Vrai si le client dort sur place la nuit du jour [date].
  bool coversNight(DateTime date) {
    final d = day(date);
    return !d.isBefore(arrival) && d.isBefore(departure);
  }

  @override
  bool operator ==(Object other) =>
      other is StayPeriod &&
      other.arrival == arrival &&
      other.departure == departure;

  @override
  int get hashCode => Object.hash(arrival, departure);

  @override
  String toString() => 'StayPeriod($arrival → $departure)';
}
