import 'package:gestia/features/inventory/domain/inventory.dart';
import 'package:gestia/features/inventory/domain/stock_enums.dart';

/// Stocks, fiches techniques et inventaires, indépendants du stockage.
///
/// Tout fonctionne hors ligne : chaque écriture va dans la base locale et
/// dans le journal de synchronisation, dans une même transaction. Les
/// mouvements de stock sont en ajout seul : on corrige par un nouveau
/// mouvement, jamais en modifiant l'historique.
abstract interface class InventoryRepository {
  /// Ingrédients actifs et leur niveau, triés par nom.
  Stream<List<StockLevel>> watchStock();

  Future<String> createItem({
    required String name,
    required StockUnit unit,
    double alertThreshold = 0,
    int unitCostXaf = 0,
  });

  Future<void> updateItem(
    String id, {
    required String name,
    required double alertThreshold,
    required int unitCostXaf,
  });

  /// Retire un ingrédient des listes (suppression logique) ; il est aussi
  /// retiré des fiches techniques.
  Future<void> archiveItem(String id);

  /// Entrée de marchandise. Un [unitCostXaf] donné devient le coût de
  /// référence de l'ingrédient.
  Future<void> recordPurchase(
    String stockItemId,
    double quantity, {
    int? unitCostXaf,
    String? note,
  });

  /// Perte déclarée (casse, périmé, repas du personnel...).
  Future<void> recordWaste(String stockItemId, double quantity, {String? note});

  /// Articles de la carte et leur fiche technique.
  Stream<List<MenuRecipe>> watchRecipes();

  /// Fixe la quantité d'un ingrédient dans une fiche technique (ajout ou
  /// modification).
  Future<void> setRecipeIngredient({
    required String menuItemId,
    required String stockItemId,
    required double quantity,
  });

  Future<void> removeRecipeIngredient(String recipeLineId);

  /// Enregistre un inventaire : [counted] associe un ingrédient à la
  /// quantité réellement comptée. Chaque écart devient un mouvement
  /// `inventory`, et le stock théorique est figé dans le rapport.
  Future<String> recordCount(Map<String, double> counted, {String? note});

  Stream<List<InventoryCountSummary>> watchCounts();

  Future<InventoryReport> report(String countId);
}
