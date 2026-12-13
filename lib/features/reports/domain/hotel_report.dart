import 'package:gestia/features/hotel/domain/hotel_enums.dart';
import 'package:gestia/features/hotel/domain/stay_period.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:gestia/features/pos/domain/payment_method_label.dart';
import 'package:meta/meta.dart';

// --- Données d'entrée (lues en base) ----------------------------------------

/// Chambre telle que vue par le rapport : elle est vendable chaque nuit
/// entre sa création et son retrait éventuel.
@immutable
class HotelReportRoom {
  const HotelReportRoom({
    required this.id,
    required this.createdAt,
    this.deletedAt,
  });

  final String id;
  final DateTime createdAt;
  final DateTime? deletedAt;

  /// Vrai si la chambre existait la nuit du jour [night].
  bool sellableOn(DateTime night) {
    final d = StayPeriod.day(night);
    if (StayPeriod.day(createdAt).isAfter(d)) return false;
    final removed = deletedAt;
    return removed == null || StayPeriod.day(removed).isAfter(d);
  }
}

@immutable
class HotelReportStay {
  const HotelReportStay({
    required this.id,
    required this.period,
    required this.status,
    required this.source,
    required this.nightlyRateXaf,
  });

  final String id;
  final StayPeriod period;
  final ReservationStatus status;
  final ReservationSource source;
  final int nightlyRateXaf;

  /// Une nuit est vendue si la réservation tient (ou a tenu) la chambre.
  bool get sold => status.holdsRoom || status == ReservationStatus.checkedOut;
}

/// Encaissement de la réception (acompte ou solde d'une réservation).
@immutable
class HotelReportPayment {
  const HotelReportPayment({
    required this.method,
    required this.amountXaf,
    required this.at,
  });

  final PaymentMethod method;
  final int amountXaf;
  final DateTime at;
}

// --- Résultat ---------------------------------------------------------------

/// Occupation d'une nuit.
@immutable
class HotelNight {
  const HotelNight({
    required this.night,
    required this.availableRooms,
    required this.soldRooms,
    required this.revenueXaf,
  });

  /// Jour calendaire, minuit UTC.
  final DateTime night;
  final int availableRooms;
  final int soldRooms;
  final int revenueXaf;

  double get occupancy => availableRooms == 0 ? 0 : soldRooms / availableRooms;
}

/// Production d'un canal de vente (Booking.com, direct, téléphone…).
@immutable
class ChannelRevenue {
  const ChannelRevenue({
    required this.source,
    required this.reservations,
    required this.roomNights,
    required this.revenueXaf,
  });

  final ReservationSource source;
  final int reservations;
  final int roomNights;
  final int revenueXaf;

  String get label => source.label;
}

@immutable
class ReceptionCollection {
  const ReceptionCollection({
    required this.method,
    required this.amountXaf,
    required this.count,
  });

  final PaymentMethod method;
  final int amountXaf;
  final int count;

  String get label => method.label;
}

/// Indicateurs hôteliers d'une période : taux d'occupation, prix moyen
/// (ADR), revenu par chambre disponible (RevPAR), production par canal et
/// encaissements de la réception.
@immutable
class HotelReport {
  const HotelReport({
    required this.from,
    required this.to,
    required this.byNight,
    required this.byChannel,
    required this.collections,
    required this.cancelledCount,
    required this.noShowCount,
  });

  /// Première nuit incluse et dernière nuit exclue, minuit UTC.
  final DateTime from;
  final DateTime to;
  final List<HotelNight> byNight;
  final List<ChannelRevenue> byChannel;
  final List<ReceptionCollection> collections;
  final int cancelledCount;
  final int noShowCount;

  int get availableRoomNights =>
      byNight.fold(0, (s, n) => s + n.availableRooms);
  int get soldRoomNights => byNight.fold(0, (s, n) => s + n.soldRooms);
  int get roomRevenueXaf => byNight.fold(0, (s, n) => s + n.revenueXaf);

  /// Nuits vendues / nuits disponibles, entre 0 et 1.
  double get occupancy =>
      availableRoomNights == 0 ? 0 : soldRoomNights / availableRoomNights;

  /// Average Daily Rate : revenu hébergement / nuits vendues.
  int get adrXaf =>
      soldRoomNights == 0 ? 0 : (roomRevenueXaf / soldRoomNights).round();

  /// Revenue Per Available Room : revenu hébergement / nuits disponibles.
  int get revParXaf => availableRoomNights == 0
      ? 0
      : (roomRevenueXaf / availableRoomNights).round();

  int get collectedXaf => collections.fold(0, (s, c) => s + c.amountXaf);
}

abstract final class HotelReportBuilder {
  /// Calcule le rapport des nuits de [from] (incluse) à [to] (exclue).
  ///
  /// Les encaissements comptés sont ceux reçus entre [collectedFrom] et
  /// [collectedTo] (instants UTC), par défaut les mêmes bornes que les nuits.
  static HotelReport build({
    required DateTime from,
    required DateTime to,
    required List<HotelReportRoom> rooms,
    required List<HotelReportStay> stays,
    List<HotelReportPayment> payments = const [],
    DateTime? collectedFrom,
    DateTime? collectedTo,
  }) {
    final first = StayPeriod.day(from);
    final last = StayPeriod.day(to);
    final nights = [
      for (
        var d = first;
        d.isBefore(last);
        d = DateTime.utc(d.year, d.month, d.day + 1)
      )
        d,
    ];
    final sold = [
      for (final s in stays)
        if (s.sold) s,
    ];
    final byNight = [
      for (final n in nights)
        () {
          final occupying = [
            for (final s in sold)
              if (s.period.coversNight(n)) s,
          ];
          return HotelNight(
            night: n,
            availableRooms: rooms.where((r) => r.sellableOn(n)).length,
            soldRooms: occupying.length,
            revenueXaf: occupying.fold(0, (t, s) => t + s.nightlyRateXaf),
          );
        }(),
    ];

    final channels = <ReservationSource, (int, int, int)>{};
    for (final s in sold) {
      final n = nights.where(s.period.coversNight).length;
      if (n == 0) continue;
      final (count, roomNights, revenue) = channels[s.source] ?? (0, 0, 0);
      channels[s.source] = (
        count + 1,
        roomNights + n,
        revenue + n * s.nightlyRateXaf,
      );
    }
    final byChannel = [
      for (final MapEntry(:key, :value) in channels.entries)
        ChannelRevenue(
          source: key,
          reservations: value.$1,
          roomNights: value.$2,
          revenueXaf: value.$3,
        ),
    ]..sort((a, b) => b.revenueXaf.compareTo(a.revenueXaf));

    final windowFrom = collectedFrom ?? first;
    final windowTo = collectedTo ?? last;
    final methods = <PaymentMethod, (int, int)>{};
    for (final p in payments) {
      if (p.at.isBefore(windowFrom) || !p.at.isBefore(windowTo)) continue;
      final (amount, count) = methods[p.method] ?? (0, 0);
      methods[p.method] = (amount + p.amountXaf, count + 1);
    }
    final collections = [
      for (final MapEntry(:key, :value) in methods.entries)
        ReceptionCollection(method: key, amountXaf: value.$1, count: value.$2),
    ]..sort((a, b) => b.amountXaf.compareTo(a.amountXaf));

    bool touches(HotelReportStay s) => nights.any(s.period.coversNight);
    return HotelReport(
      from: first,
      to: last,
      byNight: byNight,
      byChannel: byChannel,
      collections: collections,
      cancelledCount: stays
          .where((s) => s.status == ReservationStatus.cancelled && touches(s))
          .length,
      noShowCount: stays
          .where((s) => s.status == ReservationStatus.noShow && touches(s))
          .length,
    );
  }
}
