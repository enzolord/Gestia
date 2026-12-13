// Les contraintes CHECK de drift référencent la colonne elle-même.
// ignore_for_file: recursive_getters

import 'package:drift/drift.dart';
import 'package:gestia/core/database/tables/sync_columns.dart';
import 'package:gestia/features/hotel/data/hotel_tables.dart';
import 'package:gestia/features/hotel/domain/hotel_enums.dart';

/// Calendriers iCal reliant une chambre à un canal de vente (Booking.com,
/// Expedia…). L'état de synchronisation est propre à l'appareil qui importe.
@DataClassName('ChannelFeedRow')
class ChannelFeeds extends Table with SyncColumns {
  TextColumn get roomId => text().references(Rooms, #id)();
  TextColumn get channel => textEnum<ReservationSource>()();
  TextColumn get importUrl => text().nullable()();
  TextColumn get exportToken => text().withLength(min: 16, max: 64)();
  DateTimeColumn get lastSyncAt => dateTime().nullable()();
  TextColumn get lastError => text().nullable()();
  IntColumn get failureCount => integer()
      .withDefault(const Constant(0))
      .check(failureCount.isBiggerOrEqualValue(0))();
  DateTimeColumn get nextAttemptAt => dateTime().nullable()();
}

/// Réservations créées à partir d'un événement d'un calendrier de canal.
@DataClassName('ChannelBookingRow')
class ChannelBookings extends Table with SyncColumns {
  TextColumn get feedId => text().references(ChannelFeeds, #id)();
  TextColumn get externalUid => text()();
  TextColumn get reservationId => text().references(Reservations, #id)();
}
