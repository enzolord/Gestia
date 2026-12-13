import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/database/outbox_recorder.dart';
import 'package:gestia/core/database/tables/system_tables.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/audit/domain/audit_action.dart';
import 'package:gestia/features/audit/domain/audit_chain.dart';

/// Écriture et vérification du journal d'audit inaltérable.
///
/// [record] s'appelle dans la transaction de l'action journalisée : l'action
/// et sa trace sont validées ou annulées ensemble.
class AuditLog {
  AuditLog({
    required this._db,
    required this._ids,
    required this._clock,
    required this._deviceId,
  });

  final AppDatabase _db;
  final IdGenerator _ids;
  final Clock _clock;
  final String _deviceId;

  OutboxRecorder get _outbox => OutboxRecorder(_db, _clock);

  Future<AuditEntryRow> record(
    AuditAction action, {
    String? entityTable,
    String? entityId,
    String? staffId,
    int? amountXaf,
    String? reason,
    Map<String, Object?> details = const {},
  }) {
    return _db.transaction(() async {
      final t = _db.auditEntries;
      final last =
          await (_db.select(t)
                ..where((e) => e.originDeviceId.equals(_deviceId))
                ..orderBy([(e) => OrderingTerm.desc(e.sequence)])
                ..limit(1))
              .getSingleOrNull();
      final now = _clock.now();
      final sealed = AuditRecord(
        deviceId: _deviceId,
        sequence: (last?.sequence ?? 0) + 1,
        action: action.name,
        createdAt: now,
        previousHash: last?.hash ?? genesisHash,
        entityTable: entityTable,
        entityId: entityId,
        staffId: staffId,
        amountXaf: amountXaf,
        reason: reason,
        details: details,
      );
      final row = await _db
          .into(t)
          .insertReturning(
            AuditEntriesCompanion.insert(
              id: _ids.newId(),
              sequence: sealed.sequence,
              action: action,
              entityTable: Value(entityTable),
              entityId: Value(entityId),
              staffId: Value(staffId),
              amountXaf: Value(amountXaf),
              reason: Value(reason),
              details: Value(canonicalJson(details)),
              previousHash: sealed.previousHash,
              hash: sealed.computeHash(),
              createdAt: now,
              updatedAt: now,
              originDeviceId: _deviceId,
            ),
          );
      await _outbox.record(
        table: t.actualTableName,
        entityId: row.id,
        operation: SyncOperation.upsert,
        payload: row.toJson(),
      );
      return row;
    });
  }

  /// Entrées les plus récentes, tous appareils confondus.
  Stream<List<AuditEntryRow>> watchRecent({int limit = 200}) =>
      (_db.select(_db.auditEntries)
            ..orderBy([(e) => OrderingTerm.desc(e.createdAt)])
            ..limit(limit))
          .watch();

  /// Recalcule toutes les empreintes et signale chaque rupture.
  Future<AuditVerification> verify() async {
    final rows = await _db.select(_db.auditEntries).get();
    return AuditChainVerifier.verify(rows.map(toSealed));
  }

  static SealedAuditRecord toSealed(AuditEntryRow row) => SealedAuditRecord(
    AuditRecord(
      deviceId: row.originDeviceId,
      sequence: row.sequence,
      action: row.action.name,
      createdAt: row.createdAt,
      previousHash: row.previousHash,
      entityTable: row.entityTable,
      entityId: row.entityId,
      staffId: row.staffId,
      amountXaf: row.amountXaf,
      reason: row.reason,
      details: (jsonDecode(row.details) as Map).cast<String, Object?>(),
    ),
    row.hash,
  );
}
