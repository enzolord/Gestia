import 'package:drift/drift.dart';
import 'package:gestia/core/database/app_database.steps.dart';
import 'package:gestia/core/database/tables/system_tables.dart';
import 'package:gestia/features/audit/data/audit_tables.dart';
import 'package:gestia/features/audit/domain/audit_action.dart';
import 'package:gestia/features/customers/data/customer_tables.dart';
import 'package:gestia/features/customers/domain/loyalty.dart';
import 'package:gestia/features/customers/domain/messaging.dart';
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
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  /// Version courante du schéma. Toute modification de table l'incrémente.
  static const latestSchemaVersion = 7;

  @override
  int get schemaVersion => latestSchemaVersion;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await _createIndexes();
      for (final sql in _appendOnlyTriggers) {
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
      ),
    );
  }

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
    ];
    for (final sql in statements) {
      await customStatement(sql);
    }
  }
}
