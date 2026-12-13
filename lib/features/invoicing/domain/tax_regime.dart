/// Régime fiscal du restaurant (CGI Cameroun). Stocké par nom.
enum TaxRegime {
  /// Impôt libératoire / forfaitaire : TVA non collectée.
  flat('Forfaitaire (sans TVA)', collectsVat: false),

  /// Régime simplifié : TVA 19,25 %.
  simplified('Simplifié', collectsVat: true),

  /// Régime du réel : TVA 19,25 %.
  real('Réel', collectsVat: true);

  TaxRegime(this.label, {required this.collectsVat});

  final String label;
  final bool collectsVat;
}

/// Taux de TVA du Cameroun en points de base : 17,5 % + 10 % de centimes
/// additionnels communaux = 19,25 %.
const cameroonVatRateBp = 1925;
