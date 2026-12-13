import 'package:gestia/features/hotel/domain/folio.dart';
import 'package:gestia/features/hotel/domain/hotel_enums.dart';
import 'package:gestia/features/hotel/domain/stay_period.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:meta/meta.dart';

/// Catégorie de chambre et son tarif par nuit.
@immutable
class RoomType {
  const RoomType({
    required this.id,
    required this.name,
    required this.nightlyRateXaf,
    required this.capacity,
    this.description,
  });

  final String id;
  final String name;
  final int nightlyRateXaf;

  /// Nombre de personnes au plus.
  final int capacity;
  final String? description;
}

/// Chambre de l'établissement.
@immutable
class Room {
  const Room({
    required this.id,
    required this.number,
    required this.roomType,
    this.floor,
    this.notes,
  });

  final String id;

  /// Numéro affiché (ex. `101`, `B2`), unique parmi les chambres actives.
  final String number;
  final RoomType roomType;
  final String? floor;
  final String? notes;
}

/// Réservation d'une chambre pour un séjour.
@immutable
class Reservation {
  const Reservation({
    required this.id,
    required this.reference,
    required this.roomId,
    required this.roomNumber,
    required this.guestName,
    required this.stay,
    required this.adults,
    required this.status,
    required this.source,
    required this.nightlyRateXaf,
    required this.createdAt,
    this.children = 0,
    this.guestPhone,
    this.customerId,
    this.notes,
    this.paidXaf = 0,
    this.checkedInAt,
    this.checkedOutAt,
  });

  final String id;

  /// Numéro lisible (ex. `RC1-0007`).
  final String reference;
  final String roomId;
  final String roomNumber;
  final String guestName;

  /// Format E.164.
  final String? guestPhone;

  /// Fiche client du CRM liée (créée au besoin à partir du téléphone).
  final String? customerId;
  final StayPeriod stay;
  final int adults;
  final int children;
  final ReservationStatus status;
  final ReservationSource source;

  /// Tarif convenu par nuit, figé à la réservation.
  final int nightlyRateXaf;
  final String? notes;

  /// Acomptes et paiements reçus.
  final int paidXaf;
  final DateTime createdAt;
  final DateTime? checkedInAt;
  final DateTime? checkedOutAt;

  /// Hébergement dû pour le séjour.
  int get lodgingXaf => nightlyRateXaf * stay.nights;

  /// Reste à payer sur l'hébergement.
  int get balanceXaf => lodgingXaf - paidXaf;
}

/// Acompte ou paiement reçu pour une réservation.
@immutable
class ReservationPayment {
  const ReservationPayment({
    required this.id,
    required this.method,
    required this.amountXaf,
    required this.createdAt,
    this.reference,
  });

  final String id;
  final PaymentMethod method;
  final int amountXaf;

  /// Référence de la transaction Mobile Money ou du reçu.
  final String? reference;
  final DateTime createdAt;
}

/// Règle de l'hôtel non respectée. Le message s'affiche tel quel.
@immutable
class HotelException implements Exception {
  const HotelException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Données saisies pour créer ou modifier une réservation.
@immutable
class ReservationDraft {
  const ReservationDraft({
    required this.roomId,
    required this.guestName,
    required this.stay,
    this.guestPhone,
    this.adults = 1,
    this.children = 0,
    this.source = ReservationSource.direct,
    this.nightlyRateXaf,
    this.notes,
  });

  final String roomId;
  final String guestName;
  final String? guestPhone;
  final StayPeriod stay;
  final int adults;
  final int children;
  final ReservationSource source;

  /// Tarif négocié ; à défaut, celui du type de chambre.
  final int? nightlyRateXaf;
  final String? notes;
}

/// Accès aux chambres et réservations, indépendant du stockage.
abstract interface class HotelRepository {
  // --- Chambres -------------------------------------------------------------

  Future<RoomType> saveRoomType({
    required String name,
    required int nightlyRateXaf,
    required int capacity,
    String? id,
    String? description,
  });

  Future<Room> saveRoom({
    required String number,
    required String roomTypeId,
    String? id,
    String? floor,
    String? notes,
  });

  /// Retire une chambre du parc (refusé si des réservations l'occupent).
  Future<void> archiveRoom(String id);

  Stream<List<RoomType>> watchRoomTypes();

  /// Chambres actives, triées par numéro.
  Stream<List<Room>> watchRooms();

  // --- Réservations ---------------------------------------------------------

  /// Crée une réservation confirmée. Refusée si la chambre est déjà prise
  /// sur une des nuits ou si le nombre de personnes dépasse sa capacité.
  Future<Reservation> createReservation(ReservationDraft draft);

  /// Modifie une réservation confirmée (dates, chambre, client, tarif).
  /// Pendant le séjour, seuls le départ (prolongation ou départ anticipé),
  /// le tarif, les personnes et les remarques changent.
  Future<Reservation> updateReservation(String id, ReservationDraft draft);

  /// Annule une réservation confirmée ; le motif va au journal d'audit.
  Future<void> cancelReservation(String id, {required String reason});

  /// Marque comme non présenté un client attendu qui n'est pas venu.
  Future<void> markNoShow(String id);

  /// Enregistre un acompte (ajout seul).
  Future<void> recordPayment(
    String reservationId, {
    required PaymentMethod method,
    required int amountXaf,
    String? reference,
  });

  /// Réservations qui touchent la période [from] – [to] (exclu), annulées
  /// comprises si [includeInactive].
  Stream<List<Reservation>> watchReservations({
    required DateTime from,
    required DateTime to,
    bool includeInactive = false,
  });

  Stream<List<ReservationPayment>> watchPayments(String reservationId);

  // --- Séjour ---------------------------------------------------------------

  /// Arrivée du client : fiche de police, réservation « en séjour ».
  /// Refusée avant la date d'arrivée.
  Future<void> checkIn(String reservationId, GuestRegistration registration);

  /// Met un ticket de la caisse sur la note de la chambre : le ticket est
  /// réglé avec la méthode « Sur la chambre » et rattaché au séjour.
  Future<void> chargeOrderToRoom(String orderId, String reservationId);

  /// Départ du client ; refusé tant que la note n'est pas soldée.
  Future<void> checkOut(String reservationId);

  /// Clients en séjour (choix de la chambre depuis la caisse).
  Stream<List<Reservation>> watchInHouse();

  /// Note du séjour, mise à jour en direct.
  Stream<Folio?> watchFolio(String reservationId);
}
