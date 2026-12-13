import 'package:gestia/features/hotel/domain/hotel.dart';
import 'package:gestia/features/hotel/domain/hotel_enums.dart';
import 'package:meta/meta.dart';

/// Fiche de police (registre des voyageurs) remplie à l'arrivée.
@immutable
class GuestRegistration {
  const GuestRegistration({
    required this.fullName,
    required this.nationality,
    required this.idDocumentType,
    required this.idDocumentNumber,
    this.birthDate,
    this.birthPlace,
    this.profession,
    this.residence,
    this.comingFrom,
    this.goingTo,
  });

  final String fullName;
  final String nationality;
  final IdDocumentType idDocumentType;
  final String idDocumentNumber;
  final DateTime? birthDate;
  final String? birthPlace;
  final String? profession;

  /// Domicile habituel.
  final String? residence;

  /// Provenance et destination.
  final String? comingFrom;
  final String? goingTo;
}

/// Ligne débitrice de la note : hébergement ou ticket de la caisse.
@immutable
class FolioCharge {
  const FolioCharge({
    required this.label,
    required this.amountXaf,
    required this.date,
    this.orderId,
  });

  final String label;
  final int amountXaf;
  final DateTime date;

  /// Ticket de la caisse mis sur la chambre, le cas échéant.
  final String? orderId;
}

/// Note unique du séjour : hébergement, consommations du restaurant et du
/// bar mises sur la chambre, acomptes et paiements.
@immutable
class Folio {
  const Folio({
    required this.reservation,
    required this.charges,
    required this.payments,
    this.registration,
  });

  final Reservation reservation;
  final List<FolioCharge> charges;
  final List<ReservationPayment> payments;
  final GuestRegistration? registration;

  int get totalXaf => charges.fold(0, (sum, c) => sum + c.amountXaf);
  int get paidXaf => payments.fold(0, (sum, p) => sum + p.amountXaf);

  /// Reste à payer (négatif : trop-perçu à rendre).
  int get balanceXaf => totalXaf - paidXaf;

  /// Le client peut partir : séjour en cours et note soldée.
  bool get canCheckOut =>
      reservation.status == ReservationStatus.checkedIn && balanceXaf <= 0;
}
