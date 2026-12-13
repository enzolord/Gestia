import 'package:drift/drift.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/database/outbox_recorder.dart';
import 'package:gestia/core/database/tables/system_tables.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';

/// Carte de démonstration (plats camerounais courants), pour essayer la
/// caisse avant d'avoir saisi sa propre carte. Prix en XAF.
class DemoMenuSeeder {
  DemoMenuSeeder({
    required this._db,
    required this._ids,
    required this._clock,
    required this._deviceId,
  });

  final AppDatabase _db;
  final IdGenerator _ids;
  final Clock _clock;
  final String _deviceId;

  /// (catégorie, envoi en cuisine, [(nom, prix)]).
  static const catalog = <(String, bool, List<(String, int)>)>[
    (
      'Plats',
      true,
      [
        ('Poulet DG', 6500),
        ('Ndolé crevettes', 5000),
        ('Eru', 3500),
        ('Achu', 4000),
      ],
    ),
    (
      'Grillades',
      true,
      [('Poisson braisé', 7000), ('Brochettes de bœuf', 2000)],
    ),
    (
      'Accompagnements',
      true,
      [
        ('Plantain frit', 1000),
        ('Bâton de manioc', 300),
        ('Beignets haricots', 1500),
      ],
    ),
    (
      'Boissons',
      false,
      [('Jus de foléré', 1000), ('Bière 65 cl', 1000), ('Eau 1,5 L', 600)],
    ),
  ];

  static const tableCount = 8;

  /// Insère la carte et les tables si la carte est vide. Renvoie `false`
  /// si une carte existait déjà (rien n'est modifié).
  Future<bool> seedIfEmpty() {
    return _db.transaction(() async {
      final existing = await (_db.select(_db.menuItems)..limit(1)).get();
      if (existing.isNotEmpty) return false;
      final now = _clock.now();
      final outbox = OutboxRecorder(_db, _clock);
      for (final (index, (name, viaKitchen, items)) in catalog.indexed) {
        final category = await _db
            .into(_db.menuCategories)
            .insertReturning(
              MenuCategoriesCompanion.insert(
                id: _ids.newId(),
                name: name,
                sortOrder: Value(index),
                createdAt: now,
                updatedAt: now,
                originDeviceId: _deviceId,
              ),
            );
        await outbox.record(
          table: _db.menuCategories.actualTableName,
          entityId: category.id,
          operation: SyncOperation.upsert,
          payload: category.toJson(),
        );
        for (final (itemName, price) in items) {
          final item = await _db
              .into(_db.menuItems)
              .insertReturning(
                MenuItemsCompanion.insert(
                  id: _ids.newId(),
                  categoryId: category.id,
                  name: itemName,
                  priceXaf: price,
                  sendToKitchen: Value(viaKitchen),
                  createdAt: now,
                  updatedAt: now,
                  originDeviceId: _deviceId,
                ),
              );
          await outbox.record(
            table: _db.menuItems.actualTableName,
            entityId: item.id,
            operation: SyncOperation.upsert,
            payload: item.toJson(),
          );
        }
      }
      final hasTables = await (_db.select(_db.diningTables)..limit(1)).get();
      if (hasTables.isEmpty) {
        for (var n = 1; n <= tableCount; n++) {
          final table = await _db
              .into(_db.diningTables)
              .insertReturning(
                DiningTablesCompanion.insert(
                  id: _ids.newId(),
                  label: 'Table $n',
                  createdAt: now,
                  updatedAt: now,
                  originDeviceId: _deviceId,
                ),
              );
          await outbox.record(
            table: _db.diningTables.actualTableName,
            entityId: table.id,
            operation: SyncOperation.upsert,
            payload: table.toJson(),
          );
        }
      }
      return true;
    });
  }
}
