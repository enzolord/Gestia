import 'package:meta/meta.dart';

/// Ligne servant au calcul d'un total, indépendante de la base.
@immutable
class PricedLine {
  const PricedLine({required this.unitPriceXaf, required this.quantity})
    : assert(unitPriceXaf >= 0, 'prix négatif'),
      assert(quantity > 0, 'quantité nulle ou négative');

  final int unitPriceXaf;
  final int quantity;

  int get subtotalXaf => unitPriceXaf * quantity;
}

/// Règles de calcul de la caisse (logique pure, testée unitairement).
abstract final class OrderTotals {
  static int totalXaf(Iterable<PricedLine> lines) =>
      lines.fold(0, (sum, l) => sum + l.subtotalXaf);

  /// Monnaie à rendre ; négatif si le montant reçu est insuffisant.
  static int changeDueXaf({required int totalXaf, required int receivedXaf}) =>
      receivedXaf - totalXaf;

  /// Numéro de ticket unique hors ligne : préfixe appareil + compteur.
  static String ticketNumber({
    required String devicePrefix,
    required int sequence,
  }) => '$devicePrefix-${sequence.toString().padLeft(4, '0')}';
}
