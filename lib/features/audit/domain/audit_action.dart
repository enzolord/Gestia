/// Actions sensibles inscrites au journal d'audit.
///
/// Stockées par nom : n'en renommer aucune, seulement en ajouter.
enum AuditAction {
  /// Ticket annulé (motif et montant conservés).
  orderCancelled('Annulation de ticket'),

  /// Réduction accordée sur un ticket (points de fidélité en V1).
  discountGranted('Remise accordée'),

  /// Avoir émis : remboursement d'une facture (numéro, moyen, montant).
  refund('Avoir et remboursement'),

  /// Facture émise (numéro et empreinte du contenu).
  invoiceIssued('Facture émise'),

  /// Identité fiscale de l'établissement modifiée.
  businessProfileChanged('Identité fiscale modifiée'),

  /// Rapport Z de clôture (numéro, totaux, écart de caisse).
  zReportClosed('Clôture Z'),

  /// Paiement Mobile Money saisi hors ligne, reconnu reçu ou non reçu par
  /// le gérant après contrôle sur le téléphone marchand.
  mobileMoneyVerified('Paiement Mobile Money vérifié à la main'),

  /// Réservation d'hôtel annulée (numéro, chambre, acomptes reçus, motif).
  reservationCancelled('Annulation de réservation'),

  /// Chambre mise hors service (numéro, motif) : elle sort de la vente.
  roomOutOfService('Chambre hors service'),

  /// Chambre remise en service (numéro, durée hors service).
  roomBackInService('Chambre remise en service'),

  /// Prix d'un article, d'une variante ou d'une option de la carte modifié
  /// (ancien et nouveau prix).
  menuPriceChanged('Prix de la carte modifié'),

  /// Article retiré de la carte (nom, prix, catégorie).
  menuItemRemoved('Article retiré de la carte'),

  /// Membre du personnel ajouté (nom, rôle, PIN défini ou non).
  staffCreated('Membre du personnel ajouté'),

  /// Nom ou rôle d'un membre modifié (avant, après).
  staffUpdated('Membre du personnel modifié'),

  /// Code PIN défini ou réinitialisé (jamais le PIN lui-même).
  staffPinChanged('Code PIN modifié'),

  /// Compte désactivé : il ne peut plus se connecter.
  staffDeactivated('Compte du personnel désactivé'),

  /// Compte réactivé.
  staffReactivated('Compte du personnel réactivé'),

  /// Connexion par code PIN sur cet appareil.
  staffSignedIn('Connexion au poste'),

  /// Compte verrouillé après trop d'échecs de code PIN.
  staffPinLocked('Compte verrouillé (PIN erroné)'),

  /// Réglage de l'appareil modifié (préfixe des tickets, verrouillage).
  deviceSettingChanged("Réglage de l'appareil modifié");

  AuditAction(this.label);

  final String label;
}
