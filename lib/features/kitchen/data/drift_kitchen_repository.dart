import 'package:drift/drift.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/database/outbox_recorder.dart';
import 'package:gestia/core/database/tables/system_tables.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/kitchen/domain/kitchen_repository.dart';
import 'package:gestia/features/kitchen/domain/kitchen_status.dart';
import 'package:gestia/features/kitchen/domain/kitchen_ticket.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';

/// Écran cuisine sur la base SQLite locale (drift).
///
/// Les bons arrivent par la synchronisation locale : la caisse écrit les
/// lignes, la synchro les recopie ici, et le flux drift réagit à chaque
/// écriture.
class DriftKitchenRepository implements KitchenRepository {
  DriftKitchenRepository({required this._db, required this._clock});

  final AppDatabase _db;
  final Clock _clock;

  OutboxRecorder get _outbox => OutboxRecorder(_db, _clock);

  // --- Lecture -------------------------------------------------------------

  @override
  Stream<List<KitchenTicket>> watchTickets() async* {
    yield await _loadTickets();
    await for (final _ in _db.tableUpdates(
      TableUpdateQuery.onAllTables([
        _db.orders,
        _db.orderLines,
        _db.diningTables,
      ]),
    )) {
      yield await _loadTickets();
    }
  }

  Future<List<KitchenTicket>> _loadTickets() async {
    final rows =
        await (_db.select(_db.orderLines).join([
                innerJoin(
                  _db.orders,
                  _db.orders.id.equalsExp(_db.orderLines.orderId),
                ),
                leftOuterJoin(
                  _db.diningTables,
                  _db.diningTables.id.equalsExp(_db.orders.tableId),
                ),
              ])
              ..where(
                _db.orderLines.deletedAt.isNull() &
                    _db.orderLines.sentToKitchenAt.isNotNull() &
                    _db.orderLines.kitchenStatus.isNotValue(
                      KitchenStatus.served.name,
                    ) &
                    _db.orders.deletedAt.isNull() &
                    _db.orders.status.isNotValue(OrderStatus.cancelled.name),
              )
              ..orderBy([
                OrderingTerm.asc(_db.orderLines.sentToKitchenAt),
                OrderingTerm.asc(_db.orderLines.createdAt),
                OrderingTerm.asc(_db.orderLines.id),
              ]))
            .get();

    final byOrder = <String, (OrderRow, String?, List<KitchenLine>)>{};
    for (final row in rows) {
      final order = row.readTable(_db.orders);
      final line = row.readTable(_db.orderLines);
      final entry = byOrder.putIfAbsent(
        order.id,
        () => (order, row.readTableOrNull(_db.diningTables)?.label, []),
      );
      entry.$3.add(
        KitchenLine(
          id: line.id,
          name: line.nameSnapshot,
          quantity: line.quantity,
          note: line.note,
          status: line.kitchenStatus,
          sentAt: line.sentToKitchenAt!,
        ),
      );
    }
    // Les lignes étant triées par envoi, l'ordre d'insertion de la map est
    // déjà celui des bons, du plus ancien au plus récent.
    return [
      for (final (order, table, lines) in byOrder.values)
        KitchenTicket(
          orderId: order.id,
          ticketNumber: order.ticketNumber,
          type: order.type,
          tableLabel: table,
          lines: lines,
        ),
    ];
  }

  // --- Écriture ------------------------------------------------------------

  @override
  Future<void> advanceLine(String lineId) => _db.transaction(() async {
    final line = await _onBoardLine(lineId);
    await _setStatus(line, line.kitchenStatus.next!);
  });

  @override
  Future<void> revertLine(String lineId) => _db.transaction(() async {
    final line = await _onBoardLine(lineId);
    final previous = line.kitchenStatus.previous;
    if (previous == null) {
      throw const KitchenException('Ce plat n’a pas encore été commencé.');
    }
    await _setStatus(line, previous);
  });

  @override
  Future<void> advanceTicket(String orderId) => _db.transaction(() async {
    await _checkOrder(orderId);
    final lines =
        await (_db.select(_db.orderLines)..where(
              (l) =>
                  l.orderId.equals(orderId) &
                  l.deletedAt.isNull() &
                  l.sentToKitchenAt.isNotNull() &
                  l.kitchenStatus.isNotValue(KitchenStatus.served.name),
            ))
            .get();
    if (lines.isEmpty) {
      throw const KitchenException('Plus rien à préparer sur ce bon.');
    }
    final lowest = lines
        .map((l) => l.kitchenStatus)
        .reduce((a, b) => a.index <= b.index ? a : b);
    for (final line in lines.where((l) => l.kitchenStatus == lowest)) {
      await _setStatus(line, lowest.next!);
    }
  });

  // --- Outils internes -----------------------------------------------------

  /// Ligne envoyée, pas encore servie, d'un ticket non annulé.
  Future<OrderLineRow> _onBoardLine(String lineId) async {
    final line =
        await (_db.select(_db.orderLines)
              ..where((l) => l.id.equals(lineId) & l.deletedAt.isNull()))
            .getSingleOrNull();
    if (line == null) throw const KitchenException('Plat introuvable.');
    if (line.sentToKitchenAt == null) {
      throw const KitchenException('Ce plat n’a pas été envoyé en cuisine.');
    }
    if (!line.kitchenStatus.isOnBoard) {
      throw const KitchenException('Ce plat a déjà été servi.');
    }
    await _checkOrder(line.orderId);
    return line;
  }

  Future<void> _checkOrder(String orderId) async {
    final order =
        await (_db.select(_db.orders)
              ..where((o) => o.id.equals(orderId) & o.deletedAt.isNull()))
            .getSingleOrNull();
    if (order == null) throw const KitchenException('Ticket introuvable.');
    if (order.status == OrderStatus.cancelled) {
      throw const KitchenException('Ce ticket a été annulé.');
    }
  }

  /// Seul l'avancement change : c'est la seule modification que la caisse
  /// serveur accepte sur une ligne partie en cuisine.
  Future<void> _setStatus(OrderLineRow line, KitchenStatus status) async {
    final updated = line.copyWith(
      kitchenStatus: status,
      updatedAt: _clock.now(),
    );
    await _db.update(_db.orderLines).replace(updated);
    await _outbox.record(
      table: _db.orderLines.actualTableName,
      entityId: updated.id,
      operation: SyncOperation.upsert,
      payload: updated.toJson(),
    );
  }
}
