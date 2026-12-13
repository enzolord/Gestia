import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/database/app_database.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = createTestDatabase());
  tearDown(() => db.close());

  test('crée toutes les tables du schéma v1', () async {
    final rows = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
        .get();
    final names = rows.map((r) => r.read<String>('name')).toSet();
    for (final table in db.allTables) {
      expect(names, contains(table.actualTableName));
    }
  });

  test('active les clés étrangères à l’ouverture', () async {
    final row = await db.customSelect('PRAGMA foreign_keys').getSingle();
    expect(row.read<int>('foreign_keys'), 1);
  });

  test(
    'refuse un article de carte rattaché à une catégorie inexistante',
    () async {
      final now = DateTime.utc(2026);
      final insert = db
          .into(db.menuItems)
          .insert(
            MenuItemsCompanion.insert(
              id: 'item-1',
              categoryId: 'inexistante',
              name: 'Ndolé',
              priceXaf: 2500,
              createdAt: now,
              updatedAt: now,
              originDeviceId: 'device-1',
            ),
          );
      await expectLater(insert, throwsA(isA<Exception>()));
    },
  );

  test('refuse un prix négatif', () async {
    final now = DateTime.utc(2026);
    await db
        .into(db.menuCategories)
        .insert(
          MenuCategoriesCompanion.insert(
            id: 'cat-1',
            name: 'Plats',
            createdAt: now,
            updatedAt: now,
            originDeviceId: 'device-1',
          ),
        );
    final insert = db
        .into(db.menuItems)
        .insert(
          MenuItemsCompanion.insert(
            id: 'item-1',
            categoryId: 'cat-1',
            name: 'Poulet DG',
            priceXaf: -1,
            createdAt: now,
            updatedAt: now,
            originDeviceId: 'device-1',
          ),
        );
    await expectLater(insert, throwsA(isA<Exception>()));
  });

  test(
    'stocke le schéma en version ${AppDatabase.latestSchemaVersion}',
    () async {
      final row = await db.customSelect('PRAGMA user_version').getSingle();
      expect(row.read<int>('user_version'), AppDatabase.latestSchemaVersion);
      expect(db.schemaVersion, AppDatabase.latestSchemaVersion);
    },
  );

  test('crée les index de performance', () async {
    final rows = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'index'")
        .get();
    final names = rows.map((r) => r.read<String>('name'));
    expect(names, contains('idx_sync_outbox_pending'));
    expect(names, contains('idx_order_lines_kitchen'));
  });
}
