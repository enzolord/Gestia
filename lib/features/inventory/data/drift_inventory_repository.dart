import 'package:drift/drift.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/database/outbox_recorder.dart';
import 'package:gestia/core/database/tables/system_tables.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/inventory/data/stock_ledger.dart';
import 'package:gestia/features/inventory/domain/inventory.dart';
import 'package:gestia/features/inventory/domain/inventory_repository.dart';
import 'package:gestia/features/inventory/domain/stock_enums.dart';

/// Stocks sur la base SQLite locale (drift).
class DriftInventoryRepository implements InventoryRepository {
  DriftInventoryRepository({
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

  late final _ledger = StockLedger(
    db: _db,
    ids: _ids,
    clock: _clock,
    deviceId: _deviceId,
  );

  // --- Ingrédients ---------------------------------------------------------

  @override
  Stream<List<StockLevel>> watchStock() =>
      _watch([_db.stockItems, _db.stockMovements], _loadStock);

  Future<List<StockLevel>> _loadStock() async {
    final items =
        await (_db.select(_db.stockItems)
              ..where((i) => i.deletedAt.isNull())
              ..orderBy([(i) => OrderingTerm.asc(i.name)]))
            .get();
    final levels = await _ledger.levels();
    return [
      for (final i in items)
        StockLevel(
          id: i.id,
          name: i.name,
          unit: i.unit,
          quantity: roundQuantity(levels[i.id] ?? 0),
          alertThreshold: i.alertThreshold,
          unitCostXaf: i.unitCostXaf,
        ),
    ];
  }

  @override
  Future<String> createItem({
    required String name,
    required StockUnit unit,
    double alertThreshold = 0,
    int unitCostXaf = 0,
  }) {
    return _db.transaction(() async {
      final clean = _validName(name);
      _validItemNumbers(alertThreshold, unitCostXaf);
      final duplicate =
          await (_db.select(_db.stockItems)..where(
                (i) =>
                    i.deletedAt.isNull() &
                    i.name.lower().equals(clean.toLowerCase()),
              ))
              .get();
      if (duplicate.isNotEmpty) {
        throw InventoryException('« $clean » existe déjà.');
      }
      final now = _clock.now();
      final row = await _db
          .into(_db.stockItems)
          .insertReturning(
            StockItemsCompanion.insert(
              id: _ids.newId(),
              name: clean,
              unit: unit,
              alertThreshold: Value(alertThreshold),
              unitCostXaf: Value(unitCostXaf),
              createdAt: now,
              updatedAt: now,
              originDeviceId: _deviceId,
            ),
          );
      await _recordItem(row);
      return row.id;
    });
  }

  @override
  Future<void> updateItem(
    String id, {
    required String name,
    required double alertThreshold,
    required int unitCostXaf,
  }) {
    return _db.transaction(() async {
      final clean = _validName(name);
      _validItemNumbers(alertThreshold, unitCostXaf);
      final item = await _activeItem(id);
      final updated = item.copyWith(
        name: clean,
        alertThreshold: alertThreshold,
        unitCostXaf: unitCostXaf,
        updatedAt: _clock.now(),
      );
      await _db.update(_db.stockItems).replace(updated);
      await _recordItem(updated);
    });
  }

  @override
  Future<void> archiveItem(String id) => _db.transaction(() async {
    final item = await _activeItem(id);
    final now = _clock.now();
    final archived = item.copyWith(deletedAt: Value(now), updatedAt: now);
    await _db.update(_db.stockItems).replace(archived);
    await _recordItem(archived);
    final lines = await (_db.select(
      _db.recipeLines,
    )..where((l) => l.stockItemId.equals(id) & l.deletedAt.isNull())).get();
    for (final line in lines) {
      await _deleteRecipeLine(line, now);
    }
  });

  // --- Mouvements ----------------------------------------------------------

  @override
  Future<void> recordPurchase(
    String stockItemId,
    double quantity, {
    int? unitCostXaf,
    String? note,
  }) {
    return _db.transaction(() async {
      final q = _validQuantity(quantity);
      if (unitCostXaf != null && unitCostXaf < 0) {
        throw const InventoryException('Le coût ne peut pas être négatif.');
      }
      final item = await _activeItem(stockItemId);
      await _ledger.addMovement(
        stockItemId: item.id,
        delta: q,
        reason: StockMovementReason.purchase,
        note: _cleanNote(note),
      );
      if (unitCostXaf != null && unitCostXaf != item.unitCostXaf) {
        final updated = item.copyWith(
          unitCostXaf: unitCostXaf,
          updatedAt: _clock.now(),
        );
        await _db.update(_db.stockItems).replace(updated);
        await _recordItem(updated);
      }
    });
  }

  @override
  Future<void> recordWaste(
    String stockItemId,
    double quantity, {
    String? note,
  }) {
    return _db.transaction(() async {
      final q = _validQuantity(quantity);
      final item = await _activeItem(stockItemId);
      await _ledger.addMovement(
        stockItemId: item.id,
        delta: -q,
        reason: StockMovementReason.waste,
        note: _cleanNote(note),
      );
    });
  }

  // --- Fiches techniques ---------------------------------------------------

  @override
  Stream<List<MenuRecipe>> watchRecipes() =>
      _watch([_db.menuItems, _db.recipeLines, _db.stockItems], _loadRecipes);

  Future<List<MenuRecipe>> _loadRecipes() async {
    final items =
        await (_db.select(_db.menuItems)
              ..where((i) => i.deletedAt.isNull())
              ..orderBy([(i) => OrderingTerm.asc(i.name)]))
            .get();
    final rows =
        await (_db.select(_db.recipeLines).join([
                innerJoin(
                  _db.stockItems,
                  _db.stockItems.id.equalsExp(_db.recipeLines.stockItemId),
                ),
              ])
              ..where(
                _db.recipeLines.deletedAt.isNull() &
                    _db.stockItems.deletedAt.isNull(),
              )
              ..orderBy([OrderingTerm.asc(_db.stockItems.name)]))
            .get();
    final byItem = <String, List<RecipeIngredient>>{};
    for (final row in rows) {
      final line = row.readTable(_db.recipeLines);
      final stock = row.readTable(_db.stockItems);
      byItem
          .putIfAbsent(line.menuItemId, () => [])
          .add(
            RecipeIngredient(
              id: line.id,
              stockItemId: stock.id,
              name: stock.name,
              unit: stock.unit,
              quantity: line.quantity,
              unitCostXaf: stock.unitCostXaf,
            ),
          );
    }
    return [
      for (final i in items)
        MenuRecipe(
          menuItemId: i.id,
          name: i.name,
          priceXaf: i.priceXaf,
          ingredients: byItem[i.id] ?? const [],
        ),
    ];
  }

  @override
  Future<void> setRecipeIngredient({
    required String menuItemId,
    required String stockItemId,
    required double quantity,
  }) {
    return _db.transaction(() async {
      final q = _validQuantity(quantity);
      final menuItem =
          await (_db.select(_db.menuItems)
                ..where((i) => i.id.equals(menuItemId) & i.deletedAt.isNull()))
              .getSingleOrNull();
      if (menuItem == null) {
        throw const InventoryException('Article de la carte introuvable.');
      }
      await _activeItem(stockItemId);
      final now = _clock.now();
      final existing =
          await (_db.select(_db.recipeLines)..where(
                (l) =>
                    l.menuItemId.equals(menuItemId) &
                    l.stockItemId.equals(stockItemId) &
                    l.deletedAt.isNull(),
              ))
              .get();
      final RecipeLineRow line;
      if (existing.isEmpty) {
        line = await _db
            .into(_db.recipeLines)
            .insertReturning(
              RecipeLinesCompanion.insert(
                id: _ids.newId(),
                menuItemId: menuItemId,
                stockItemId: stockItemId,
                quantity: q,
                createdAt: now,
                updatedAt: now,
                originDeviceId: _deviceId,
              ),
            );
      } else {
        line = existing.first.copyWith(quantity: q, updatedAt: now);
        await _db.update(_db.recipeLines).replace(line);
        // Doublons venus de deux appareils : on n'en garde qu'un.
        for (final extra in existing.skip(1)) {
          await _deleteRecipeLine(extra, now);
        }
      }
      await _recordRecipeLine(line);
    });
  }

  @override
  Future<void> removeRecipeIngredient(String recipeLineId) =>
      _db.transaction(() async {
        final line =
            await (_db.select(_db.recipeLines)..where(
                  (l) => l.id.equals(recipeLineId) & l.deletedAt.isNull(),
                ))
                .getSingleOrNull();
        if (line == null) return;
        await _deleteRecipeLine(line, _clock.now());
      });

  // --- Inventaires ---------------------------------------------------------

  @override
  Future<String> recordCount(Map<String, double> counted, {String? note}) {
    return _db.transaction(() async {
      if (counted.isEmpty) {
        throw const InventoryException('Saisissez au moins une quantité.');
      }
      if (counted.values.any((q) => q < 0 || !q.isFinite)) {
        throw const InventoryException(
          'Une quantité comptée ne peut pas être négative.',
        );
      }
      final now = _clock.now();
      final count = await _db
          .into(_db.inventoryCounts)
          .insertReturning(
            InventoryCountsCompanion.insert(
              id: _ids.newId(),
              note: Value(_cleanNote(note)),
              createdAt: now,
              updatedAt: now,
              originDeviceId: _deviceId,
            ),
          );
      await _outbox.record(
        table: _db.inventoryCounts.actualTableName,
        entityId: count.id,
        operation: SyncOperation.upsert,
        payload: count.toJson(),
      );
      final levels = await _ledger.levels();
      for (final MapEntry(key: itemId, value: quantity) in counted.entries) {
        final item = await _activeItem(itemId);
        final expected = roundQuantity(levels[itemId] ?? 0);
        final real = roundQuantity(quantity);
        final line = await _db
            .into(_db.inventoryCountLines)
            .insertReturning(
              InventoryCountLinesCompanion.insert(
                id: _ids.newId(),
                inventoryCountId: count.id,
                stockItemId: item.id,
                expectedQuantity: expected,
                countedQuantity: real,
                unitCostXaf: Value(item.unitCostXaf),
                createdAt: now,
                updatedAt: now,
                originDeviceId: _deviceId,
              ),
            );
        await _outbox.record(
          table: _db.inventoryCountLines.actualTableName,
          entityId: line.id,
          operation: SyncOperation.upsert,
          payload: line.toJson(),
        );
        final variance = roundQuantity(real - expected);
        if (variance != 0) {
          await _ledger.addMovement(
            stockItemId: item.id,
            delta: variance,
            reason: StockMovementReason.inventory,
            inventoryCountId: count.id,
          );
        }
      }
      return count.id;
    });
  }

  @override
  Stream<List<InventoryCountSummary>> watchCounts() =>
      _watch([_db.inventoryCounts, _db.inventoryCountLines], _loadCounts);

  Future<List<InventoryCountSummary>> _loadCounts() async {
    final counts =
        await (_db.select(_db.inventoryCounts)
              ..where((c) => c.deletedAt.isNull())
              ..orderBy([(c) => OrderingTerm.desc(c.createdAt)]))
            .get();
    final lines = await (_db.select(
      _db.inventoryCountLines,
    )..where((l) => l.deletedAt.isNull())).get();
    final byCount = <String, List<InventoryCountLineRow>>{};
    for (final l in lines) {
      byCount.putIfAbsent(l.inventoryCountId, () => []).add(l);
    }
    return [
      for (final c in counts)
        InventoryCountSummary(
          id: c.id,
          countedAt: c.createdAt,
          note: c.note,
          itemCount: byCount[c.id]?.length ?? 0,
          varianceValueXaf: (byCount[c.id] ?? const []).fold(
            0,
            (sum, l) =>
                sum +
                (roundQuantity(l.countedQuantity - l.expectedQuantity) *
                        l.unitCostXaf)
                    .round(),
          ),
        ),
    ];
  }

  @override
  Future<InventoryReport> report(String countId) async {
    final count =
        await (_db.select(_db.inventoryCounts)
              ..where((c) => c.id.equals(countId) & c.deletedAt.isNull()))
            .getSingleOrNull();
    if (count == null) {
      throw const InventoryException('Inventaire introuvable.');
    }
    final previous =
        await (_db.select(_db.inventoryCounts)
              ..where(
                (c) =>
                    c.deletedAt.isNull() &
                    c.createdAt.isSmallerThanValue(count.createdAt),
              )
              ..orderBy([(c) => OrderingTerm.desc(c.createdAt)])
              ..limit(1))
            .getSingleOrNull();
    final rows =
        await (_db.select(_db.inventoryCountLines).join([
                innerJoin(
                  _db.stockItems,
                  _db.stockItems.id.equalsExp(
                    _db.inventoryCountLines.stockItemId,
                  ),
                ),
              ])
              ..where(
                _db.inventoryCountLines.inventoryCountId.equals(countId) &
                    _db.inventoryCountLines.deletedAt.isNull(),
              )
              ..orderBy([OrderingTerm.asc(_db.stockItems.name)]))
            .get();
    final flows = await _ledger.flowsBetween(
      from: previous?.createdAt,
      to: count.createdAt,
    );
    final lines = [
      for (final row in rows)
        () {
          final line = row.readTable(_db.inventoryCountLines);
          final stock = row.readTable(_db.stockItems);
          final flow = flows[stock.id];
          return VarianceLine(
            stockItemId: stock.id,
            name: stock.name,
            unit: stock.unit,
            purchased: roundQuantity(flow?.purchased ?? 0),
            sold: roundQuantity(flow?.sold ?? 0),
            wasted: roundQuantity(flow?.wasted ?? 0),
            expected: line.expectedQuantity,
            counted: line.countedQuantity,
            unitCostXaf: line.unitCostXaf,
          );
        }(),
    ]..sort((a, b) => a.varianceValueXaf.compareTo(b.varianceValueXaf));
    return InventoryReport(
      countId: count.id,
      countedAt: count.createdAt,
      periodStart: previous?.createdAt,
      note: count.note,
      lines: lines,
    );
  }

  // --- Outils --------------------------------------------------------------

  Future<StockItemRow> _activeItem(String id) async {
    final item = await (_db.select(
      _db.stockItems,
    )..where((i) => i.id.equals(id) & i.deletedAt.isNull())).getSingleOrNull();
    if (item == null) {
      throw const InventoryException('Ingrédient introuvable.');
    }
    return item;
  }

  Future<void> _deleteRecipeLine(RecipeLineRow line, DateTime now) async {
    final deleted = line.copyWith(deletedAt: Value(now), updatedAt: now);
    await _db.update(_db.recipeLines).replace(deleted);
    await _recordRecipeLine(deleted);
  }

  Future<void> _recordItem(StockItemRow row) => _outbox.record(
    table: _db.stockItems.actualTableName,
    entityId: row.id,
    operation: SyncOperation.upsert,
    payload: row.toJson(),
  );

  Future<void> _recordRecipeLine(RecipeLineRow row) => _outbox.record(
    table: _db.recipeLines.actualTableName,
    entityId: row.id,
    operation: SyncOperation.upsert,
    payload: row.toJson(),
  );

  static String _validName(String name) {
    final clean = name.trim();
    if (clean.isEmpty) {
      throw const InventoryException('Le nom est obligatoire.');
    }
    if (clean.length > 120) {
      throw const InventoryException('Le nom est trop long.');
    }
    return clean;
  }

  static void _validItemNumbers(double alertThreshold, int unitCostXaf) {
    if (alertThreshold < 0 || !alertThreshold.isFinite) {
      throw const InventoryException(
        'Le seuil d’alerte ne peut pas être négatif.',
      );
    }
    if (unitCostXaf < 0) {
      throw const InventoryException('Le coût ne peut pas être négatif.');
    }
  }

  static double _validQuantity(double quantity) {
    final q = roundQuantity(quantity);
    if (!quantity.isFinite || q <= 0) {
      throw const InventoryException('La quantité doit être positive.');
    }
    return q;
  }

  static String? _cleanNote(String? note) {
    final clean = note?.trim();
    if (clean == null || clean.isEmpty) return null;
    return clean.length > 200 ? clean.substring(0, 200) : clean;
  }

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
}
