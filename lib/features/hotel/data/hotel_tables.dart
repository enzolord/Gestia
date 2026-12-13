// Les contraintes CHECK de drift référencent la colonne elle-même.
// ignore_for_file: recursive_getters

import 'package:drift/drift.dart';
import 'package:gestia/core/database/tables/sync_columns.dart';
import 'package:gestia/features/customers/data/customer_tables.dart';
import 'package:gestia/features/hotel/domain/hotel_enums.dart';
import 'package:gestia/features/pos/data/order_tables.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';

/// Catégories de chambres et tarif de base par nuit (v9).
@DataClassName('RoomTypeRow')
class RoomTypes extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 60)();
  TextColumn get description => text().nullable()();
  IntColumn get nightlyRateXaf =>
      integer().check(nightlyRateXaf.isBiggerOrEqualValue(0))();
  IntColumn get capacity => integer().check(capacity.isBiggerThanValue(0))();
}

/// Chambres (v9). Le numéro est unique parmi les chambres actives ; une
/// chambre retirée garde son historique (`deletedAt`).
@DataClassName('RoomRow')
class Rooms extends Table with SyncColumns {
  TextColumn get number => text().withLength(min: 1, max: 20)();
  TextColumn get roomTypeId => text().references(RoomTypes, #id)();
  TextColumn get floor => text().nullable()();
  TextColumn get notes => text().nullable()();
}

/// Réservations (v9). Arrivée incluse, départ exclu, à minuit UTC.
@DataClassName('ReservationRow')
class Reservations extends Table with SyncColumns {
  /// Numéro lisible, unique : préfixe de l'appareil + compteur local.
  TextColumn get reference => text()();
  TextColumn get roomId => text().references(Rooms, #id)();
  TextColumn get customerId => text().nullable().references(Customers, #id)();
  TextColumn get guestName => text().withLength(min: 1, max: 120)();
  TextColumn get guestPhone => text().nullable()();
  DateTimeColumn get arrivalDate => dateTime()();
  DateTimeColumn get departureDate => dateTime()();
  IntColumn get adults => integer().check(adults.isBiggerThanValue(0))();
  IntColumn get children => integer()
      .withDefault(const Constant(0))
      .check(children.isBiggerOrEqualValue(0))();
  TextColumn get status => textEnum<ReservationStatus>()();
  TextColumn get source => textEnum<ReservationSource>()();

  /// Tarif convenu, figé à la réservation.
  IntColumn get nightlyRateXaf =>
      integer().check(nightlyRateXaf.isBiggerOrEqualValue(0))();
  TextColumn get notes => text().nullable()();

  /// Arrivée et départ effectifs (v10).
  DateTimeColumn get checkedInAt => dateTime().nullable()();
  DateTimeColumn get checkedOutAt => dateTime().nullable()();
}

/// Fiche de police (registre des voyageurs) remplie à l'arrivée (v10).
/// Une par réservation : son identifiant est celui de la réservation.
@DataClassName('GuestRegistrationRow')
class GuestRegistrations extends Table with SyncColumns {
  TextColumn get reservationId => text().references(Reservations, #id)();
  TextColumn get fullName => text().withLength(min: 1, max: 120)();
  TextColumn get nationality => text().withLength(min: 1, max: 60)();
  DateTimeColumn get birthDate => dateTime().nullable()();
  TextColumn get birthPlace => text().nullable()();
  TextColumn get profession => text().nullable()();
  TextColumn get residence => text().nullable()();
  TextColumn get idDocumentType => textEnum<IdDocumentType>()();
  TextColumn get idDocumentNumber => text().withLength(min: 1, max: 40)();
  TextColumn get comingFrom => text().nullable()();
  TextColumn get goingTo => text().nullable()();
}

/// Tickets de la caisse mis sur la note d'une chambre, en ajout seul (v10).
@DataClassName('RoomChargeRow')
class RoomCharges extends Table with SyncColumns {
  TextColumn get reservationId => text().references(Reservations, #id)();
  TextColumn get orderId => text().references(Orders, #id)();
  IntColumn get amountXaf => integer().check(amountXaf.isBiggerThanValue(0))();
}

/// Acomptes et paiements d'une réservation, en ajout seul (v9).
@DataClassName('ReservationPaymentRow')
class ReservationPayments extends Table with SyncColumns {
  TextColumn get reservationId => text().references(Reservations, #id)();
  TextColumn get method => textEnum<PaymentMethod>()();
  IntColumn get amountXaf => integer().check(amountXaf.isBiggerThanValue(0))();
  TextColumn get reference => text().nullable()();
}
