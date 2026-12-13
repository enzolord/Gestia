import 'package:gestia/features/inventory/domain/stock_enums.dart';
import 'package:meta/meta.dart';

/// Règle métier des stocks non respectée. Le message s'affiche tel quel.
@immutable
class InventoryException implements Exception {
  const InventoryException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Arrondit une quantité au millième (grammes d'un kilo, millilitres d'un
/// litre) : évite les écarts fantômes dus aux flottants.
double roundQuantity(double value) {
  final rounded = (value * 1000).round() / 1000;
  return rounded == 0 ? 0 : rounded;
}

/// Formate une quantité sans zéros inutiles : `1.500` → `1,5`.
String formatQuantity(double value, StockUnit unit) {
  final q = roundQuantity(value);
  var text = q.toStringAsFixed(3);
  text = text.replaceFirst(RegExp(r'\.?0+$'), '').replaceAll('.', ',');
  return '$text ${unit.symbol}';
}

enum StockStatus { ok, low, out }

/// Niveau de stock d'un ingrédient (somme de ses mouvements).
@immutable
class StockLevel {
  const StockLevel({
    required this.id,
    required this.name,
    required this.unit,
    required this.quantity,
    required this.alertThreshold,
    required this.unitCostXaf,
  });

  final String id;
  final String name;
  final StockUnit unit;
  final double quantity;
  final double alertThreshold;
  final int unitCostXaf;

  StockStatus get status {
    final q = roundQuantity(quantity);
    if (q <= 0) return StockStatus.out;
    if (q <= alertThreshold) return StockStatus.low;
    return StockStatus.ok;
  }

  /// À commander : en rupture ou sous le seuil d'alerte.
  bool get needsRestock => status != StockStatus.ok;

  int get valueXaf => quantity <= 0 ? 0 : (quantity * unitCostXaf).round();
}

/// Ingrédient d'une fiche technique.
@immutable
class RecipeIngredient {
  const RecipeIngredient({
    required this.id,
    required this.stockItemId,
    required this.name,
    required this.unit,
    required this.quantity,
    required this.unitCostXaf,
  });

  final String id;
  final String stockItemId;
  final String name;
  final StockUnit unit;
  final double quantity;
  final int unitCostXaf;

  int get costXaf => (quantity * unitCostXaf).round();
}

/// Fiche technique d'un article de la carte.
@immutable
class MenuRecipe {
  const MenuRecipe({
    required this.menuItemId,
    required this.name,
    required this.priceXaf,
    required this.ingredients,
  });

  final String menuItemId;
  final String name;
  final int priceXaf;
  final List<RecipeIngredient> ingredients;

  /// Coût matière théorique d'une portion.
  int get costXaf => ingredients.fold(0, (sum, i) => sum + i.costXaf);

  /// Part du prix de vente consommée en matière (`null` si prix nul).
  double? get foodCostRate => priceXaf == 0 ? null : costXaf / priceXaf;
}

/// Inventaire enregistré, pour l'historique.
@immutable
class InventoryCountSummary {
  const InventoryCountSummary({
    required this.id,
    required this.countedAt,
    required this.itemCount,
    required this.varianceValueXaf,
    this.note,
  });

  final String id;
  final DateTime countedAt;
  final int itemCount;

  /// Valeur nette des écarts (négative : manque).
  final int varianceValueXaf;
  final String? note;
}

/// Écart entre consommation théorique et stock réel d'un ingrédient, sur la
/// période écoulée depuis l'inventaire précédent.
@immutable
class VarianceLine {
  const VarianceLine({
    required this.stockItemId,
    required this.name,
    required this.unit,
    required this.purchased,
    required this.sold,
    required this.wasted,
    required this.expected,
    required this.counted,
    required this.unitCostXaf,
  });

  final String stockItemId;
  final String name;
  final StockUnit unit;

  /// Entrées de la période.
  final double purchased;

  /// Consommation théorique des ventes (positive).
  final double sold;

  /// Pertes déclarées (positives).
  final double wasted;

  /// Stock théorique au moment du comptage.
  final double expected;
  final double counted;
  final int unitCostXaf;

  /// Écart non expliqué (négatif : manque, c'est le coulage).
  double get variance => roundQuantity(counted - expected);

  int get varianceValueXaf => (variance * unitCostXaf).round();
}

/// Rapport d'écarts d'un inventaire.
@immutable
class InventoryReport {
  const InventoryReport({
    required this.countId,
    required this.countedAt,
    required this.lines,
    this.periodStart,
    this.note,
  });

  final String countId;
  final DateTime countedAt;

  /// Inventaire précédent (`null` : depuis le début).
  final DateTime? periodStart;
  final List<VarianceLine> lines;
  final String? note;

  /// Valeur des manques (positive).
  int get shrinkageValueXaf => lines.fold(
    0,
    (sum, l) => l.varianceValueXaf < 0 ? sum - l.varianceValueXaf : sum,
  );

  /// Valeur nette des écarts (manques et surplus).
  int get netVarianceValueXaf =>
      lines.fold(0, (sum, l) => sum + l.varianceValueXaf);

  /// Valeur de la consommation théorique des ventes.
  int get soldValueXaf =>
      lines.fold(0, (sum, l) => sum + (l.sold * l.unitCostXaf).round());

  /// Taux de coulage : manques / consommation théorique (`null` si aucune
  /// vente valorisée sur la période).
  double? get shrinkageRate =>
      soldValueXaf == 0 ? null : shrinkageValueXaf / soldValueXaf;
}

/// Article de la carte, pour rattacher une fiche technique.
@immutable
class RecipeTarget {
  const RecipeTarget({
    required this.menuItemId,
    required this.name,
    required this.priceXaf,
  });

  final String menuItemId;
  final String name;
  final int priceXaf;
}
