import 'dart:math';

import 'package:gestia/features/channels/domain/ical.dart';
import 'package:gestia/features/hotel/domain/hotel_enums.dart';
import 'package:gestia/features/hotel/domain/stay_period.dart';
import 'package:meta/meta.dart';

/// Lien entre une chambre de Gestia et son calendrier chez un canal de vente.
@immutable
class ChannelFeed {
  const ChannelFeed({
    required this.id,
    required this.roomId,
    required this.roomNumber,
    required this.channel,
    required this.importUrl,
    required this.exportToken,
    this.lastSyncAt,
    this.lastError,
    this.failureCount = 0,
    this.nextAttemptAt,
  });

  final String id;
  final String roomId;
  final String roomNumber;
  final ReservationSource channel;

  /// Lien iCal fourni par le canal (lecture des réservations du canal).
  final String? importUrl;

  /// Jeton secret de l'adresse d'export (calendrier Gestia lu par le canal).
  final String exportToken;
  final DateTime? lastSyncAt;
  final String? lastError;
  final int failureCount;
  final DateTime? nextAttemptAt;

  /// Vrai si une importation est due à [now].
  bool isDue(DateTime now) =>
      importUrl != null &&
      (nextAttemptAt == null || !now.isBefore(nextAttemptAt!));
}

/// Réservation déjà créée à partir d'un événement du canal.
@immutable
class ImportedBooking {
  const ImportedBooking({
    required this.externalUid,
    required this.reservationId,
    required this.stay,
    required this.status,
  });

  final String externalUid;
  final String reservationId;
  final StayPeriod stay;
  final ReservationStatus status;
}

/// Ce qu'une importation doit faire dans le planning.
sealed class ImportAction {
  const ImportAction();
}

final class CreateBooking extends ImportAction {
  const CreateBooking(this.event);

  final IcalEvent event;
}

final class MoveBooking extends ImportAction {
  const MoveBooking(this.booking, this.event);

  final ImportedBooking booking;
  final IcalEvent event;
}

final class CancelBooking extends ImportAction {
  const CancelBooking(this.booking);

  final ImportedBooking booking;
}

abstract final class ChannelSyncPlanner {
  /// Compare le calendrier du canal aux réservations déjà importées.
  ///
  /// - nouvel événement à venir : réservation à créer ;
  /// - dates changées d'une réservation pas encore arrivée : à déplacer ;
  /// - événement disparu d'une réservation pas encore arrivée : à annuler
  ///   (les séjours passés sortent normalement du flux et restent intacts).
  static List<ImportAction> plan({
    required List<IcalEvent> events,
    required List<ImportedBooking> imported,
    required DateTime today,
  }) {
    final day = StayPeriod.day(today);
    final byUid = {for (final b in imported) b.externalUid: b};
    final seen = <String>{};
    final actions = <ImportAction>[];
    for (final e in events) {
      if (!seen.add(e.uid)) continue;
      final known = byUid[e.uid];
      if (known == null) {
        if (e.stay.departure.isAfter(day)) actions.add(CreateBooking(e));
      } else if (known.status == ReservationStatus.confirmed &&
          known.stay != e.stay) {
        actions.add(MoveBooking(known, e));
      }
    }
    for (final b in imported) {
      if (seen.contains(b.externalUid)) continue;
      if (b.status == ReservationStatus.confirmed &&
          !b.stay.arrival.isBefore(day)) {
        actions.add(CancelBooking(b));
      }
    }
    return actions;
  }
}

/// Rythme des synchronisations, tolérant aux coupures d'Internet.
abstract final class ChannelSyncSchedule {
  /// Intervalle normal entre deux importations réussies.
  static const interval = Duration(minutes: 30);

  /// Attente avant la prochaine tentative après [failures] échecs de suite :
  /// 2, 4, 8… minutes, plafonnée à 2 heures.
  static Duration retryDelay(int failures) {
    final minutes = 2 * pow(2, max(0, failures - 1)).toInt();
    return Duration(minutes: min(minutes, 120));
  }
}
