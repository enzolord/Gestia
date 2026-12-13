// Les contraintes CHECK de drift référencent la colonne elle-même.
// ignore_for_file: recursive_getters

import 'package:drift/drift.dart';
import 'package:gestia/core/database/tables/sync_columns.dart';
import 'package:gestia/features/inventory/domain/stock_enums.dart';
import 'package:gestia/features/menu/data/menu_tables.dart';
import 'package:gestia/features/pos/data/order_tables.dart';

/// Ingrédient ou produit stocké.
@DataClassName('StockItemRow')
class StockItems extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 120)();
  TextColumn get unit => textEnum<StockUnit>()();
  RealColumn get alertThreshold => real().withDefault(const Constant(0))();

  /// Coût d'une unité (dernier prix d'achat), en XAF (v5).
  IntColumn get unitCostXaf => integer()
      .check(unitCostXaf.isBiggerOrEqualValue(0))
      .withDefault(const Constant(0))();
}

/// Mouvements de stock. La quantité en stock est la somme des mouvements :
/// pas de compteur partagé, donc pas de conflit de synchro.
@DataClassName('StockMovementRow')
class StockMovements extends Table with SyncColumns {
  TextColumn get stockItemId => text().references(StockItems, #id)();
  RealColumn get delta => real()();
  TextColumn get reason => textEnum<StockMovementReason>()();
  TextColumn get orderId => text().nullable().references(Orders, #id)();

  /// Inventaire à l'origine de l'écart (motif `inventory`, v5).
  TextColumn get inventoryCountId =>
      text().nullable().references(InventoryCounts, #id)();

  /// Précision libre (ex. « périmé », fournisseur) (v5).
  TextColumn get note => text().nullable().withLength(max: 200)();
}

/// Fiche technique : quantité d'ingrédient consommée par article vendu.
@DataClassName('RecipeLineRow')
class RecipeLines extends Table with SyncColumns {
  TextColumn get menuItemId => text().references(MenuItems, #id)();
  TextColumn get stockItemId => text().references(StockItems, #id)();
  RealColumn get quantity => real().check(quantity.isBiggerThanValue(0))();
}

/// Inventaire physique (comptage du stock réel) (v5).
@DataClassName('InventoryCountRow')
class InventoryCounts extends Table with SyncColumns {
  TextColumn get note => text().nullable().withLength(max: 200)();
}

/// Ligne d'inventaire : stock théorique au moment du comptage et stock
/// compté. Figée à l'enregistrement (v5).
@DataClassName('InventoryCountLineRow')
class InventoryCountLines extends Table with SyncColumns {
  TextColumn get inventoryCountId => text().references(InventoryCounts, #id)();
  TextColumn get stockItemId => text().references(StockItems, #id)();
  RealColumn get expectedQuantity => real()();
  RealColumn get countedQuantity =>
      real().check(countedQuantity.isBiggerOrEqualValue(0))();
  IntColumn get unitCostXaf => integer().withDefault(const Constant(0))();
}
