import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/database/tables/system_tables.dart';
import 'package:gestia/core/time/clock.dart';

/// Inscrit une modification dans le journal de synchronisation.
///
/// À appeler dans la même transaction que l'écriture métier.
class OutboxRecorder {
  const OutboxRecorder(this._db, this._clock);

  final AppDatabase _db;
  final Clock _clock;

  Future<void> record({
    required String table,
    required String entityId,
    required SyncOperation operation,
    required Map<String, Object?> payload,
    String? originDeviceId,
  }) {
    return _db
        .into(_db.syncOutbox)
        .insert(
          SyncOutboxCompanion.insert(
            entityTable: table,
            entityId: entityId,
            operation: operation,
            payload: jsonEncode(payload),
            createdAt: _clock.now(),
            originDeviceId: Value(originDeviceId),
          ),
        );
  }

  /// Modifications faites sur cet appareil et pas encore confirmées par le
  /// serveur local (les entrées relayées pour d'autres appareils sont
  /// exclues).
  Future<List<OutboxEntry>> pending({int limit = 500}) {
    return (_db.select(_db.syncOutbox)
          ..where((t) => t.syncedAt.isNull() & t.originDeviceId.isNull())
          ..orderBy([(t) => OrderingTerm.asc(t.seq)])
          ..limit(limit))
        .get();
  }

  /// Nombre de modifications en attente, mis à jour en direct.
  Stream<int> watchPendingCount() {
    final count = _db.syncOutbox.seq.count();
    return (_db.selectOnly(_db.syncOutbox)
          ..addColumns([count])
          ..where(
            _db.syncOutbox.syncedAt.isNull() &
                _db.syncOutbox.originDeviceId.isNull(),
          ))
        .map((row) => row.read(count) ?? 0)
        .watchSingle();
  }

  /// Vrai si une modification locale de cette entité attend encore
  /// l'accusé de réception du serveur.
  Future<bool> hasPending(String table, String entityId) async {
    final row =
        await (_db.select(_db.syncOutbox)
              ..where(
                (t) =>
                    t.syncedAt.isNull() &
                    t.originDeviceId.isNull() &
                    t.entityTable.equals(table) &
                    t.entityId.equals(entityId),
              )
              ..limit(1))
            .getSingleOrNull();
    return row != null;
  }

  /// Journal à partir de [afterSeq] (exclu) : sert à la caisse serveur pour
  /// rattraper puis alimenter en direct chaque appareil connecté.
  Future<List<OutboxEntry>> entriesAfter(int afterSeq, {int limit = 200}) {
    return (_db.select(_db.syncOutbox)
          ..where((t) => t.seq.isBiggerThanValue(afterSeq))
          ..orderBy([(t) => OrderingTerm.asc(t.seq)])
          ..limit(limit))
        .get();
  }

  Future<void> markSynced(Iterable<int> seqs) {
    return (_db.update(_db.syncOutbox)..where((t) => t.seq.isIn(seqs))).write(
      SyncOutboxCompanion(syncedAt: Value(_clock.now())),
    );
  }
}
