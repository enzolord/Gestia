// Les contraintes CHECK de drift référencent la colonne elle-même.
// ignore_for_file: recursive_getters

import 'package:drift/drift.dart';
import 'package:gestia/core/database/tables/sync_columns.dart';

@DataClassName('MenuCategoryRow')
class MenuCategories extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 80)();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

/// Article de la carte. Les prix sont des entiers en francs CFA (XAF n'a
/// pas de sous-unité) : aucun arrondi flottant possible.
@DataClassName('MenuItemRow')
class MenuItems extends Table with SyncColumns {
  TextColumn get categoryId => text().references(MenuCategories, #id)();
  TextColumn get name => text().withLength(min: 1, max: 120)();
  IntColumn get priceXaf => integer().check(priceXaf.isBiggerOrEqualValue(0))();
  BoolColumn get isAvailable => boolean().withDefault(const Constant(true))();
  BoolColumn get sendToKitchen => boolean().withDefault(const Constant(true))();
}

@DataClassName('DiningTableRow')
class DiningTables extends Table with SyncColumns {
  TextColumn get label => text().withLength(min: 1, max: 40)();
  IntColumn get seats => integer().withDefault(const Constant(4))();
}
