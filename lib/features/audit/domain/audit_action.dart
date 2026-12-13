/// Actions sensibles inscrites au journal d'audit.
///
/// Stockées par nom : n'en renommer aucune, seulement en ajouter.
enum AuditAction {
  /// Ticket annulé (motif et montant conservés).
  orderCancelled('Annulation de ticket'),

  /// Réduction accordée sur un ticket (points de fidélité en V1).
  discountGranted('Remise accordée'),

  /// Remboursement d'un paiement. Réservé au futur module d'avoirs.
  refund('Remboursement'),

  /// Facture émise (numéro et empreinte du contenu).
  invoiceIssued('Facture émise'),

  /// Identité fiscale de l'établissement modifiée.
  businessProfileChanged('Identité fiscale modifiée');

  AuditAction(this.label);

  final String label;
}
