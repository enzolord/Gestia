import 'package:drift/drift.dart';
import 'package:gestia/core/database/app_database.steps.dart';
import 'package:gestia/core/database/tables/system_tables.dart';
import 'package:gestia/features/audit/data/audit_tables.dart';
import 'package:gestia/features/audit/domain/audit_action.dart';
import 'package:gestia/features/channels/data/channel_tables.dart';
import 'package:gestia/features/closing/data/closing_tables.dart';
import 'package:gestia/features/customers/data/customer_tables.dart';
import 'package:gestia/features/customers/domain/loyalty.dart';
import 'package:gestia/features/customers/domain/messaging.dart';
import 'package:gestia/features/hotel/data/hotel_tables.dart';
import 'package:gestia/features/hotel/domain/hotel_enums.dart';
import 'package:gestia/features/housekeeping/data/housekeeping_tables.dart';
import 'package:gestia/features/housekeeping/domain/housekeeping_enums.dart';
import 'package:gestia/features/inventory/data/inventory_tables.dart';
import 'package:gestia/features/inventory/domain/stock_enums.dart';
import 'package:gestia/features/invoicing/data/invoice_tables.dart';
import 'package:gestia/features/invoicing/domain/e_invoicing.dart';
import 'package:gestia/features/invoicing/domain/tax_regime.dart';
import 'package:gestia/features/kitchen/domain/kitchen_status.dart';
import 'package:gestia/features/menu/data/menu_tables.dart';
import 'package:gestia/features/payments/data/mobile_money_tables.dart';
import 'package:gestia/features/payments/domain/mobile_money.dart';
import 'package:gestia/features/pos/data/order_tables.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:gestia/features/staff/data/staff_tables.dart';
import 'package:gestia/features/staff/domain/staff_role.dart';

part 'app_database.g.dart';

/// Base SQLite locale de l'appareil.
///
/// Point de composition de la couche données : les tables sont déclarées
/// dans chaque module (`features/*/data`) et assemblées ici.
///
/// Changer le schéma : voir `docs/database.md` (incrémenter
/// [latestSchemaVersion], lancer `make-migrations`, écrire l'étape).
@DriftDatabase(
  tables: [
    LocalSettings,
    Devices,
    SyncOutbox,
    SyncInbox,
    StaffMembers,
    MenuCategories,
    MenuItems,
    MenuItemVariants,
    MenuOptionGroups,
    MenuOptions,
    MenuItemOptionGroups,
    DiningTables,
    Customers,
    Orders,
    OrderLines,
    Payments,
    StockItems,
    StockMovements,
    RecipeLines,
    MobileMoneyTransactions,
    InventoryCounts,
    InventoryCountLines,
    LoyaltyTransactions,
    OutboundMessages,
    AuditEntries,
    BusinessProfiles,
    Invoices,
    EInvoiceSubmissions,
    CreditNotes,
    ZReports,
    ZReportItems,
    RoomTypes,
    Rooms,
    Reservations,
    ReservationPayments,
    RoomStatuses,
    HousekeepingTasks,
    GuestRegistrations,
    RoomCharges,
    ChannelFeeds,
    ChannelBookings,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  /// Version courante du schéma. Toute modification de table l'incrémente.
  static const latestSchemaVersion = 14;

  @override
  int get schemaVersion => latestSchemaVersion;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await _createIndexes();
      for (final sql in [
        ..._appendOnlyTriggers,
        ..._closingTriggers,
        ..._hotelTriggers,
        ..._stayTriggers,
      ]) {
        await customStatement(sql);
      }
    },
    onUpgrade: (m, from, to) async {
      // Les clés étrangères sont désactivées pendant la migration (procédure
      // recommandée par SQLite pour les reconstructions de tables), puis
      // vérifiées avant de valider. Une sauvegarde a été faite avant
      // l'ouverture (voir DatabaseBackupService) : en cas d'échec, la
      // transaction est annulée et la sauvegarde permet le retour arrière.
      await customStatement('PRAGMA foreign_keys = OFF');
      await transaction(() async {
        await _upgrade(m, from, to);
        final violations = await customSelect('PRAGMA foreign_key_check').get();
        if (violations.isNotEmpty) {
          throw StateError(
            'Migration $from -> $to : ${violations.length} violation(s) de clés étrangères',
          );
        }
      });
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  /// Étapes de migration, une par version (générées par
  /// `drift_dev make-migrations`, voir `app_database.steps.dart`).
  Future<void> _upgrade(Migrator m, int from, int to) async {
    await m.runMigrationSteps(
      from: from,
      to: to,
      steps: migrationSteps(
        // v2 : horodatage d'envoi en cuisine des lignes de commande.
        from1To2: (m, schema) async {
          await m.addColumn(
            schema.orderLines,
            schema.orderLines.sentToKitchenAt,
          );
        },
        // v3 : réseau local (origine des entrées relayées, file d'attente
        // des modifications reçues pas encore applicables).
        from2To3: (m, schema) async {
          await m.addColumn(
            schema.syncOutbox,
            schema.syncOutbox.originDeviceId,
          );
          await m.createTable(schema.syncInbox);
        },
        // v4 : transactions Mobile Money (Orange Money, MTN MoMo).
        from3To4: (m, schema) async {
          await m.createTable(schema.mobileMoneyTransactions);
          for (final sql in _mobileMoneyIndexes) {
            await customStatement(sql);
          }
        },
        // v5 : stocks et fiches techniques (coût unitaire, inventaires,
        // motif et note des mouvements). Ajouts seulement : aucune donnée
        // existante n'est modifiée.
        from4To5: (m, schema) async {
          await m.addColumn(schema.stockItems, schema.stockItems.unitCostXaf);
          await m.addColumn(
            schema.stockMovements,
            schema.stockMovements.inventoryCountId,
          );
          await m.addColumn(schema.stockMovements, schema.stockMovements.note);
          await m.createTable(schema.inventoryCounts);
          await m.createTable(schema.inventoryCountLines);
          for (final sql in _inventoryIndexes) {
            await customStatement(sql);
          }
        },
        // v6 : clients et fidélité (consentement marketing, journal de
        // points, file des SMS / WhatsApp). Ajouts seulement ; l'ancien
        // compteur `customers.loyalty_points` est repris dans le journal.
        from5To6: (m, schema) async {
          await m.addColumn(
            schema.customers,
            schema.customers.marketingConsent,
          );
          await m.addColumn(
            schema.customers,
            schema.customers.consentUpdatedAt,
          );
          await m.createTable(schema.loyaltyTransactions);
          await m.createTable(schema.outboundMessages);
          await customStatement(_migrateLegacyPoints);
          for (final sql in _customerIndexes) {
            await customStatement(sql);
          }
        },
        // v7 : journal d'audit chaîné, identité fiscale, factures et file
        // de transmission DGI. Ajouts seulement, plus des déclencheurs qui
        // interdisent de modifier ou supprimer audit et factures.
        from6To7: (m, schema) async {
          await m.createTable(schema.auditEntries);
          await m.createTable(schema.businessProfiles);
          await m.createTable(schema.invoices);
          await m.createTable(schema.eInvoiceSubmissions);
          for (final sql in [..._reportingIndexes, ..._appendOnlyTriggers]) {
            await customStatement(sql);
          }
        },
        // v8 : avoirs et rapports Z de clôture. Ajouts seulement, plus des
        // déclencheurs : avoirs et Z inaltérables, tickets clôturés figés.
        from7To8: (m, schema) async {
          await m.createTable(schema.creditNotes);
          await m.createTable(schema.zReports);
          await m.createTable(schema.zReportItems);
          for (final sql in [..._closingIndexes, ..._closingTriggers]) {
            await customStatement(sql);
          }
        },
        // v9 : Gestia Hôtel, chambres et réservations. Ajouts seulement.
        from8To9: (m, schema) async {
          await m.createTable(schema.roomTypes);
          await m.createTable(schema.rooms);
          await m.createTable(schema.reservations);
          await m.createTable(schema.reservationPayments);
          for (final sql in [..._hotelIndexes, ..._hotelTriggers]) {
            await customStatement(sql);
          }
        },
        // v10 : ménage et état des chambres. Ajouts seulement.
        from9To10: (m, schema) async {
          await m.createTable(schema.roomStatuses);
          await m.createTable(schema.housekeepingTasks);
          for (final sql in _housekeepingIndexes) {
            await customStatement(sql);
          }
        },
        // v11 : arrivée et départ, fiche de police, tickets mis sur la
        // chambre. Ajouts seulement.
        from10To11: (m, schema) async {
          await m.addColumn(
            schema.reservations,
            schema.reservations.checkedInAt,
          );
          await m.addColumn(
            schema.reservations,
            schema.reservations.checkedOutAt,
          );
          await m.createTable(schema.guestRegistrations);
          await m.createTable(schema.roomCharges);
          for (final sql in [..._stayIndexes, ..._stayTriggers]) {
            await customStatement(sql);
          }
        },
        // v12 : canaux de vente (calendriers iCal Booking.com, Expedia…).
        from11To12: (m, schema) async {
          await m.createTable(schema.channelFeeds);
          await m.createTable(schema.channelBookings);
          for (final sql in _channelIndexes) {
            await customStatement(sql);
          }
        },
        // v13 : facture de séjour. `invoices.order_id` devient facultatif
        // et `reservation_id` apparaît : la table est reconstruite (copie
        // à l'identique), ses index et déclencheurs d'inaltérabilité sont
        // recréés par drift.
        from12To13: (m, schema) async {
          await m.alterTable(
            TableMigration(
              schema.invoices,
              newColumns: [schema.invoices.reservationId],
            ),
          );
          for (final sql in _stayInvoiceIndexes) {
            await customStatement(sql);
          }
        },
        // v14 : gestion de la carte (description et ordre des articles,
        // variantes, groupes d'options). Ajouts seulement.
        from13To14: (m, schema) async {
          await m.addColumn(schema.menuItems, schema.menuItems.description);
          await m.addColumn(schema.menuItems, schema.menuItems.sortOrder);
          await m.createTable(schema.menuItemVariants);
          await m.createTable(schema.menuOptionGroups);
          await m.createTable(schema.menuOptions);
          await m.createTable(schema.menuItemOptionGroups);
          for (final sql in _menuIndexes) {
            await customStatement(sql);
          }
        },
      ),
    );
  }

  /// Index de la carte (v14).
  static const _menuIndexes = [
    'CREATE INDEX idx_menu_items_category ON menu_items (category_id)',
    'CREATE INDEX idx_menu_item_variants_item ON menu_item_variants (menu_item_id)',
    'CREATE INDEX idx_menu_options_group ON menu_options (option_group_id)',
    'CREATE INDEX idx_menu_item_option_groups_item ON menu_item_option_groups (menu_item_id)',
  ];

  /// Une seule facture par séjour (v13).
  static const _stayInvoiceIndexes = [
    'CREATE UNIQUE INDEX idx_invoices_reservation ON invoices (reservation_id)',
  ];

  /// Index des canaux de vente (v12). Un événement d'un canal ne crée
  /// qu'une seule réservation.
  static const _channelIndexes = [
    'CREATE INDEX idx_channel_feeds_room ON channel_feeds (room_id)',
    'CREATE UNIQUE INDEX idx_channel_bookings_uid ON channel_bookings (feed_id, external_uid)',
    'CREATE INDEX idx_channel_bookings_reservation ON channel_bookings (reservation_id)',
  ];

  /// Index du ménage (v10).
  static const _housekeepingIndexes = [
    'CREATE UNIQUE INDEX idx_room_statuses_room ON room_statuses (room_id)',
    'CREATE INDEX idx_housekeeping_tasks_day ON housekeeping_tasks (day, room_id)',
    'CREATE INDEX idx_housekeeping_tasks_staff ON housekeeping_tasks (assigned_staff_id)',
  ];

  /// Index des chambres et réservations (v9).
  static const _hotelIndexes = [
    'CREATE INDEX idx_rooms_type ON rooms (room_type_id)',
    'CREATE INDEX idx_reservations_room_dates ON reservations (room_id, arrival_date, departure_date)',
    'CREATE INDEX idx_reservations_customer ON reservations (customer_id)',
    'CREATE INDEX idx_reservations_reference ON reservations (reference)',
    'CREATE INDEX idx_reservation_payments_reservation ON reservation_payments (reservation_id)',
  ];

  /// Acomptes en ajout seul (v9), comme les paiements des tickets.
  static final List<String> _hotelTriggers = [
    for (final event in ['UPDATE', 'DELETE'])
      "CREATE TRIGGER trg_reservation_payments_no_${event.toLowerCase()} BEFORE $event ON reservation_payments BEGIN SELECT RAISE(ABORT, 'reservation_payments : donnée inaltérable'); END",
  ];

  /// Index des séjours (v11) : une fiche de police par réservation, un
  /// ticket mis sur une seule chambre.
  static const _stayIndexes = [
    'CREATE UNIQUE INDEX idx_guest_registrations_reservation ON guest_registrations (reservation_id)',
    'CREATE INDEX idx_room_charges_reservation ON room_charges (reservation_id)',
    'CREATE UNIQUE INDEX idx_room_charges_order ON room_charges (order_id)',
  ];

  /// Tickets mis sur la chambre en ajout seul (v11).
  static final List<String> _stayTriggers = [
    for (final event in ['UPDATE', 'DELETE'])
      "CREATE TRIGGER trg_room_charges_no_${event.toLowerCase()} BEFORE $event ON room_charges BEGIN SELECT RAISE(ABORT, 'room_charges : donnée inaltérable'); END",
  ];

  /// Index des avoirs et des clôtures (v8).
  static const _closingIndexes = [
    'CREATE UNIQUE INDEX idx_credit_notes_series_seq ON credit_notes (series, sequence)',
    'CREATE INDEX idx_credit_notes_invoice ON credit_notes (invoice_id)',
    'CREATE UNIQUE INDEX idx_z_reports_series_seq ON z_reports (series, sequence)',
    'CREATE INDEX idx_z_report_items_report ON z_report_items (z_report_id)',
  ];

  /// Inaltérabilité (v8) : avoirs, Z et liens Z -> pièces en ajout seul ;
  /// un ticket couvert par un Z, ses lignes et ses paiements sont figés
  /// (seul l'avancement en cuisine d'une ligne peut encore changer).
  static final List<String> _closingTriggers = [
    for (final table in ['credit_notes', 'z_reports', 'z_report_items'])
      for (final event in ['UPDATE', 'DELETE'])
        "CREATE TRIGGER trg_${table}_no_${event.toLowerCase()} BEFORE $event ON $table BEGIN SELECT RAISE(ABORT, '$table : donnée inaltérable'); END",
    for (final event in ['UPDATE', 'DELETE'])
      _lockTrigger('orders', event, _zLocked('OLD.id')),
    for (final event in ['INSERT', 'UPDATE', 'DELETE'])
      _lockTrigger(
        'payments',
        event,
        _zLocked(event == 'INSERT' ? 'NEW.order_id' : 'OLD.order_id'),
      ),
    _lockTrigger('order_lines', 'INSERT', _zLocked('NEW.order_id')),
    _lockTrigger('order_lines', 'DELETE', _zLocked('OLD.order_id')),
    _lockTrigger(
      'order_lines',
      'UPDATE',
      '${_zLocked('OLD.order_id')} AND (${[for (final c in _frozenLineColumns) 'NEW.$c IS NOT OLD.$c'].join(' OR ')})',
    ),
  ];

  /// Colonnes d'une ligne clôturée qui ne changent plus.
  static const _frozenLineColumns = [
    'order_id',
    'menu_item_id',
    'name_snapshot',
    'unit_price_xaf',
    'quantity',
    'deleted_at',
  ];

  static String _lockTrigger(String table, String event, String when) =>
      'CREATE TRIGGER trg_${table}_z_locked_${event.toLowerCase()} '
      'BEFORE $event ON $table WHEN $when BEGIN '
      "SELECT RAISE(ABORT, 'ticket clôturé par un rapport Z : inaltérable'); "
      'END';

  static String _zLocked(String orderId) =>
      "EXISTS (SELECT 1 FROM z_report_items WHERE entity_table = 'orders' "
      'AND entity_id = $orderId)';

  /// Index du journal d'audit, des factures et des rapports (v7).
  static const _reportingIndexes = [
    'CREATE UNIQUE INDEX idx_audit_device_seq ON audit_entries (origin_device_id, sequence)',
    'CREATE INDEX idx_audit_created ON audit_entries (created_at)',
    'CREATE UNIQUE INDEX idx_invoices_series_seq ON invoices (series, sequence)',
    'CREATE INDEX idx_invoices_order ON invoices (order_id)',
    'CREATE INDEX idx_orders_closed_at ON orders (closed_at)',
  ];

  /// Inaltérabilité (v7) : SQLite refuse toute modification ou suppression
  /// d'une entrée d'audit ou d'une facture, quel que soit le code appelant.
  static final List<String> _appendOnlyTriggers = [
    for (final table in ['audit_entries', 'invoices'])
      for (final event in ['UPDATE', 'DELETE'])
        "CREATE TRIGGER trg_${table}_no_${event.toLowerCase()} BEFORE $event ON $table BEGIN SELECT RAISE(ABORT, '$table : donnée inaltérable'); END",
  ];

  /// Reprise des soldes v5 dans le journal. L'identifiant est dérivé du
  /// client : chaque appareil produit la même écriture, sans doublon une
  /// fois synchronisée.
  static const _migrateLegacyPoints =
      'INSERT INTO loyalty_transactions '
      '(id, customer_id, order_id, kind, points, note, created_at, '
      'updated_at, deleted_at, origin_device_id) '
      "SELECT 'v6-' || id, id, NULL, 'adjustment', loyalty_points, "
      "'Reprise du solde existant', updated_at, updated_at, NULL, "
      'origin_device_id FROM customers WHERE loyalty_points <> 0';

  static const _customerIndexes = [
    'CREATE INDEX idx_orders_customer ON orders (customer_id)',
    'CREATE INDEX idx_loyalty_customer ON loyalty_transactions (customer_id)',
    'CREATE INDEX idx_loyalty_order ON loyalty_transactions (order_id)',
    'CREATE INDEX idx_messages_status ON outbound_messages (status)',
  ];

  static const _mobileMoneyIndexes = [
    'CREATE INDEX idx_momo_tx_order ON mobile_money_transactions (order_id)',
    'CREATE INDEX idx_momo_tx_status ON mobile_money_transactions (status)',
  ];

  static const _inventoryIndexes = [
    'CREATE INDEX idx_recipe_lines_menu_item ON recipe_lines (menu_item_id)',
    'CREATE INDEX idx_stock_movements_order ON stock_movements (order_id)',
    'CREATE INDEX idx_count_lines_count ON inventory_count_lines (inventory_count_id)',
  ];

  Future<void> _createIndexes() async {
    const statements = [
      'CREATE INDEX idx_customers_phone ON customers (phone)',
      'CREATE INDEX idx_orders_status ON orders (status)',
      'CREATE INDEX idx_order_lines_order ON order_lines (order_id)',
      'CREATE INDEX idx_order_lines_kitchen ON order_lines (kitchen_status)',
      'CREATE INDEX idx_payments_order ON payments (order_id)',
      'CREATE INDEX idx_stock_movements_item ON stock_movements (stock_item_id)',
      'CREATE INDEX idx_sync_outbox_pending ON sync_outbox (synced_at)',
      ..._mobileMoneyIndexes,
      ..._inventoryIndexes,
      ..._customerIndexes,
      ..._reportingIndexes,
      ..._closingIndexes,
      ..._hotelIndexes,
      ..._housekeepingIndexes,
      ..._channelIndexes,
      ..._stayIndexes,
      ..._stayInvoiceIndexes,
      ..._menuIndexes,
    ];
    for (final sql in statements) {
      await customStatement(sql);
    }
  }
}
