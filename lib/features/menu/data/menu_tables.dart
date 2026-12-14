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

  /// Description affichée sur la carte (ingrédients, allergènes) (v14).
  TextColumn get description => text().nullable().withLength(max: 300)();

  /// Ordre d'affichage dans la catégorie, puis par nom (v14).
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

/// Variante d'un article, avec son propre prix : taille, format, cuisson
/// (ex. « Demi » / « Entier »). Un article à variantes se vend toujours
/// avec l'une d'elles (v14).
@DataClassName('MenuItemVariantRow')
class MenuItemVariants extends Table with SyncColumns {
  TextColumn get menuItemId => text().references(MenuItems, #id)();
  TextColumn get name => text().withLength(min: 1, max: 60)();
  IntColumn get priceXaf => integer().check(priceXaf.isBiggerOrEqualValue(0))();
  BoolColumn get isAvailable => boolean().withDefault(const Constant(true))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

/// Groupe d'options partagé entre articles : accompagnements au choix,
/// suppléments, cuisson... [minSelect] = 0 : facultatif (v14).
@DataClassName('MenuOptionGroupRow')
class MenuOptionGroups extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 80)();
  IntColumn get minSelect => integer()
      .check(minSelect.isBiggerOrEqualValue(0))
      .withDefault(const Constant(0))();
  IntColumn get maxSelect => integer()
      .check(maxSelect.isBiggerOrEqualValue(1))
      .withDefault(const Constant(1))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

/// Choix d'un groupe d'options, avec son supplément éventuel (v14).
@DataClassName('MenuOptionRow')
class MenuOptions extends Table with SyncColumns {
  TextColumn get optionGroupId => text().references(MenuOptionGroups, #id)();
  TextColumn get name => text().withLength(min: 1, max: 60)();
  IntColumn get priceDeltaXaf => integer()
      .check(priceDeltaXaf.isBiggerOrEqualValue(0))
      .withDefault(const Constant(0))();
  BoolColumn get isAvailable => boolean().withDefault(const Constant(true))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

/// Groupes d'options proposés pour un article. Identifiant dérivé
/// (`<article>:<groupe>`) : un lien retiré puis remis reprend la même
/// ligne, sans doublon entre appareils (v14).
@DataClassName('MenuItemOptionGroupRow')
class MenuItemOptionGroups extends Table with SyncColumns {
  TextColumn get menuItemId => text().references(MenuItems, #id)();
  TextColumn get optionGroupId => text().references(MenuOptionGroups, #id)();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

@DataClassName('DiningTableRow')
class DiningTables extends Table with SyncColumns {
  TextColumn get label => text().withLength(min: 1, max: 40)();
  IntColumn get seats => integer().withDefault(const Constant(4))();
}
