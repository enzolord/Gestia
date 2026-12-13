enum StockUnit {
  piece('pce'),
  kg('kg'),
  g('g'),
  l('L'),
  ml('mL');

  StockUnit(this.symbol);

  /// Abréviation affichée après une quantité.
  final String symbol;
}

/// Motif d'un mouvement de stock. Les valeurs sont stockées par nom :
/// n'en renommer aucune, seulement en ajouter.
enum StockMovementReason {
  /// Entrée de marchandise (achat, livraison).
  purchase,

  /// Consommation théorique d'une vente (fiche technique × quantité).
  sale,

  /// Perte déclarée (casse, périmé, repas du personnel...).
  waste,

  /// Correction manuelle.
  adjustment,

  /// Écart constaté lors d'un inventaire (coulage non expliqué).
  inventory,

  /// Retour en stock d'articles remboursés par un avoir.
  returned,
}
