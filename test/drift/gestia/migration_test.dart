// dart format width=80
// ignore_for_file: unused_local_variable, unused_import
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift_dev/api/migrations_native.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:flutter_test/flutter_test.dart';

import 'generated/schema.dart';

import 'generated/schema_v1.dart' as v1;
import 'generated/schema_v2.dart' as v2;
import 'generated/schema_v3.dart' as v3;
import 'generated/schema_v4.dart' as v4;
import 'generated/schema_v5.dart' as v5;
import 'generated/schema_v6.dart' as v6;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late SchemaVerifier verifier;

  setUpAll(() {
    verifier = SchemaVerifier(GeneratedHelper());
  });

  group('simple database migrations', () {
    // These simple tests verify all possible schema updates with a simple (no
    // data) migration. This is a quick way to ensure that written database
    // migrations properly alter the schema.
    const versions = GeneratedHelper.versions;
    for (final (i, fromVersion) in versions.indexed) {
      group('from $fromVersion', () {
        for (final toVersion in versions.skip(i + 1)) {
          test('to $toVersion', () async {
            final schema = await verifier.schemaAt(fromVersion);
            final db = AppDatabase(schema.newConnection());
            await verifier.migrateAndValidate(db, toVersion);
            await db.close();
          });
        }
      });
    }
  });

  test('v1 -> v2 conserve les lignes de commande, non envoyées', () async {
    final at = DateTime.utc(2026, 12, 1);
    const device = 'device-1';

    await verifier.testWithDataIntegrity(
      oldVersion: 1,
      newVersion: 2,
      createOld: v1.DatabaseAtV1.new,
      createNew: v2.DatabaseAtV2.new,
      openTestedDatabase: AppDatabase.new,
      createItems: (batch, oldDb) {
        batch
          ..insert(
            oldDb.staffMembers,
            v1.StaffMembersCompanion.insert(
              id: 'staff-1',
              createdAt: at.toIso8601String(),
              updatedAt: at.toIso8601String(),
              originDeviceId: device,
              displayName: 'Aïcha',
              role: 'cashier',
              pinHash: '!',
            ),
          )
          ..insert(
            oldDb.menuCategories,
            v1.MenuCategoriesCompanion.insert(
              id: 'cat-1',
              createdAt: at.toIso8601String(),
              updatedAt: at.toIso8601String(),
              originDeviceId: device,
              name: 'Plats',
            ),
          )
          ..insert(
            oldDb.menuItems,
            v1.MenuItemsCompanion.insert(
              id: 'item-1',
              createdAt: at.toIso8601String(),
              updatedAt: at.toIso8601String(),
              originDeviceId: device,
              categoryId: 'cat-1',
              name: 'Poulet DG',
              priceXaf: 6500,
            ),
          )
          ..insert(
            oldDb.orders,
            v1.OrdersCompanion.insert(
              id: 'order-1',
              createdAt: at.toIso8601String(),
              updatedAt: at.toIso8601String(),
              originDeviceId: device,
              ticketNumber: 'C1-0001',
              status: 'open',
              type: 'dineIn',
              staffId: 'staff-1',
            ),
          )
          ..insert(
            oldDb.orderLines,
            v1.OrderLinesCompanion.insert(
              id: 'line-1',
              createdAt: at.toIso8601String(),
              updatedAt: at.toIso8601String(),
              originDeviceId: device,
              orderId: 'order-1',
              menuItemId: 'item-1',
              nameSnapshot: 'Poulet DG',
              unitPriceXaf: 6500,
              quantity: 2,
            ),
          );
      },
      validateItems: (newDb) async {
        final lines = await newDb.select(newDb.orderLines).get();
        expect(lines, hasLength(1));
        expect(lines.single.id, 'line-1');
        expect(lines.single.quantity, 2);
        expect(lines.single.sentToKitchenAt, isNull);
      },
    );
  });

  test('v2 -> v3 garde le journal de synchro en attente', () async {
    final at = DateTime.utc(2026, 12, 1).toIso8601String();
    await verifier.testWithDataIntegrity(
      oldVersion: 2,
      newVersion: 3,
      createOld: v2.DatabaseAtV2.new,
      createNew: v3.DatabaseAtV3.new,
      openTestedDatabase: AppDatabase.new,
      createItems: (batch, oldDb) {
        batch.insert(
          oldDb.syncOutbox,
          v2.SyncOutboxCompanion.insert(
            entityTable: 'orders',
            entityId: 'order-1',
            operation: 'upsert',
            payload: '{}',
            createdAt: at,
          ),
        );
      },
      validateItems: (newDb) async {
        final entries = await newDb.select(newDb.syncOutbox).get();
        expect(entries.single.entityId, 'order-1');
        expect(entries.single.originDeviceId, isNull);
        expect(entries.single.syncedAt, isNull);
        expect(await newDb.select(newDb.syncInbox).get(), isEmpty);
      },
    );
  });

  test('v4 -> v5 conserve le stock et ajoute les inventaires', () async {
    final at = DateTime.utc(2026, 12, 1).toIso8601String();
    await verifier.testWithDataIntegrity(
      oldVersion: 4,
      newVersion: 5,
      createOld: v4.DatabaseAtV4.new,
      createNew: v5.DatabaseAtV5.new,
      openTestedDatabase: AppDatabase.new,
      createItems: (batch, oldDb) {
        batch
          ..insert(
            oldDb.stockItems,
            v4.StockItemsCompanion.insert(
              id: 'stock-1',
              createdAt: at,
              updatedAt: at,
              originDeviceId: 'device-1',
              name: 'Poulet',
              unit: 'kg',
              alertThreshold: const Value(2),
            ),
          )
          ..insert(
            oldDb.stockMovements,
            v4.StockMovementsCompanion.insert(
              id: 'move-1',
              createdAt: at,
              updatedAt: at,
              originDeviceId: 'device-1',
              stockItemId: 'stock-1',
              delta: 12.5,
              reason: 'purchase',
            ),
          );
      },
      validateItems: (newDb) async {
        final item = await newDb.select(newDb.stockItems).getSingle();
        expect(item.name, 'Poulet');
        expect(item.alertThreshold, 2);
        expect(item.unitCostXaf, 0);
        final move = await newDb.select(newDb.stockMovements).getSingle();
        expect(move.delta, 12.5);
        expect(move.inventoryCountId, isNull);
        expect(move.note, isNull);
        expect(await newDb.select(newDb.inventoryCounts).get(), isEmpty);
        expect(await newDb.select(newDb.inventoryCountLines).get(), isEmpty);
      },
    );
  });

  test('v5 -> v6 reprend les points dans le journal de fidélité', () async {
    final at = DateTime.utc(2026, 12, 1).toIso8601String();
    await verifier.testWithDataIntegrity(
      oldVersion: 5,
      newVersion: 6,
      createOld: v5.DatabaseAtV5.new,
      createNew: v6.DatabaseAtV6.new,
      openTestedDatabase: AppDatabase.new,
      createItems: (batch, oldDb) {
        batch.insertAll(oldDb.customers, [
          v5.CustomersCompanion.insert(
            id: 'cust-1',
            createdAt: at,
            updatedAt: at,
            originDeviceId: 'device-1',
            fullName: 'Aïcha',
            phone: const Value('+237699123456'),
            loyaltyPoints: const Value(120),
          ),
          v5.CustomersCompanion.insert(
            id: 'cust-2',
            createdAt: at,
            updatedAt: at,
            originDeviceId: 'device-1',
            fullName: 'Paul',
          ),
        ]);
      },
      validateItems: (newDb) async {
        final customers = await newDb.select(newDb.customers).get();
        expect(customers, hasLength(2));
        expect(customers.every((c) => c.marketingConsent == 0), isTrue);
        expect(customers.every((c) => c.consentUpdatedAt == null), isTrue);
        final ledger = await newDb.select(newDb.loyaltyTransactions).get();
        expect(ledger, hasLength(1));
        expect(ledger.single.id, 'v6-cust-1');
        expect(ledger.single.customerId, 'cust-1');
        expect(ledger.single.kind, 'adjustment');
        expect(ledger.single.points, 120);
        expect(await newDb.select(newDb.outboundMessages).get(), isEmpty);
      },
    );
  });

  test('v6 -> v7 garde les ventes et rend audit et factures inaltérables', () async {
    final schema = await verifier.schemaAt(6);
    const at = '2026-12-01T10:00:00.000Z';
    schema.rawDatabase
      ..execute(
        'INSERT INTO staff_members (id, created_at, updated_at, '
        "origin_device_id, display_name, role, pin_hash) VALUES ('s1', "
        "'$at', '$at', 'd1', 'Awa', 'cashier', '!')",
      )
      ..execute(
        'INSERT INTO orders (id, created_at, updated_at, origin_device_id, '
        'ticket_number, status, type, staff_id, total_xaf, closed_at) '
        "VALUES ('o1', '$at', '$at', 'd1', 'C1-0001', 'paid', 'dineIn', "
        "'s1', 5000, '$at')",
      );
    final db = AppDatabase(schema.newConnection());
    await verifier.migrateAndValidate(db, 7);
    final orders = await db.select(db.orders).get();
    expect(orders.single.ticketNumber, 'C1-0001');
    await db.customStatement(
      'INSERT INTO audit_entries (id, created_at, updated_at, '
      'origin_device_id, sequence, action, details, previous_hash, hash) '
      "VALUES ('a1', '$at', '$at', 'd1', 1, 'orderCancelled', '{}', '0', 'h')",
    );
    await expectLater(
      db.customStatement("UPDATE audit_entries SET hash = 'x'"),
      throwsA(anything),
    );
    await expectLater(
      db.customStatement('DELETE FROM audit_entries'),
      throwsA(anything),
    );
    await db.close();
  });

  test('v7 -> v8 garde les ventes et fige les tickets clôturés', () async {
    final schema = await verifier.schemaAt(7);
    const at = '2026-12-01T10:00:00.000Z';
    schema.rawDatabase
      ..execute(
        'INSERT INTO staff_members (id, created_at, updated_at, '
        "origin_device_id, display_name, role, pin_hash) VALUES ('s1', "
        "'$at', '$at', 'd1', 'Awa', 'cashier', '!')",
      )
      ..execute(
        'INSERT INTO orders (id, created_at, updated_at, origin_device_id, '
        'ticket_number, status, type, staff_id, total_xaf, closed_at) '
        "VALUES ('o1', '$at', '$at', 'd1', 'C1-0001', 'paid', 'dineIn', "
        "'s1', 5000, '$at')",
      );
    final db = AppDatabase(schema.newConnection());
    await verifier.migrateAndValidate(db, 8);
    expect((await db.select(db.orders).get()).single.totalXaf, 5000);
    // Ticket pas encore clôturé : modifiable.
    await db.customStatement("UPDATE orders SET total_xaf = 5000");
    await db.customStatement(
      'INSERT INTO z_reports (id, created_at, updated_at, origin_device_id, '
      'series, sequence, number, closed_at, closed_by, net_sales_xaf, '
      'expected_cash_xaf, counted_cash_xaf, grand_total_xaf, content, '
      "previous_hash, content_hash) VALUES ('z1', '$at', '$at', 'd1', 'ZC1', "
      "1, 'ZC1-000001', '$at', 's1', 5000, 5000, 5000, 5000, '{}', '0', 'h')",
    );
    await db.customStatement(
      'INSERT INTO z_report_items (z_report_id, entity_table, entity_id) '
      "VALUES ('z1', 'orders', 'o1')",
    );
    await expectLater(
      db.customStatement('UPDATE orders SET total_xaf = 1'),
      throwsA(anything),
    );
    await expectLater(
      db.customStatement('DELETE FROM z_reports'),
      throwsA(anything),
    );
    await db.close();
  });

  test('v12 -> v13 garde les factures, toujours inaltérables', () async {
    final schema = await verifier.schemaAt(12);
    const at = '2026-12-01T10:00:00.000Z';
    schema.rawDatabase
      ..execute(
        'INSERT INTO staff_members (id, created_at, updated_at, '
        "origin_device_id, display_name, role, pin_hash) VALUES ('s1', "
        "'$at', '$at', 'd1', 'Awa', 'cashier', '!')",
      )
      ..execute(
        'INSERT INTO orders (id, created_at, updated_at, origin_device_id, '
        'ticket_number, status, type, staff_id, total_xaf, closed_at) '
        "VALUES ('o1', '$at', '$at', 'd1', 'C1-0001', 'paid', 'dineIn', "
        "'s1', 5000, '$at')",
      )
      ..execute(
        'INSERT INTO invoices (id, created_at, updated_at, origin_device_id, '
        'series, sequence, number, order_id, issued_at, total_excl_tax_xaf, '
        'vat_xaf, total_incl_tax_xaf, content, previous_hash, content_hash) '
        "VALUES ('i1', '$at', '$at', 'd1', 'FC1', 1, 'FC1-000001', 'o1', "
        "'$at', 4193, 807, 5000, '{}', '0', 'h')",
      );
    // Déclencheurs et index posés par la v7 (absents du schéma généré) :
    // la reconstruction de la table doit les conserver.
    for (final event in ['UPDATE', 'DELETE']) {
      schema.rawDatabase.execute(
        'CREATE TRIGGER trg_invoices_no_${event.toLowerCase()} BEFORE $event '
        "ON invoices BEGIN SELECT RAISE(ABORT, 'invoices : donnée "
        "inaltérable'); END",
      );
    }
    schema.rawDatabase.execute(
      'CREATE INDEX idx_invoices_order ON invoices (order_id)',
    );
    final db = AppDatabase(schema.newConnection());
    await verifier.migrateAndValidate(db, 13);
    final indexes = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE tbl_name = 'invoices' "
          "AND type = 'index' AND name LIKE 'idx_%'",
        )
        .map((r) => r.read<String>('name'))
        .get();
    expect(
      indexes,
      containsAll(['idx_invoices_order', 'idx_invoices_reservation']),
    );
    final invoice = (await db.select(db.invoices).get()).single;
    expect(invoice.orderId, 'o1');
    expect(invoice.reservationId, isNull);
    expect(invoice.contentHash, 'h');
    await expectLater(
      db.customStatement("UPDATE invoices SET content_hash = 'x'"),
      throwsA(anything),
    );
    await expectLater(
      db.customStatement('DELETE FROM invoices'),
      throwsA(anything),
    );
    // Une facture porte un ticket ou un séjour, jamais aucun des deux.
    await expectLater(
      db.customStatement(
        'INSERT INTO invoices (id, created_at, updated_at, '
        'origin_device_id, series, sequence, number, issued_at, '
        'total_excl_tax_xaf, vat_xaf, total_incl_tax_xaf, content, '
        "previous_hash, content_hash) VALUES ('i2', '$at', '$at', 'd1', "
        "'FC1', 2, 'FC1-000002', '$at', 0, 0, 0, '{}', 'h', 'h2')",
      ),
      throwsA(anything),
    );
    await db.close();
  });

  test('v13 -> v14 garde la carte et ajoute variantes et options', () async {
    final schema = await verifier.schemaAt(13);
    const at = '2026-12-01T10:00:00.000Z';
    schema.rawDatabase
      ..execute(
        'INSERT INTO menu_categories (id, created_at, updated_at, '
        "origin_device_id, name, sort_order) VALUES ('c1', '$at', '$at', "
        "'d1', 'Plats', 0)",
      )
      ..execute(
        'INSERT INTO menu_items (id, created_at, updated_at, '
        'origin_device_id, category_id, name, price_xaf, is_available, '
        "send_to_kitchen) VALUES ('m1', '$at', '$at', 'd1', 'c1', "
        "'Poulet DG', 6500, 1, 1)",
      );
    final db = AppDatabase(schema.newConnection());
    await verifier.migrateAndValidate(db, 14);
    final item = (await db.select(db.menuItems).get()).single;
    expect(item.name, 'Poulet DG');
    expect(item.priceXaf, 6500);
    expect(item.description, isNull);
    expect(item.sortOrder, 0);
    expect(await db.select(db.menuItemVariants).get(), isEmpty);
    final indexes = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'index' "
          "AND name LIKE 'idx_menu_%'",
        )
        .map((r) => r.read<String>('name'))
        .get();
    expect(indexes, hasLength(4));
    await db.close();
  });
}
