import 'package:drift/drift.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/database/outbox_recorder.dart';
import 'package:gestia/core/database/tables/system_tables.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/kitchen/domain/kitchen_status.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:gestia/features/pos/domain/order_totals.dart';
import 'package:gestia/features/pos/domain/pos_order.dart';
import 'package:gestia/features/pos/domain/pos_repository.dart';
import 'package:gestia/features/staff/domain/staff_role.dart';

/// Caisse sur la base SQLite locale (drift).
class DriftPosRepository implements PosRepository {
  DriftPosRepository({
    required this._db,
    required this._ids,
    required this._clock,
    required this._deviceId,
  });

  /// Réglages locaux de la numérotation des tickets.
  static const ticketPrefixKey = 'pos_ticket_prefix';
  static const ticketSequenceKey = 'pos_ticket_sequence';
  static const defaultTicketPrefix = 'C1';

  final AppDatabase _db;
  final IdGenerator _ids;
  final Clock _clock;
  final String _deviceId;

  OutboxRecorder get _outbox => OutboxRecorder(_db, _clock);

  // --- Lecture -------------------------------------------------------------

  @override
  Stream<PosMenu> watchMenu() =>
      _watch([_db.menuCategories, _db.menuItems], _loadMenu);

  Future<PosMenu> _loadMenu() async {
    final categories =
        await (_db.select(_db.menuCategories)
              ..where((c) => c.deletedAt.isNull())
              ..orderBy([
                (c) => OrderingTerm.asc(c.sortOrder),
                (c) => OrderingTerm.asc(c.name),
              ]))
            .get();
    final items =
        await (_db.select(_db.menuItems)
              ..where((i) => i.deletedAt.isNull() & i.isAvailable)
              ..orderBy([(i) => OrderingTerm.asc(i.name)]))
            .get();
    final order = {for (final (i, c) in categories.indexed) c.id: i};
    final visible = items.where((i) => order.containsKey(i.categoryId)).toList()
      ..sort((a, b) => order[a.categoryId]!.compareTo(order[b.categoryId]!));
    return PosMenu(
      sections: [
        for (final c in categories) MenuSection(id: c.id, name: c.name),
      ],
      items: [
        for (final i in visible)
          MenuEntry(
            id: i.id,
            categoryId: i.categoryId,
            name: i.name,
            priceXaf: i.priceXaf,
            sendToKitchen: i.sendToKitchen,
          ),
      ],
    );
  }

  @override
  Future<List<PosTable>> tables() async {
    final rows =
        await (_db.select(_db.diningTables)
              ..where((t) => t.deletedAt.isNull())
              ..orderBy([(t) => OrderingTerm.asc(t.label)]))
            .get();
    return [for (final t in rows) PosTable(id: t.id, label: t.label)];
  }

  @override
  Stream<PosOrder?> watchOrder(String orderId) =>
      _watch(_orderTables, () => _loadOrder(orderId));

  @override
  Stream<List<PosOrder>> watchActiveOrders() => _watch(_orderTables, () async {
    final rows =
        await (_db.select(_db.orders)
              ..where(
                (o) =>
                    o.deletedAt.isNull() &
                    o.status.isIn([
                      OrderStatus.open.name,
                      OrderStatus.sentToKitchen.name,
                    ]),
              )
              ..orderBy([(o) => OrderingTerm.asc(o.createdAt)]))
            .get();
    return [for (final r in rows) await _toDomain(r)];
  });

  List<TableInfo<Table, Object?>> get _orderTables => [
    _db.orders,
    _db.orderLines,
    _db.payments,
    _db.diningTables,
  ];

  /// Émet une première valeur, puis à chaque écriture dans [tables].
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

  Future<PosOrder?> _loadOrder(String orderId) async {
    final row = await _findOrder(orderId);
    return row == null ? null : await _toDomain(row);
  }

  Future<OrderRow?> _findOrder(String orderId) =>
      (_db.select(_db.orders)
            ..where((o) => o.id.equals(orderId) & o.deletedAt.isNull()))
          .getSingleOrNull();

  Future<List<OrderLineRow>> _lines(String orderId) =>
      (_db.select(_db.orderLines)
            ..where((l) => l.orderId.equals(orderId) & l.deletedAt.isNull())
            ..orderBy([(l) => OrderingTerm.asc(l.createdAt)]))
          .get();

  Future<PosOrder> _toDomain(OrderRow row) async {
    final lines = await _lines(row.id);
    final table = row.tableId == null
        ? null
        : await (_db.select(
            _db.diningTables,
          )..where((t) => t.id.equals(row.tableId!))).getSingleOrNull();
    final paid = _db.payments.amountXaf.sum();
    final paidXaf =
        await (_db.selectOnly(_db.payments)
              ..addColumns([paid])
              ..where(
                _db.payments.orderId.equals(row.id) &
                    _db.payments.deletedAt.isNull(),
              ))
            .map((r) => r.read(paid) ?? 0)
            .getSingle();
    return PosOrder(
      id: row.id,
      ticketNumber: row.ticketNumber,
      status: row.status,
      type: row.type,
      tableLabel: table?.label,
      paidXaf: paidXaf,
      lines: [
        for (final l in lines)
          PosOrderLine(
            id: l.id,
            menuItemId: l.menuItemId,
            name: l.nameSnapshot,
            unitPriceXaf: l.unitPriceXaf,
            quantity: l.quantity,
            note: l.note,
            kitchenStatus: l.kitchenStatus,
            sentToKitchenAt: l.sentToKitchenAt,
          ),
      ],
    );
  }

  // --- Écriture ------------------------------------------------------------

  @override
  Future<String> openOrder({required OrderType type, String? tableId}) {
    return _db.transaction(() async {
      final now = _clock.now();
      final staffId = await _currentStaffId(now);
      final ticketNumber = await _nextTicketNumber();
      final row = await _db
          .into(_db.orders)
          .insertReturning(
            OrdersCompanion.insert(
              id: _ids.newId(),
              ticketNumber: ticketNumber,
              status: OrderStatus.open,
              type: type,
              tableId: Value(tableId),
              staffId: staffId,
              createdAt: now,
              updatedAt: now,
              originDeviceId: _deviceId,
            ),
          );
      await _recordOrder(row);
      return row.id;
    });
  }

  @override
  Future<void> addItem(String orderId, String menuItemId) {
    return _db.transaction(() async {
      final order = await _activeOrder(orderId);
      final item =
          await (_db.select(_db.menuItems)..where(
                (i) =>
                    i.id.equals(menuItemId) &
                    i.deletedAt.isNull() &
                    i.isAvailable,
              ))
              .getSingleOrNull();
      if (item == null) {
        throw const PosException('Cet article n’est plus disponible.');
      }
      final now = _clock.now();
      // On regroupe sur une ligne brouillon existante ; une ligne déjà
      // envoyée reste intacte et l'ajout part sur une nouvelle ligne.
      final draft =
          await (_db.select(_db.orderLines)
                ..where(
                  (l) =>
                      l.orderId.equals(orderId) &
                      l.menuItemId.equals(menuItemId) &
                      l.deletedAt.isNull() &
                      l.sentToKitchenAt.isNull() &
                      l.note.isNull(),
                )
                ..limit(1))
              .getSingleOrNull();
      final OrderLineRow line;
      if (draft != null) {
        line = draft.copyWith(quantity: draft.quantity + 1, updatedAt: now);
        await _db.update(_db.orderLines).replace(line);
      } else {
        line = await _db
            .into(_db.orderLines)
            .insertReturning(
              OrderLinesCompanion.insert(
                id: _ids.newId(),
                orderId: orderId,
                menuItemId: item.id,
                nameSnapshot: item.name,
                unitPriceXaf: item.priceXaf,
                quantity: 1,
                createdAt: now,
                updatedAt: now,
                originDeviceId: _deviceId,
              ),
            );
      }
      await _recordLine(line);
      await _refreshTotal(order, now);
    });
  }

  @override
  Future<void> changeQuantity(String lineId, int delta) {
    if (delta == 0) return Future.value();
    return _db.transaction(() async {
      final line =
          await (_db.select(_db.orderLines)
                ..where((l) => l.id.equals(lineId) & l.deletedAt.isNull()))
              .getSingleOrNull();
      if (line == null) throw const PosException('Ligne introuvable.');
      final order = await _activeOrder(line.orderId);
      if (line.sentToKitchenAt != null) {
        throw const PosException(
          'Cette ligne est déjà partie en cuisine : elle ne peut plus être '
          'modifiée.',
        );
      }
      final now = _clock.now();
      final quantity = line.quantity + delta;
      final updated = quantity > 0
          ? line.copyWith(quantity: quantity, updatedAt: now)
          : line.copyWith(updatedAt: now, deletedAt: Value(now));
      await _db.update(_db.orderLines).replace(updated);
      await _recordLine(updated);
      await _refreshTotal(order, now);
    });
  }

  @override
  Future<void> sendToKitchen(String orderId) {
    return _db.transaction(() async {
      final order = await _activeOrder(orderId);
      final sent = await _sendPendingLines(order, _clock.now());
      if (sent == 0) {
        throw const PosException('Rien de nouveau à envoyer en cuisine.');
      }
    });
  }

  @override
  Future<CashReceipt> payCash(String orderId, {required int receivedXaf}) {
    return _db.transaction(() async {
      final order = await _activeOrder(orderId);
      final lines = await _lines(orderId);
      if (lines.isEmpty) throw const PosException('Le ticket est vide.');
      final total = OrderTotals.totalXaf(
        lines.map(
          (l) => PricedLine(unitPriceXaf: l.unitPriceXaf, quantity: l.quantity),
        ),
      );
      if (OrderTotals.changeDueXaf(totalXaf: total, receivedXaf: receivedXaf) <
          0) {
        throw const PosException('Montant reçu insuffisant.');
      }
      final now = _clock.now();
      await _sendPendingLines(order, now);
      if (total > 0) {
        final payment = await _db
            .into(_db.payments)
            .insertReturning(
              PaymentsCompanion.insert(
                id: _ids.newId(),
                orderId: orderId,
                method: PaymentMethod.cash,
                amountXaf: total,
                createdAt: now,
                updatedAt: now,
                originDeviceId: _deviceId,
              ),
            );
        await _outbox.record(
          table: _db.payments.actualTableName,
          entityId: payment.id,
          operation: SyncOperation.upsert,
          payload: payment.toJson(),
        );
      }
      final current = (await _findOrder(orderId))!;
      final paid = current.copyWith(
        status: OrderStatus.paid,
        totalXaf: total,
        closedAt: Value(now),
        updatedAt: now,
      );
      await _db.update(_db.orders).replace(paid);
      await _recordOrder(paid);
      return CashReceipt(
        ticketNumber: order.ticketNumber,
        totalXaf: total,
        receivedXaf: receivedXaf,
      );
    });
  }

  @override
  Future<void> cancel(String orderId) {
    return _db.transaction(() async {
      final order = await _activeOrder(orderId);
      final lines = await _lines(orderId);
      if (lines.any((l) => l.sentToKitchenAt != null)) {
        throw const PosException(
          'Des plats sont déjà partis en cuisine : l’annulation demande '
          'l’accord d’un responsable.',
        );
      }
      final now = _clock.now();
      final cancelled = order.copyWith(
        status: OrderStatus.cancelled,
        closedAt: Value(now),
        updatedAt: now,
      );
      await _db.update(_db.orders).replace(cancelled);
      await _recordOrder(cancelled);
    });
  }

  // --- Outils internes -----------------------------------------------------

  Future<OrderRow> _activeOrder(String orderId) async {
    final order = await _findOrder(orderId);
    if (order == null) throw const PosException('Ticket introuvable.');
    if (order.status == OrderStatus.paid ||
        order.status == OrderStatus.cancelled) {
      throw const PosException('Ce ticket est clos.');
    }
    return order;
  }

  /// Marque les lignes brouillon comme envoyées. Les articles qui ne passent
  /// pas en cuisine (boissons...) sont directement considérés servis.
  Future<int> _sendPendingLines(OrderRow order, DateTime now) async {
    final pending =
        await (_db.select(_db.orderLines).join([
              innerJoin(
                _db.menuItems,
                _db.menuItems.id.equalsExp(_db.orderLines.menuItemId),
              ),
            ])..where(
              _db.orderLines.orderId.equals(order.id) &
                  _db.orderLines.deletedAt.isNull() &
                  _db.orderLines.sentToKitchenAt.isNull(),
            ))
            .get();
    for (final row in pending) {
      final line = row.readTable(_db.orderLines);
      final viaKitchen = row.readTable(_db.menuItems).sendToKitchen;
      final sent = line.copyWith(
        sentToKitchenAt: Value(now),
        kitchenStatus: viaKitchen
            ? KitchenStatus.pending
            : KitchenStatus.served,
        updatedAt: now,
      );
      await _db.update(_db.orderLines).replace(sent);
      await _recordLine(sent);
    }
    if (pending.isNotEmpty && order.status == OrderStatus.open) {
      final current = (await _findOrder(order.id))!;
      final updated = current.copyWith(
        status: OrderStatus.sentToKitchen,
        updatedAt: now,
      );
      await _db.update(_db.orders).replace(updated);
      await _recordOrder(updated);
    }
    return pending.length;
  }

  Future<void> _refreshTotal(OrderRow order, DateTime now) async {
    final lines = await _lines(order.id);
    final total = OrderTotals.totalXaf(
      lines.map(
        (l) => PricedLine(unitPriceXaf: l.unitPriceXaf, quantity: l.quantity),
      ),
    );
    final current = (await _findOrder(order.id))!;
    if (current.totalXaf == total) return;
    final updated = current.copyWith(totalXaf: total, updatedAt: now);
    await _db.update(_db.orders).replace(updated);
    await _recordOrder(updated);
  }

  /// Numéro lisible, unique sur l'appareil : préfixe + compteur local.
  Future<String> _nextTicketNumber() async {
    final prefix = await _setting(ticketPrefixKey) ?? defaultTicketPrefix;
    final sequence = int.parse(await _setting(ticketSequenceKey) ?? '0') + 1;
    await _db
        .into(_db.localSettings)
        .insertOnConflictUpdate(
          LocalSettingsCompanion.insert(
            key: ticketSequenceKey,
            value: '$sequence',
          ),
        );
    return OrderTotals.ticketNumber(devicePrefix: prefix, sequence: sequence);
  }

  Future<String?> _setting(String key) async => (await (_db.select(
    _db.localSettings,
  )..where((s) => s.key.equals(key))).getSingleOrNull())?.value;

  /// Membre du personnel rattaché aux tickets.
  ///
  /// En attendant la connexion par code PIN (module Personnel), la caisse
  /// utilise le premier caissier actif, ou crée un compte « Caisse » sans
  /// PIN (`pinHash` = `!`, qui ne correspond à aucun hachage).
  Future<String> _currentStaffId(DateTime now) async {
    final existing =
        await (_db.select(_db.staffMembers)
              ..where(
                (s) =>
                    s.deletedAt.isNull() &
                    s.isActive &
                    s.role.equals(StaffRole.cashier.name),
              )
              ..orderBy([(s) => OrderingTerm.asc(s.createdAt)])
              ..limit(1))
            .getSingleOrNull();
    if (existing != null) return existing.id;
    final staff = await _db
        .into(_db.staffMembers)
        .insertReturning(
          StaffMembersCompanion.insert(
            id: _ids.newId(),
            displayName: 'Caisse',
            role: StaffRole.cashier,
            pinHash: '!',
            createdAt: now,
            updatedAt: now,
            originDeviceId: _deviceId,
          ),
        );
    await _outbox.record(
      table: _db.staffMembers.actualTableName,
      entityId: staff.id,
      operation: SyncOperation.upsert,
      payload: staff.toJson(),
    );
    return staff.id;
  }

  Future<void> _recordOrder(OrderRow row) => _outbox.record(
    table: _db.orders.actualTableName,
    entityId: row.id,
    operation: SyncOperation.upsert,
    payload: row.toJson(),
  );

  Future<void> _recordLine(OrderLineRow row) => _outbox.record(
    table: _db.orderLines.actualTableName,
    entityId: row.id,
    operation: row.deletedAt == null
        ? SyncOperation.upsert
        : SyncOperation.delete,
    payload: row.toJson(),
  );
}
