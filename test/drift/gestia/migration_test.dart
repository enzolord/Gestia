// dart format width=80
// ignore_for_file: unused_local_variable, unused_import
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift_dev/api/migrations_native.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:flutter_test/flutter_test.dart';

import 'generated/schema.dart';

import 'generated/schema_v1.dart' as v1;
import 'generated/schema_v2.dart' as v2;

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
}
