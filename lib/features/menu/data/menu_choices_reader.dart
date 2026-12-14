import 'package:drift/drift.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/features/menu/domain/menu.dart';

/// Lecture des variantes et des groupes d'options de la carte, partagée
/// entre l'écran de gestion et la caisse. Seuls les éléments non retirés
/// sont lus ; leur disponibilité est conservée.
class MenuChoicesReader {
  const MenuChoicesReader(this._db);

  final AppDatabase _db;

  /// Tables dont dépend la lecture (pour les flux en direct).
  List<TableInfo<Table, Object?>> get tables => [
    _db.menuItemVariants,
    _db.menuOptionGroups,
    _db.menuOptions,
    _db.menuItemOptionGroups,
  ];

  /// Variantes de chaque article, dans l'ordre d'affichage.
  Future<Map<String, List<MenuVariant>>> variantsByItem({
    String? menuItemId,
  }) async {
    final rows =
        await (_db.select(_db.menuItemVariants)
              ..where(
                (v) =>
                    v.deletedAt.isNull() &
                    (menuItemId == null
                        ? const Constant(true)
                        : v.menuItemId.equals(menuItemId)),
              )
              ..orderBy([
                (v) => OrderingTerm.asc(v.sortOrder),
                (v) => OrderingTerm.asc(v.priceXaf),
              ]))
            .get();
    final result = <String, List<MenuVariant>>{};
    for (final v in rows) {
      result
          .putIfAbsent(v.menuItemId, () => [])
          .add(
            MenuVariant(
              id: v.id,
              name: v.name,
              priceXaf: v.priceXaf,
              isAvailable: v.isAvailable,
            ),
          );
    }
    return result;
  }

  /// Groupes d'options actifs et leurs choix, par identifiant, dans l'ordre
  /// d'affichage.
  Future<Map<String, MenuOptionGroup>> groups() async {
    final groups =
        await (_db.select(_db.menuOptionGroups)
              ..where((g) => g.deletedAt.isNull())
              ..orderBy([
                (g) => OrderingTerm.asc(g.sortOrder),
                (g) => OrderingTerm.asc(g.name),
              ]))
            .get();
    final options =
        await (_db.select(_db.menuOptions)
              ..where((o) => o.deletedAt.isNull())
              ..orderBy([(o) => OrderingTerm.asc(o.sortOrder)]))
            .get();
    final byGroup = <String, List<MenuOption>>{};
    for (final o in options) {
      byGroup
          .putIfAbsent(o.optionGroupId, () => [])
          .add(
            MenuOption(
              id: o.id,
              name: o.name,
              priceDeltaXaf: o.priceDeltaXaf,
              isAvailable: o.isAvailable,
            ),
          );
    }
    final links = await _activeLinks();
    final usage = <String, int>{};
    for (final l in links) {
      usage.update(l.optionGroupId, (n) => n + 1, ifAbsent: () => 1);
    }
    return {
      for (final g in groups)
        g.id: MenuOptionGroup(
          id: g.id,
          name: g.name,
          minSelect: g.minSelect,
          maxSelect: g.maxSelect,
          options: byGroup[g.id] ?? const [],
          usedBy: usage[g.id] ?? 0,
        ),
    };
  }

  /// Groupes d'options proposés par chaque article, dans l'ordre.
  Future<Map<String, List<String>>> groupIdsByItem({String? menuItemId}) async {
    final links = await _activeLinks(menuItemId: menuItemId);
    final result = <String, List<String>>{};
    for (final l in links) {
      result.putIfAbsent(l.menuItemId, () => []).add(l.optionGroupId);
    }
    return result;
  }

  /// Liens actifs vers des articles et des groupes non retirés.
  Future<List<MenuItemOptionGroupRow>> _activeLinks({String? menuItemId}) {
    final link = _db.menuItemOptionGroups;
    final query =
        _db.select(link).join([
            innerJoin(
              _db.menuItems,
              _db.menuItems.id.equalsExp(link.menuItemId),
              useColumns: false,
            ),
            innerJoin(
              _db.menuOptionGroups,
              _db.menuOptionGroups.id.equalsExp(link.optionGroupId),
              useColumns: false,
            ),
          ])
          ..where(
            link.deletedAt.isNull() &
                _db.menuItems.deletedAt.isNull() &
                _db.menuOptionGroups.deletedAt.isNull() &
                (menuItemId == null
                    ? const Constant(true)
                    : link.menuItemId.equals(menuItemId)),
          )
          ..orderBy([OrderingTerm.asc(link.sortOrder)]);
    return query.map((r) => r.readTable(link)).get();
  }
}
