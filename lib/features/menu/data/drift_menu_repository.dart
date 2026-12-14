import 'package:drift/drift.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/database/outbox_recorder.dart';
import 'package:gestia/core/database/tables/system_tables.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/audit/data/audit_log.dart';
import 'package:gestia/features/audit/domain/audit_action.dart';
import 'package:gestia/features/menu/data/menu_choices_reader.dart';
import 'package:gestia/features/menu/domain/menu.dart';
import 'package:gestia/features/menu/domain/menu_repository.dart';
import 'package:gestia/features/staff/data/staff_directory.dart';
import 'package:gestia/features/staff/domain/staff_authorization.dart';
import 'package:gestia/features/staff/domain/staff_role.dart';

/// Gestion de la carte sur la base SQLite locale (drift).
class DriftMenuRepository implements MenuRepository {
  DriftMenuRepository({
    required this._db,
    required this._ids,
    required this._clock,
    required this._deviceId,
  });

  final AppDatabase _db;
  final IdGenerator _ids;
  final Clock _clock;
  final String _deviceId;

  OutboxRecorder get _outbox => OutboxRecorder(_db, _clock);
  late final _choices = MenuChoicesReader(_db);
  late final _staff = StaffDirectory(
    db: _db,
    ids: _ids,
    clock: _clock,
    deviceId: _deviceId,
  );
  late final _audit = AuditLog(
    db: _db,
    ids: _ids,
    clock: _clock,
    deviceId: _deviceId,
  );

  // --- Lecture -------------------------------------------------------------

  @override
  Stream<MenuCatalog> watchCatalog() => _watch([
    _db.menuCategories,
    _db.menuItems,
    ..._choices.tables,
    _db.recipeLines,
    _db.stockItems,
    _db.stockMovements,
  ], _loadCatalog);

  Stream<T> _watch<T>(
    List<TableInfo<Table, Object?>> tables,
    Future<T> Function() load,
  ) async* {
    yield await load();
    await for (final _ in _db.tableUpdates(
      TableUpdateQuery.onAllTables(tables),
    )) {
      yield await load();
    }
  }

  Future<MenuCatalog> _loadCatalog() async {
    final categories = await _activeCategories();
    final items =
        await (_db.select(_db.menuItems)
              ..where((i) => i.deletedAt.isNull())
              ..orderBy([
                (i) => OrderingTerm.asc(i.sortOrder),
                (i) => OrderingTerm.asc(i.name),
              ]))
            .get();
    final variants = await _choices.variantsByItem();
    final groupIds = await _choices.groupIdsByItem();
    final groups = await _choices.groups();
    final recipes = await _recipes();
    final counts = <String, int>{};
    for (final i in items) {
      counts.update(i.categoryId, (n) => n + 1, ifAbsent: () => 1);
    }
    final order = {for (final (i, c) in categories.indexed) c.id: i};
    final visible = items.where((i) => order.containsKey(i.categoryId)).toList()
      ..sort((a, b) => order[a.categoryId]!.compareTo(order[b.categoryId]!));
    return MenuCatalog(
      categories: [
        for (final c in categories)
          MenuCategory(
            id: c.id,
            name: c.name,
            sortOrder: c.sortOrder,
            itemCount: counts[c.id] ?? 0,
          ),
      ],
      items: [
        for (final i in visible)
          MenuItemDetails(
            id: i.id,
            categoryId: i.categoryId,
            name: i.name,
            priceXaf: i.priceXaf,
            description: i.description,
            isAvailable: i.isAvailable,
            sendToKitchen: i.sendToKitchen,
            sortOrder: i.sortOrder,
            variants: variants[i.id] ?? const [],
            optionGroupIds: groupIds[i.id] ?? const [],
            recipeCostXaf: recipes[i.id]?.$1,
            missingIngredients: recipes[i.id]?.$2 ?? const [],
          ),
      ],
      optionGroups: groups.values.toList(),
    );
  }

  /// Coût matière et ingrédients en rupture, par article.
  Future<Map<String, (int, List<String>)>> _recipes() async {
    final stock = _db.stockMovements.delta.sum();
    final levels = {
      for (final r
          in await (_db.selectOnly(_db.stockMovements)
                ..addColumns([_db.stockMovements.stockItemId, stock])
                ..where(_db.stockMovements.deletedAt.isNull())
                ..groupBy([_db.stockMovements.stockItemId]))
              .get())
        r.read(_db.stockMovements.stockItemId)!: r.read(stock) ?? 0,
    };
    final rows =
        await (_db.select(_db.recipeLines).join([
              innerJoin(
                _db.stockItems,
                _db.stockItems.id.equalsExp(_db.recipeLines.stockItemId),
              ),
            ])..where(
              _db.recipeLines.deletedAt.isNull() &
                  _db.stockItems.deletedAt.isNull(),
            ))
            .get();
    final costs = <String, double>{};
    final missing = <String, List<String>>{};
    for (final row in rows) {
      final line = row.readTable(_db.recipeLines);
      final item = row.readTable(_db.stockItems);
      costs.update(
        line.menuItemId,
        (c) => c + line.quantity * item.unitCostXaf,
        ifAbsent: () => line.quantity * item.unitCostXaf,
      );
      final available = levels[item.id] ?? 0;
      if (available + 1e-9 < line.quantity) {
        missing.putIfAbsent(line.menuItemId, () => []).add(item.name);
      }
    }
    return {
      for (final id in costs.keys)
        id: (costs[id]!.round(), missing[id] ?? const <String>[]),
    };
  }

  Future<List<MenuCategoryRow>> _activeCategories() =>
      (_db.select(_db.menuCategories)
            ..where((c) => c.deletedAt.isNull())
            ..orderBy([
              (c) => OrderingTerm.asc(c.sortOrder),
              (c) => OrderingTerm.asc(c.name),
            ]))
          .get();

  // --- Outils d'écriture ---------------------------------------------------

  Future<StaffMemberRow> _authorize(
    String staffId, {
    Set<StaffRole> roles = StaffPermissions.menu,
    String action = 'Modifier la carte',
  }) async {
    try {
      return await _staff.require(staffId, roles, action: action);
    } on AuthorizationException catch (e) {
      throw MenuException(e.message);
    }
  }

  Future<void> _record(
    TableInfo<Table, Object?> table,
    String id,
    Map<String, Object?> payload,
  ) => _outbox.record(
    table: table.actualTableName,
    entityId: id,
    operation: SyncOperation.upsert,
    payload: payload,
  );

  // Les écritures passent par `toCompanion(false)` : une valeur nulle
  // (restauration, description vidée) remplace bien l'ancienne.

  Future<void> _putCategory(MenuCategoryRow row) async {
    await _db
        .into(_db.menuCategories)
        .insertOnConflictUpdate(row.toCompanion(false));
    await _record(_db.menuCategories, row.id, row.toJson());
  }

  Future<void> _putItem(MenuItemRow row) async {
    await _db
        .into(_db.menuItems)
        .insertOnConflictUpdate(row.toCompanion(false));
    await _record(_db.menuItems, row.id, row.toJson());
  }

  Future<void> _putVariant(MenuItemVariantRow row) async {
    await _db
        .into(_db.menuItemVariants)
        .insertOnConflictUpdate(row.toCompanion(false));
    await _record(_db.menuItemVariants, row.id, row.toJson());
  }

  Future<void> _putGroup(MenuOptionGroupRow row) async {
    await _db
        .into(_db.menuOptionGroups)
        .insertOnConflictUpdate(row.toCompanion(false));
    await _record(_db.menuOptionGroups, row.id, row.toJson());
  }

  Future<void> _putOption(MenuOptionRow row) async {
    await _db
        .into(_db.menuOptions)
        .insertOnConflictUpdate(row.toCompanion(false));
    await _record(_db.menuOptions, row.id, row.toJson());
  }

  Future<void> _putLink(MenuItemOptionGroupRow row) async {
    await _db
        .into(_db.menuItemOptionGroups)
        .insertOnConflictUpdate(row.toCompanion(false));
    await _record(_db.menuItemOptionGroups, row.id, row.toJson());
  }

  Future<MenuCategoryRow> _category(String id) async {
    final row = await (_db.select(
      _db.menuCategories,
    )..where((c) => c.id.equals(id) & c.deletedAt.isNull())).getSingleOrNull();
    if (row == null) throw const MenuException('Catégorie introuvable.');
    return row;
  }

  Future<MenuItemRow> _item(String id) async {
    final row = await (_db.select(
      _db.menuItems,
    )..where((i) => i.id.equals(id) & i.deletedAt.isNull())).getSingleOrNull();
    if (row == null) throw const MenuException('Article introuvable.');
    return row;
  }

  Future<List<MenuItemRow>> _itemsOf(String categoryId) =>
      (_db.select(_db.menuItems)
            ..where(
              (i) => i.categoryId.equals(categoryId) & i.deletedAt.isNull(),
            )
            ..orderBy([
              (i) => OrderingTerm.asc(i.sortOrder),
              (i) => OrderingTerm.asc(i.name),
            ]))
          .get();

  Future<void> _priceChanged({
    required String staffId,
    required String entityTable,
    required String entityId,
    required String label,
    required int before,
    required int after,
  }) => _audit.record(
    AuditAction.menuPriceChanged,
    entityTable: entityTable,
    entityId: entityId,
    staffId: staffId,
    amountXaf: after,
    details: {'article': label, 'ancienPrix': before, 'nouveauPrix': after},
  );

  // --- Catégories ----------------------------------------------------------

  @override
  Future<String> createCategory(String name, {required String staffId}) {
    return _db.transaction(() async {
      await _authorize(staffId);
      final row = await _newCategory(name);
      return row.id;
    });
  }

  Future<MenuCategoryRow> _newCategory(String name) async {
    final clean = MenuRules.cleanName(
      name,
      MenuLimits.categoryNameLength,
      what: 'le nom de la catégorie',
    );
    final existing = await _activeCategories();
    if (existing.any((c) => MenuRules.fold(c.name) == MenuRules.fold(clean))) {
      throw MenuException('La catégorie « $clean » existe déjà.');
    }
    final now = _clock.now();
    final last = existing.fold(-1, (m, c) => c.sortOrder > m ? c.sortOrder : m);
    final row = MenuCategoryRow(
      id: _ids.newId(),
      name: clean,
      sortOrder: last + 1,
      createdAt: now,
      updatedAt: now,
      originDeviceId: _deviceId,
    );
    await _putCategory(row);
    return row;
  }

  @override
  Future<void> renameCategory(
    String id,
    String name, {
    required String staffId,
  }) {
    return _db.transaction(() async {
      await _authorize(staffId);
      final row = await _category(id);
      final clean = MenuRules.cleanName(
        name,
        MenuLimits.categoryNameLength,
        what: 'le nom de la catégorie',
      );
      final others = await _activeCategories();
      if (others.any(
        (c) => c.id != id && MenuRules.fold(c.name) == MenuRules.fold(clean),
      )) {
        throw MenuException('La catégorie « $clean » existe déjà.');
      }
      if (row.name == clean) return;
      await _putCategory(row.copyWith(name: clean, updatedAt: _clock.now()));
    });
  }

  @override
  Future<void> moveCategory(String id, int delta, {required String staffId}) {
    return _db.transaction(() async {
      await _authorize(staffId);
      final list = await _activeCategories();
      final moved = _reorder(list, (c) => c.id, id, delta);
      if (moved == null) return;
      final now = _clock.now();
      for (final (index, c) in moved.indexed) {
        if (c.sortOrder != index) {
          await _putCategory(c.copyWith(sortOrder: index, updatedAt: now));
        }
      }
    });
  }

  /// Liste réordonnée après le déplacement, `null` si rien ne bouge.
  static List<T>? _reorder<T>(
    List<T> list,
    String Function(T) idOf,
    String id,
    int delta,
  ) {
    final from = list.indexWhere((e) => idOf(e) == id);
    if (from < 0) throw const MenuException('Élément introuvable.');
    final to = (from + delta).clamp(0, list.length - 1);
    if (to == from) return null;
    final copy = [...list];
    final element = copy.removeAt(from);
    copy.insert(to, element);
    return copy;
  }

  @override
  Future<int> archiveCategory(
    String id, {
    required String staffId,
    bool withItems = false,
  }) {
    return _db.transaction(() async {
      await _authorize(staffId);
      final row = await _category(id);
      final items = await _itemsOf(id);
      if (items.isNotEmpty && !withItems) {
        throw MenuException(
          '« ${row.name} » contient encore ${items.length} article'
          '${items.length > 1 ? 's' : ''} : déplacez-les ou retirez-les '
          'avec la catégorie.',
        );
      }
      for (final item in items) {
        await _archiveItem(item, staffId);
      }
      final now = _clock.now();
      await _putCategory(row.copyWith(updatedAt: now, deletedAt: Value(now)));
      return items.length;
    });
  }

  // --- Articles ------------------------------------------------------------

  @override
  Future<String> saveItem(MenuItemDraft draft, {required String staffId}) {
    return _db.transaction(() async {
      await _authorize(staffId);
      final d = draft.validated();
      await _category(d.categoryId);
      await _ensureUniqueName(d.categoryId, d.name, exceptId: d.id);
      final groups = await _choices.groups();
      for (final g in d.optionGroupIds) {
        if (!groups.containsKey(g)) {
          throw const MenuException('Groupe d’options introuvable.');
        }
      }
      final now = _clock.now();
      final MenuItemRow item;
      final id = d.id;
      if (id == null) {
        final siblings = await _itemsOf(d.categoryId);
        item = MenuItemRow(
          id: _ids.newId(),
          categoryId: d.categoryId,
          name: d.name,
          priceXaf: d.priceXaf,
          isAvailable: d.isAvailable,
          sendToKitchen: d.sendToKitchen,
          description: d.description,
          sortOrder:
              siblings.fold(-1, (m, i) => i.sortOrder > m ? i.sortOrder : m) +
              1,
          createdAt: now,
          updatedAt: now,
          originDeviceId: _deviceId,
        );
      } else {
        final before = await _item(id);
        final movedCategory = before.categoryId != d.categoryId;
        var sortOrder = before.sortOrder;
        if (movedCategory) {
          final siblings = await _itemsOf(d.categoryId);
          sortOrder =
              siblings.fold(-1, (m, i) => i.sortOrder > m ? i.sortOrder : m) +
              1;
        }
        item = before.copyWith(
          categoryId: d.categoryId,
          name: d.name,
          priceXaf: d.priceXaf,
          isAvailable: d.isAvailable,
          sendToKitchen: d.sendToKitchen,
          description: Value(d.description),
          sortOrder: sortOrder,
          updatedAt: now,
        );
        if (d.variants.isEmpty && before.priceXaf != d.priceXaf) {
          await _priceChanged(
            staffId: staffId,
            entityTable: _db.menuItems.actualTableName,
            entityId: id,
            label: d.name,
            before: before.priceXaf,
            after: d.priceXaf,
          );
        }
      }
      await _putItem(item);
      await _saveVariants(item, d.variants, staffId, now);
      await _saveLinks(item.id, d.optionGroupIds, now);
      return item.id;
    });
  }

  Future<void> _ensureUniqueName(
    String categoryId,
    String name, {
    String? exceptId,
  }) async {
    final siblings = await _itemsOf(categoryId);
    if (siblings.any(
      (i) => i.id != exceptId && MenuRules.fold(i.name) == MenuRules.fold(name),
    )) {
      throw MenuException('« $name » existe déjà dans cette catégorie.');
    }
  }

  Future<void> _saveVariants(
    MenuItemRow item,
    List<VariantDraft> drafts,
    String staffId,
    DateTime now,
  ) async {
    final existing = await (_db.select(
      _db.menuItemVariants,
    )..where((v) => v.menuItemId.equals(item.id) & v.deletedAt.isNull())).get();
    final byId = {for (final v in existing) v.id: v};
    final kept = <String>{};
    for (final (index, d) in drafts.indexed) {
      final before = d.id == null ? null : byId[d.id];
      if (d.id != null && before == null) {
        throw const MenuException('Variante introuvable.');
      }
      if (before == null) {
        await _putVariant(
          MenuItemVariantRow(
            id: _ids.newId(),
            menuItemId: item.id,
            name: d.name,
            priceXaf: d.priceXaf,
            isAvailable: d.isAvailable,
            sortOrder: index,
            createdAt: now,
            updatedAt: now,
            originDeviceId: _deviceId,
          ),
        );
        continue;
      }
      kept.add(before.id);
      final updated = before.copyWith(
        name: d.name,
        priceXaf: d.priceXaf,
        isAvailable: d.isAvailable,
        sortOrder: index,
        updatedAt: now,
      );
      if (before.name == d.name &&
          before.priceXaf == d.priceXaf &&
          before.isAvailable == d.isAvailable &&
          before.sortOrder == index) {
        continue;
      }
      if (before.priceXaf != d.priceXaf) {
        await _priceChanged(
          staffId: staffId,
          entityTable: _db.menuItemVariants.actualTableName,
          entityId: before.id,
          label: '${item.name} (${d.name})',
          before: before.priceXaf,
          after: d.priceXaf,
        );
      }
      await _putVariant(updated);
    }
    for (final v in existing) {
      if (!kept.contains(v.id)) {
        await _putVariant(v.copyWith(updatedAt: now, deletedAt: Value(now)));
      }
    }
  }

  static String _linkId(String itemId, String groupId) => '$itemId:$groupId';

  Future<void> _saveLinks(
    String itemId,
    List<String> groupIds,
    DateTime now,
  ) async {
    final existing = await (_db.select(
      _db.menuItemOptionGroups,
    )..where((l) => l.menuItemId.equals(itemId))).get();
    final byGroup = {for (final l in existing) l.optionGroupId: l};
    for (final (index, groupId) in groupIds.indexed) {
      final before = byGroup[groupId];
      if (before == null) {
        await _putLink(
          MenuItemOptionGroupRow(
            id: _linkId(itemId, groupId),
            menuItemId: itemId,
            optionGroupId: groupId,
            sortOrder: index,
            createdAt: now,
            updatedAt: now,
            originDeviceId: _deviceId,
          ),
        );
      } else if (before.deletedAt != null || before.sortOrder != index) {
        await _putLink(
          before.copyWith(
            sortOrder: index,
            updatedAt: now,
            deletedAt: const Value(null),
          ),
        );
      }
    }
    for (final l in existing) {
      if (l.deletedAt == null && !groupIds.contains(l.optionGroupId)) {
        await _putLink(l.copyWith(updatedAt: now, deletedAt: Value(now)));
      }
    }
  }

  @override
  Future<String> duplicateItem(String id, {required String staffId}) {
    return _db.transaction(() async {
      await _authorize(staffId);
      final source = await _item(id);
      final siblings = await _itemsOf(source.categoryId);
      final taken = {for (final s in siblings) MenuRules.fold(s.name)};
      var name = '${source.name} (copie)';
      for (var n = 2; taken.contains(MenuRules.fold(name)); n++) {
        name = '${source.name} (copie $n)';
      }
      if (name.length > MenuLimits.itemNameLength) {
        throw const MenuException('Nom trop long pour une copie.');
      }
      final now = _clock.now();
      final copy = source.copyWith(
        id: _ids.newId(),
        name: name,
        sortOrder: source.sortOrder,
        createdAt: now,
        updatedAt: now,
        originDeviceId: _deviceId,
      );
      await _putItem(copy);
      final variants = await _choices.variantsByItem(menuItemId: id);
      for (final (index, v)
          in (variants[id] ?? const <MenuVariant>[]).indexed) {
        await _putVariant(
          MenuItemVariantRow(
            id: _ids.newId(),
            menuItemId: copy.id,
            name: v.name,
            priceXaf: v.priceXaf,
            isAvailable: v.isAvailable,
            sortOrder: index,
            createdAt: now,
            updatedAt: now,
            originDeviceId: _deviceId,
          ),
        );
      }
      final groups = await _choices.groupIdsByItem(menuItemId: id);
      await _saveLinks(copy.id, groups[id] ?? const [], now);
      final recipe = await (_db.select(
        _db.recipeLines,
      )..where((l) => l.menuItemId.equals(id) & l.deletedAt.isNull())).get();
      for (final line in recipe) {
        final row = line.copyWith(
          id: _ids.newId(),
          menuItemId: copy.id,
          createdAt: now,
          updatedAt: now,
          originDeviceId: _deviceId,
        );
        await _db.into(_db.recipeLines).insert(row);
        await _record(_db.recipeLines, row.id, row.toJson());
      }
      return copy.id;
    });
  }

  @override
  Future<void> setItemAvailability(
    String id, {
    required bool available,
    required String staffId,
  }) {
    return _db.transaction(() async {
      await _authorizeAvailability(staffId);
      final item = await _item(id);
      if (item.isAvailable == available) return;
      await _putItem(
        item.copyWith(isAvailable: available, updatedAt: _clock.now()),
      );
    });
  }

  Future<void> _authorizeAvailability(String staffId) => _authorize(
    staffId,
    roles: StaffPermissions.menuAvailability,
    action: 'Signaler une rupture',
  );

  @override
  Future<void> setVariantAvailability(
    String variantId, {
    required bool available,
    required String staffId,
  }) {
    return _db.transaction(() async {
      await _authorizeAvailability(staffId);
      final row =
          await (_db.select(_db.menuItemVariants)
                ..where((v) => v.id.equals(variantId) & v.deletedAt.isNull()))
              .getSingleOrNull();
      if (row == null) throw const MenuException('Variante introuvable.');
      if (row.isAvailable == available) return;
      await _putVariant(
        row.copyWith(isAvailable: available, updatedAt: _clock.now()),
      );
    });
  }

  @override
  Future<void> setOptionAvailability(
    String optionId, {
    required bool available,
    required String staffId,
  }) {
    return _db.transaction(() async {
      await _authorizeAvailability(staffId);
      final row =
          await (_db.select(_db.menuOptions)
                ..where((o) => o.id.equals(optionId) & o.deletedAt.isNull()))
              .getSingleOrNull();
      if (row == null) throw const MenuException('Choix introuvable.');
      if (row.isAvailable == available) return;
      await _putOption(
        row.copyWith(isAvailable: available, updatedAt: _clock.now()),
      );
    });
  }

  @override
  Future<void> moveItem(String id, int delta, {required String staffId}) {
    return _db.transaction(() async {
      await _authorize(staffId);
      final item = await _item(id);
      final list = await _itemsOf(item.categoryId);
      final moved = _reorder(list, (i) => i.id, id, delta);
      if (moved == null) return;
      final now = _clock.now();
      for (final (index, i) in moved.indexed) {
        if (i.sortOrder != index) {
          await _putItem(i.copyWith(sortOrder: index, updatedAt: now));
        }
      }
    });
  }

  @override
  Future<void> archiveItem(String id, {required String staffId}) {
    return _db.transaction(() async {
      await _authorize(staffId);
      await _archiveItem(await _item(id), staffId);
    });
  }

  Future<void> _archiveItem(MenuItemRow item, String staffId) async {
    final now = _clock.now();
    await _putItem(item.copyWith(updatedAt: now, deletedAt: Value(now)));
    final variants = await (_db.select(
      _db.menuItemVariants,
    )..where((v) => v.menuItemId.equals(item.id) & v.deletedAt.isNull())).get();
    for (final v in variants) {
      await _putVariant(v.copyWith(updatedAt: now, deletedAt: Value(now)));
    }
    await _saveLinks(item.id, const [], now);
    final category = await (_db.select(
      _db.menuCategories,
    )..where((c) => c.id.equals(item.categoryId))).getSingleOrNull();
    await _audit.record(
      AuditAction.menuItemRemoved,
      entityTable: _db.menuItems.actualTableName,
      entityId: item.id,
      staffId: staffId,
      amountXaf: item.priceXaf,
      details: {
        'article': item.name,
        'categorie': category?.name,
        'prix': item.priceXaf,
      },
    );
  }

  // --- Options -------------------------------------------------------------

  @override
  Future<String> saveOptionGroup(
    OptionGroupDraft draft, {
    required String staffId,
  }) {
    return _db.transaction(() async {
      await _authorize(staffId);
      final d = draft.validated();
      final groups = await _choices.groups();
      if (groups.values.any(
        (g) => g.id != d.id && MenuRules.fold(g.name) == MenuRules.fold(d.name),
      )) {
        throw MenuException('Le groupe « ${d.name} » existe déjà.');
      }
      final now = _clock.now();
      final MenuOptionGroupRow group;
      final id = d.id;
      if (id == null) {
        group = MenuOptionGroupRow(
          id: _ids.newId(),
          name: d.name,
          minSelect: d.minSelect,
          maxSelect: d.maxSelect,
          sortOrder: groups.length,
          createdAt: now,
          updatedAt: now,
          originDeviceId: _deviceId,
        );
      } else {
        final before =
            await (_db.select(_db.menuOptionGroups)
                  ..where((g) => g.id.equals(id) & g.deletedAt.isNull()))
                .getSingleOrNull();
        if (before == null) {
          throw const MenuException('Groupe d’options introuvable.');
        }
        group = before.copyWith(
          name: d.name,
          minSelect: d.minSelect,
          maxSelect: d.maxSelect,
          updatedAt: now,
        );
      }
      await _putGroup(group);
      final existing =
          await (_db.select(_db.menuOptions)..where(
                (o) => o.optionGroupId.equals(group.id) & o.deletedAt.isNull(),
              ))
              .get();
      final byId = {for (final o in existing) o.id: o};
      final kept = <String>{};
      for (final (index, o) in d.options.indexed) {
        final before = o.id == null ? null : byId[o.id];
        if (o.id != null && before == null) {
          throw const MenuException('Choix introuvable.');
        }
        if (before == null) {
          await _putOption(
            MenuOptionRow(
              id: _ids.newId(),
              optionGroupId: group.id,
              name: o.name,
              priceDeltaXaf: o.priceDeltaXaf,
              isAvailable: o.isAvailable,
              sortOrder: index,
              createdAt: now,
              updatedAt: now,
              originDeviceId: _deviceId,
            ),
          );
          continue;
        }
        kept.add(before.id);
        if (before.priceDeltaXaf != o.priceDeltaXaf) {
          await _priceChanged(
            staffId: staffId,
            entityTable: _db.menuOptions.actualTableName,
            entityId: before.id,
            label: '${group.name} : ${o.name}',
            before: before.priceDeltaXaf,
            after: o.priceDeltaXaf,
          );
        }
        if (before.name != o.name ||
            before.priceDeltaXaf != o.priceDeltaXaf ||
            before.isAvailable != o.isAvailable ||
            before.sortOrder != index) {
          await _putOption(
            before.copyWith(
              name: o.name,
              priceDeltaXaf: o.priceDeltaXaf,
              isAvailable: o.isAvailable,
              sortOrder: index,
              updatedAt: now,
            ),
          );
        }
      }
      for (final o in existing) {
        if (!kept.contains(o.id)) {
          await _putOption(o.copyWith(updatedAt: now, deletedAt: Value(now)));
        }
      }
      return group.id;
    });
  }

  @override
  Future<void> archiveOptionGroup(String id, {required String staffId}) {
    return _db.transaction(() async {
      await _authorize(staffId);
      final group =
          await (_db.select(_db.menuOptionGroups)
                ..where((g) => g.id.equals(id) & g.deletedAt.isNull()))
              .getSingleOrNull();
      if (group == null) {
        throw const MenuException('Groupe d’options introuvable.');
      }
      final now = _clock.now();
      await _putGroup(group.copyWith(updatedAt: now, deletedAt: Value(now)));
      final options = await (_db.select(
        _db.menuOptions,
      )..where((o) => o.optionGroupId.equals(id) & o.deletedAt.isNull())).get();
      for (final o in options) {
        await _putOption(o.copyWith(updatedAt: now, deletedAt: Value(now)));
      }
      final links = await (_db.select(
        _db.menuItemOptionGroups,
      )..where((l) => l.optionGroupId.equals(id) & l.deletedAt.isNull())).get();
      for (final l in links) {
        await _putLink(l.copyWith(updatedAt: now, deletedAt: Value(now)));
      }
    });
  }

  // --- Import --------------------------------------------------------------

  @override
  Future<MenuImportResult> importMenu(String text, {required String staffId}) {
    final (rows, errors) = MenuImportParser.parse(text);
    if (rows.isEmpty && errors.isEmpty) {
      throw const MenuException('Collez au moins une ligne à importer.');
    }
    return _db.transaction(() async {
      await _authorize(staffId);
      final categories = {
        for (final c in await _activeCategories()) MenuRules.fold(c.name): c,
      };
      var created = 0;
      var updated = 0;
      var unchanged = 0;
      var newCategories = 0;
      final now = _clock.now();
      final seen = <String>{};
      final skipped = [...errors];
      for (final r in rows) {
        final key = MenuRules.fold(r.category);
        var category = categories[key];
        if (category == null) {
          category = await _newCategory(r.category);
          categories[key] = category;
          newCategories++;
        }
        final itemKey = '$key|${MenuRules.fold(r.name)}';
        if (!seen.add(itemKey)) {
          skipped.add(MenuImportError(r.line, '« ${r.name} » en double.'));
          continue;
        }
        final siblings = await _itemsOf(category.id);
        final existing = siblings
            .where((i) => MenuRules.fold(i.name) == MenuRules.fold(r.name))
            .firstOrNull;
        if (existing == null) {
          await _putItem(
            MenuItemRow(
              id: _ids.newId(),
              categoryId: category.id,
              name: r.name,
              priceXaf: r.priceXaf,
              isAvailable: true,
              sendToKitchen: r.sendToKitchen ?? true,
              description: r.description,
              sortOrder:
                  siblings.fold(
                    -1,
                    (m, i) => i.sortOrder > m ? i.sortOrder : m,
                  ) +
                  1,
              createdAt: now,
              updatedAt: now,
              originDeviceId: _deviceId,
            ),
          );
          created++;
          continue;
        }
        final hasVariants =
            (await _choices.variantsByItem(
              menuItemId: existing.id,
            ))[existing.id]?.isNotEmpty ??
            false;
        if (hasVariants && existing.priceXaf != r.priceXaf) {
          skipped.add(
            MenuImportError(
              r.line,
              '« ${r.name} » a des variantes : modifiez ses prix dans sa fiche.',
            ),
          );
          continue;
        }
        final next = existing.copyWith(
          priceXaf: r.priceXaf,
          sendToKitchen: r.sendToKitchen ?? existing.sendToKitchen,
          description: Value(r.description ?? existing.description),
        );
        if (next == existing) {
          unchanged++;
          continue;
        }
        if (existing.priceXaf != r.priceXaf) {
          await _priceChanged(
            staffId: staffId,
            entityTable: _db.menuItems.actualTableName,
            entityId: existing.id,
            label: existing.name,
            before: existing.priceXaf,
            after: r.priceXaf,
          );
        }
        await _putItem(next.copyWith(updatedAt: now));
        updated++;
      }
      skipped.sort((a, b) => a.line.compareTo(b.line));
      return MenuImportResult(
        created: created,
        updated: updated,
        unchanged: unchanged,
        categoriesCreated: newCategories,
        errors: skipped,
      );
    });
  }
}
