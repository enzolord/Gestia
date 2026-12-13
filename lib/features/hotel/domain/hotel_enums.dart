/// Statut d'une réservation.
///
/// Stockés par nom : n'en renommer aucun, seulement en ajouter.
enum ReservationStatus {
  /// Chambre bloquée pour les dates, client pas encore arrivé.
  confirmed,

  /// Client arrivé, chambre occupée.
  checkedIn,

  /// Client parti, note soldée.
  checkedOut,

  /// Réservation annulée (motif conservé au journal d'audit).
  cancelled,

  /// Client jamais arrivé.
  noShow;

  /// Vrai si la réservation occupe encore la chambre sur ses dates.
  bool get holdsRoom => this == confirmed || this == checkedIn;

  String get label => switch (this) {
    confirmed => 'Confirmée',
    checkedIn => 'En séjour',
    checkedOut => 'Partie',
    cancelled => 'Annulée',
    noShow => 'Non présentée',
  };
}

/// Canal par lequel la réservation est arrivée.
///
/// Stockés par nom : n'en renommer aucun, seulement en ajouter.
enum ReservationSource {
  direct,
  phone,
  whatsapp,
  walkIn,
  bookingCom,
  expedia,
  company,
  other;

  String get label => switch (this) {
    direct => 'Direct',
    phone => 'Téléphone',
    whatsapp => 'WhatsApp',
    walkIn => 'Sans réservation',
    bookingCom => 'Booking.com',
    expedia => 'Expedia',
    company => 'Entreprise / agence',
    other => 'Autre',
  };
}

/// Pièce d'identité relevée sur la fiche de police.
///
/// Stockés par nom : n'en renommer aucun, seulement en ajouter.
enum IdDocumentType {
  nationalId,
  passport,
  residencePermit,
  drivingLicence,
  other;

  String get label => switch (this) {
    nationalId => 'CNI',
    passport => 'Passeport',
    residencePermit => 'Carte de séjour',
    drivingLicence => 'Permis de conduire',
    other => 'Autre',
  };
}
