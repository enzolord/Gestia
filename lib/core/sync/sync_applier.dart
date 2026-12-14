import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/database/outbox_recorder.dart';
import 'package:gestia/core/database/tables/system_tables.dart';
import 'package:gestia/core/sync/sync_message.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/hotel/domain/hotel_enums.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';

/// Table synchronisée : lecture et écriture génériques à partir du JSON
/// produit par drift (`toJson`).
class SyncTable<D extends DataClass> {
  SyncTable(this.table, this._fromJson);

  final TableInfo<Table, D> table;
  final D Function(Map<String, dynamic> json, {ValueSerializer? serializer})
  _fromJson;

  /// Ligne lue depuis le JSON reçu. Les dates reviennent en UTC, comme
  /// celles écrites sur place : stockées en texte ISO-8601, elles restent
  /// ainsi comparables (`day = ?`, plages de dates) quel que soit le
  /// fuseau de l'appareil.
  D fromJson(Map<String, dynamic> json) =>
      _fromJson(json, serializer: const UtcValueSerializer());

  String get name => table.actualTableName;

  GeneratedColumn<String> get _id =>
      table.$columns.firstWhere((c) => c.name == 'id')
          as GeneratedColumn<String>;

  Future<Map<String, Object?>?> findJson(AppDatabase db, String id) async {
    final row = await (db.select(
      table,
    )..where((_) => _id.equals(id))).getSingleOrNull();
    return row?.toJson();
  }

  /// Écrit toutes les colonnes, valeurs nulles comprises : une ligne
  /// restaurée (`deletedAt` remis à nul) ou un champ vidé se propage aussi.
  /// (Une ligne de données drift omet ses colonnes nulles à l'upsert.)
  Future<void> write(AppDatabase db, D row) {
    // Chaque ligne générée par drift expose `toCompanion` ; son type exact
    // n'est connu qu'à l'exécution (la liste des tables est hétérogène).
    final companion = (row as dynamic).toCompanion(false) as Insertable<D>;
    return db.into(table).insertOnConflictUpdate(companion);
  }
}

/// Sérialiseur par défaut de drift, mais qui rend les dates en UTC (le
/// défaut les rend à l'heure locale de l'appareil).
class UtcValueSerializer extends ValueSerializer {
  const UtcValueSerializer();

  static const _defaults = ValueSerializer.defaults();

  @override
  T fromJson<T>(dynamic json) {
    final value = _defaults.fromJson<T>(json);
    return value is DateTime ? value.toUtc() as T : value;
  }

  @override
  dynamic toJson<T>(T value) => _defaults.toJson<T>(value);
}

/// Tables échangées sur le réseau local. Les réglages propres à l'appareil
/// et les journaux de synchro n'en font jamais partie.
Map<String, SyncTable> syncTables(AppDatabase db) => {
  for (final t in <SyncTable>[
    SyncTable(db.devices, Device.fromJson),
    SyncTable(db.staffMembers, StaffMemberRow.fromJson),
    SyncTable(db.menuCategories, MenuCategoryRow.fromJson),
    SyncTable(db.menuItems, MenuItemRow.fromJson),
    SyncTable(db.menuItemVariants, MenuItemVariantRow.fromJson),
    SyncTable(db.menuOptionGroups, MenuOptionGroupRow.fromJson),
    SyncTable(db.menuOptions, MenuOptionRow.fromJson),
    SyncTable(db.menuItemOptionGroups, MenuItemOptionGroupRow.fromJson),
    SyncTable(db.diningTables, DiningTableRow.fromJson),
    SyncTable(db.customers, CustomerRow.fromJson),
    SyncTable(db.orders, OrderRow.fromJson),
    SyncTable(db.orderLines, OrderLineRow.fromJson),
    SyncTable(db.payments, PaymentRow.fromJson),
    SyncTable(db.stockItems, StockItemRow.fromJson),
    SyncTable(db.stockMovements, StockMovementRow.fromJson),
    SyncTable(db.recipeLines, RecipeLineRow.fromJson),
    SyncTable(db.mobileMoneyTransactions, MobileMoneyTransactionRow.fromJson),
    SyncTable(db.inventoryCounts, InventoryCountRow.fromJson),
    SyncTable(db.inventoryCountLines, InventoryCountLineRow.fromJson),
    SyncTable(db.loyaltyTransactions, LoyaltyTransactionRow.fromJson),
    SyncTable(db.auditEntries, AuditEntryRow.fromJson),
    SyncTable(db.businessProfiles, BusinessProfileRow.fromJson),
    SyncTable(db.invoices, InvoiceRow.fromJson),
    SyncTable(db.creditNotes, CreditNoteRow.fromJson),
    SyncTable(db.zReports, ZReportRow.fromJson),
    SyncTable(db.roomTypes, RoomTypeRow.fromJson),
    SyncTable(db.rooms, RoomRow.fromJson),
    SyncTable(db.reservations, ReservationRow.fromJson),
    SyncTable(db.reservationPayments, ReservationPaymentRow.fromJson),
    SyncTable(db.roomStatuses, RoomStatusRow.fromJson),
    SyncTable(db.housekeepingTasks, HousekeepingTaskRow.fromJson),
    SyncTable(db.guestRegistrations, GuestRegistrationRow.fromJson),
    SyncTable(db.roomCharges, RoomChargeRow.fromJson),
    SyncTable(db.channelFeeds, ChannelFeedRow.fromJson),
    SyncTable(db.channelBookings, ChannelBookingRow.fromJson),
  ])
    t.name: t,
};

enum ApplyStatus {
  /// Écrite dans la base locale.
  applied,

  /// Ignorée sans erreur : doublon, version plus ancienne, table inconnue,
  /// modification locale en attente.
  skipped,

  /// Refusée par les règles métier (anti-fraude) ou données invalides.
  rejected,

  /// Pas encore applicable (ex. ligne reçue avant sa commande) : mise en
  /// file d'attente et rejouée plus tard.
  parked,
}

class ApplyResult {
  const ApplyResult(this.status, {this.reason, this.correction});

  final ApplyStatus status;
  final String? reason;

  /// Version qui fait foi, à renvoyer à l'émetteur quand la sienne a été
  /// écartée : la ligne actuelle du serveur, ou, pour une création refusée,
  /// la ligne marquée supprimée pour qu'elle disparaisse de l'émetteur.
  final Map<String, Object?>? correction;
}

/// Applique les modifications reçues d'un autre appareil.
///
/// - **Autorité** (caisse serveur) : dernier écrit gagne sur `updatedAt`,
///   puis règles anti-fraude de la caisse ; chaque modification acceptée
///   est inscrite au journal pour être relayée aux autres appareils.
/// - **Réplique** (autres appareils) : la version du serveur fait foi, sauf
///   si une modification locale de la même entité attend son envoi.
///
/// Les champs inconnus (version plus récente de l'application) sont
/// conservés dans le journal relayé ; les champs absents (version plus
/// ancienne) gardent leur valeur locale.
class SyncApplier {
  SyncApplier(this._db, Clock clock, {required this.authority})
    : _clock = clock,
      _outbox = OutboxRecorder(_db, clock),
      _tables = syncTables(_db);

  /// Tentatives maximales pour une modification en file d'attente.
  static const maxAttempts = 50;

  final AppDatabase _db;
  final Clock _clock;
  final OutboxRecorder _outbox;
  final Map<String, SyncTable> _tables;
  final bool authority;

  Future<ApplyResult> apply(
    SyncChange change, {
    required String originDeviceId,
  }) => _db.transaction(() async {
    final result = await _tryApply(change, originDeviceId);
    if (result.status == ApplyStatus.parked) {
      await _db
          .into(_db.syncInbox)
          .insert(
            SyncInboxCompanion.insert(
              originDeviceId: originDeviceId,
              entityTable: change.table,
              entityId: change.entityId,
              operation: change.operation,
              payload: jsonEncode(change.data),
              receivedAt: _clock.now(),
              lastError: Value(result.reason),
            ),
          );
    }
    return result;
  });

  /// Rejoue la file d'attente ; renvoie le nombre d'entrées appliquées.
  Future<int> retryParked() async {
    final entries =
        await (_db.select(_db.syncInbox)
              ..where((t) => t.attempts.isSmallerThanValue(maxAttempts))
              ..orderBy([(t) => OrderingTerm.asc(t.id)]))
            .get();
    var applied = 0;
    for (final entry in entries) {
      await _db.transaction(() async {
        final change = SyncChange(
          seq: 0,
          table: entry.entityTable,
          entityId: entry.entityId,
          operation: entry.operation,
          data: jsonDecode(entry.payload) as Map<String, Object?>,
        );
        final result = await _tryApply(change, entry.originDeviceId);
        if (result.status == ApplyStatus.parked) {
          await (_db.update(
            _db.syncInbox,
          )..where((t) => t.id.equals(entry.id))).write(
            SyncInboxCompanion(
              attempts: Value(entry.attempts + 1),
              lastError: Value(result.reason),
            ),
          );
        } else {
          if (result.status == ApplyStatus.applied) applied++;
          await (_db.delete(
            _db.syncInbox,
          )..where((t) => t.id.equals(entry.id))).go();
        }
      });
    }
    return applied;
  }

  Future<ApplyResult> _tryApply(SyncChange change, String origin) async {
    final table = _tables[change.table];
    if (table == null) {
      // Table d'une version plus récente : le serveur la relaie telle quelle.
      if (authority) await _relay(change, change.data, origin);
      return const ApplyResult(ApplyStatus.skipped, reason: 'table inconnue');
    }
    final existing = await table.findJson(_db, change.entityId);
    final merged = <String, Object?>{
      ...?existing,
      ...change.data,
      'id': change.entityId,
    };
    final DataClass row;
    try {
      row = table.fromJson(merged);
    } on Object {
      return const ApplyResult(
        ApplyStatus.rejected,
        reason: 'données invalides',
      );
    }
    if (existing != null && _immutable.contains(change.table)) {
      // Audit, factures, avoirs et Z : inaltérables partout (déclencheurs SQLite).
      return const ApplyResult(ApplyStatus.skipped, reason: 'inaltérable');
    }
    if (existing != null && _sameValues(existing, merged)) {
      return const ApplyResult(ApplyStatus.skipped, reason: 'déjà à jour');
    }

    if (authority) {
      if (existing != null &&
          _updatedAt(existing).isAfter(_updatedAt(merged))) {
        return ApplyResult(
          ApplyStatus.skipped,
          reason: 'version plus ancienne',
          correction: existing,
        );
      }
      final verdict = await _guard(change.table, existing, merged);
      if (verdict != null) {
        return ApplyResult(
          verdict.status,
          reason: verdict.reason,
          correction: verdict.status == ApplyStatus.rejected
              ? existing ?? {...merged, 'deletedAt': merged['updatedAt']}
              : null,
        );
      }
    } else if (await _outbox.hasPending(change.table, change.entityId)) {
      return const ApplyResult(
        ApplyStatus.skipped,
        reason: 'modification locale en attente',
      );
    }

    try {
      await _db.transaction(() => table.write(_db, row));
    } on Exception catch (e) {
      return ApplyResult(ApplyStatus.parked, reason: '$e');
    }
    if (authority) await _relay(change, merged, origin);
    return const ApplyResult(ApplyStatus.applied);
  }

  Future<void> _relay(
    SyncChange change,
    Map<String, Object?> payload,
    String origin,
  ) => _outbox.record(
    table: change.table,
    entityId: change.entityId,
    operation:
        SyncOperation.values.asNameMap()[change.operation] ??
        SyncOperation.upsert,
    payload: payload,
    originDeviceId: origin,
  );

  // --- Règles anti-fraude (caisse serveur) --------------------------------

  static const _closed = {'paid', 'cancelled'};

  /// Tables protégées par des déclencheurs : jamais réécrites.
  static const _immutable = {
    'audit_entries',
    'invoices',
    'credit_notes',
    'z_reports',
  };

  Future<_Verdict?> _guard(
    String table,
    Map<String, Object?>? existing,
    Map<String, Object?> incoming,
  ) async {
    switch (table) {
      case 'orders':
        if (existing != null && _closed.contains(existing['status'])) {
          return const _Verdict.reject(
            'Ticket clos : il ne peut plus être modifié.',
          );
        }
        if (incoming['status'] == OrderStatus.paid.name) {
          final paid = await _paidXaf(incoming['id']! as String);
          if (paid < (incoming['totalXaf'] as int? ?? 0)) {
            return const _Verdict.reject(
              'Encaissement sans paiement correspondant.',
            );
          }
        }
      case 'order_lines':
        final order = await _tables['orders']!.findJson(
          _db,
          incoming['orderId']! as String,
        );
        final orderClosed = order != null && _closed.contains(order['status']);
        if (existing == null) {
          if (orderClosed) {
            return const _Verdict.reject(
              'Ticket clos : aucun article ne peut être ajouté.',
            );
          }
        } else if (existing['sentToKitchenAt'] != null || orderClosed) {
          final changed = _changedKeys(existing, incoming)
            ..removeAll(const {'updatedAt', 'kitchenStatus'});
          if (changed.isNotEmpty) {
            return const _Verdict.reject(
              'Ligne déjà envoyée en cuisine : seul son avancement peut '
              'changer.',
            );
          }
        }
      case 'payments' ||
          'stock_movements' ||
          'inventory_counts' ||
          'inventory_count_lines' ||
          'loyalty_transactions' ||
          'reservation_payments' ||
          'room_charges':
        // Données en ajout seul : jamais modifiées après coup.
        if (existing != null) {
          return const _Verdict.skip('donnée en ajout seul');
        }
        if (table == 'payments') {
          final order = await _tables['orders']!.findJson(
            _db,
            incoming['orderId']! as String,
          );
          if (order?['status'] == OrderStatus.cancelled.name) {
            return const _Verdict.reject('Paiement sur un ticket annulé.');
          }
        }
      case 'reservations':
        // Deux appareils hors ligne peuvent réserver la même chambre : la
        // caisse serveur garde la première réservation reçue.
        if (_holdsRoom(incoming) &&
            (existing == null || !_sameStay(existing, incoming)) &&
            await _overlappingReservation(incoming)) {
          return const _Verdict.reject(
            'Chambre déjà réservée sur ces dates (réservation faite sur un '
            'autre appareil).',
          );
        }
    }
    return null;
  }

  static bool _holdsRoom(Map<String, Object?> r) =>
      ReservationStatus.values.asNameMap()[r['status']]?.holdsRoom ?? false;

  static bool _sameStay(Map<String, Object?> a, Map<String, Object?> b) =>
      _holdsRoom(a) &&
      a['roomId'] == b['roomId'] &&
      a['arrivalDate'] == b['arrivalDate'] &&
      a['departureDate'] == b['departureDate'];

  Future<bool> _overlappingReservation(Map<String, Object?> r) async {
    final t = _db.reservations;
    DateTime date(String key) =>
        driftRuntimeOptions.defaultSerializer.fromJson<DateTime>(r[key]);
    final holding = [
      for (final s in ReservationStatus.values)
        if (s.holdsRoom) s.name,
    ];
    final other =
        await (_db.select(t)
              ..where(
                (x) =>
                    x.roomId.equals(r['roomId']! as String) &
                    x.id.equals(r['id']! as String).not() &
                    x.deletedAt.isNull() &
                    x.status.isIn(holding) &
                    x.arrivalDate.isSmallerThanValue(date('departureDate')) &
                    x.departureDate.isBiggerThanValue(date('arrivalDate')),
              )
              ..limit(1))
            .getSingleOrNull();
    return other != null;
  }

  Future<int> _paidXaf(String orderId) {
    final sum = _db.payments.amountXaf.sum();
    return (_db.selectOnly(_db.payments)
          ..addColumns([sum])
          ..where(
            _db.payments.orderId.equals(orderId) &
                _db.payments.deletedAt.isNull(),
          ))
        .map((r) => r.read(sum) ?? 0)
        .getSingle();
  }

  static DateTime _updatedAt(Map<String, Object?> json) => driftRuntimeOptions
      .defaultSerializer
      .fromJson<DateTime>(json['updatedAt']);

  static Set<String> _changedKeys(
    Map<String, Object?> a,
    Map<String, Object?> b,
  ) => {
    for (final k in {...a.keys, ...b.keys})
      if (a[k] != b[k]) k,
  };

  static bool _sameValues(Map<String, Object?> a, Map<String, Object?> b) =>
      _changedKeys(a, b).isEmpty;
}

class _Verdict {
  const _Verdict.reject(this.reason) : status = ApplyStatus.rejected;
  const _Verdict.skip(this.reason) : status = ApplyStatus.skipped;

  final ApplyStatus status;
  final String reason;
}
