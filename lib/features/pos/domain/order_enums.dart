enum OrderStatus { open, sentToKitchen, paid, cancelled }

enum OrderType { dineIn, takeaway, delivery }

/// Moyens de paiement courants au Cameroun.
///
/// `loyalty` : part du ticket réglée avec des points de fidélité.
/// Stockés par nom : n'en renommer aucun, seulement en ajouter.
enum PaymentMethod {
  cash,
  mtnMobileMoney,
  orangeMoney,
  card,
  loyalty,

  /// Ticket mis sur la note d'une chambre (Gestia Hôtel), réglé au départ.
  roomCharge,
}
