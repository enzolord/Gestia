import 'package:drift/drift.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/database/outbox_recorder.dart';
import 'package:gestia/core/database/tables/system_tables.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/inventory/domain/inventory.dart';
import 'package:gestia/features/inventory/domain/stock_enums.dart';

/// Entrées, ventes et pertes d'un ingrédient sur une période.
class StockFlow {
  double purchased = 0;
  double sold = 0;
  double wasted = 0;
}

/// Journal des mouvements de stock, partagé par les stocks et la caisse.
///
/// Les mouvements sont en ajout seul et chacun est inscrit au journal de
/// synchronisation. Les méthodes d'écriture s'appellent dans une
/// transaction drift.
class StockLedger {
  StockLedger({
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

  Future<StockMovementRow> addMovement({
    required String stockItemId,
    required double delta,
    required StockMovementReason reason,
    String? orderId,
    String? inventoryCountId,
    String? note,
  }) async {
    final now = _clock.now();
    final row = await _db
        .into(_db.stockMovements)
        .insertReturning(
          StockMovementsCompanion.insert(
            id: _ids.newId(),
            stockItemId: stockItemId,
            delta: roundQuantity(delta),
            reason: reason,
            orderId: Value(orderId),
            inventoryCountId: Value(inventoryCountId),
            note: Value(note),
            createdAt: now,
            updatedAt: now,
            originDeviceId: _deviceId,
          ),
        );
    await _outbox.record(
      table: _db.stockMovements.actualTableName,
      entityId: row.id,
      operation: SyncOperation.upsert,
      payload: row.toJson(),
    );
    return row;
  }

  /// Quantité en stock de chaque ingrédient (somme des mouvements).
  Future<Map<String, double>> levels() async {
    final sum = _db.stockMovements.delta.sum();
    final rows =
        await (_db.selectOnly(_db.stockMovements)
              ..addColumns([_db.stockMovements.stockItemId, sum])
              ..where(_db.stockMovements.deletedAt.isNull())
              ..groupBy([_db.stockMovements.stockItemId]))
            .get();
    return {
      for (final r in rows)
        r.read(_db.stockMovements.stockItemId)!: r.read(sum) ?? 0,
    };
  }

  /// Entrées, ventes et pertes par ingrédient, mouvements datés dans
  /// ]from, to] (`from` nul : depuis le début).
  Future<Map<String, StockFlow>> flowsBetween({
    required DateTime? from,
    required DateTime to,
  }) async {
    final query = _db.select(_db.stockMovements)
      ..where(
        (m) =>
            m.deletedAt.isNull() &
            m.createdAt.isSmallerOrEqualValue(to) &
            (from == null
                ? const Constant(true)
                : m.createdAt.isBiggerThanValue(from)),
      );
    final flows = <String, StockFlow>{};
    for (final m in await query.get()) {
      final flow = flows.putIfAbsent(m.stockItemId, StockFlow.new);
      switch (m.reason) {
        case StockMovementReason.purchase:
          flow.purchased += m.delta;
        case StockMovementReason.sale || StockMovementReason.returned:
          // Un retour (avoir) annule une partie de la consommation vendue.
          flow.sold -= m.delta;
        case StockMovementReason.waste:
          flow.wasted -= m.delta;
        case StockMovementReason.adjustment || StockMovementReason.inventory:
          break;
      }
    }
    return flows;
  }

  /// Déduit du stock la consommation théorique d'un ticket encaissé :
  /// fiche technique × quantité vendue, un mouvement `sale` par
  /// ingrédient. Sans effet si le ticket a déjà été déduit ou si aucun
  /// article vendu n'a de fiche technique.
  Future<void> consumeOrder(String orderId) async {
    final already =
        await (_db.select(_db.stockMovements)
              ..where(
                (m) =>
                    m.orderId.equals(orderId) &
                    m.reason.equals(StockMovementReason.sale.name),
              )
              ..limit(1))
            .getSingleOrNull();
    if (already != null) return;
    final rows =
        await (_db.select(_db.orderLines).join([
              innerJoin(
                _db.recipeLines,
                _db.recipeLines.menuItemId.equalsExp(_db.orderLines.menuItemId),
              ),
              innerJoin(
                _db.stockItems,
                _db.stockItems.id.equalsExp(_db.recipeLines.stockItemId),
              ),
            ])..where(
              _db.orderLines.orderId.equals(orderId) &
                  _db.orderLines.deletedAt.isNull() &
                  _db.recipeLines.deletedAt.isNull() &
                  _db.stockItems.deletedAt.isNull(),
            ))
            .get();
    final consumption = <String, double>{};
    for (final row in rows) {
      final line = row.readTable(_db.orderLines);
      final recipe = row.readTable(_db.recipeLines);
      consumption.update(
        recipe.stockItemId,
        (q) => q + recipe.quantity * line.quantity,
        ifAbsent: () => recipe.quantity * line.quantity,
      );
    }
    for (final MapEntry(key: itemId, value: quantity) in consumption.entries) {
      if (roundQuantity(quantity) == 0) continue;
      await addMovement(
        stockItemId: itemId,
        delta: -quantity,
        reason: StockMovementReason.sale,
        orderId: orderId,
      );
    }
  }
}
