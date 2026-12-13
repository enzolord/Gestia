import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/audit/data/audit_log.dart';
import 'package:gestia/features/audit/domain/audit_action.dart';
import 'package:gestia/features/audit/domain/audit_chain.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late AuditLog log;

  setUp(() {
    db = createTestDatabase();
    clock = FixedClock(DateTime.utc(2026, 12, 13, 12));
    log = AuditLog(
      db: db,
      ids: const UuidV7Generator(),
      clock: clock,
      deviceId: 'device-1',
    );
  });

  tearDown(() => db.close());

  Future<void> recordThree() async {
    for (var i = 1; i <= 3; i++) {
      clock.current = clock.current.add(const Duration(minutes: 1));
      await log.record(
        AuditAction.orderCancelled,
        entityId: 'order-$i',
        amountXaf: 1000 * i,
        reason: 'Erreur de saisie',
        details: {'ticketNumber': 'C1-000$i', 'lines': i},
      );
    }
  }

  test('chaîne chaque entrée à la précédente', () async {
    await recordThree();
    final rows = await (db.select(
      db.auditEntries,
    )..orderBy([(e) => OrderingTerm.asc(e.sequence)])).get();
    expect(rows.map((r) => r.sequence), [1, 2, 3]);
    expect(rows.first.previousHash, genesisHash);
    expect(rows[1].previousHash, rows[0].hash);
    expect(rows[2].previousHash, rows[1].hash);
    final verification = await log.verify();
    expect(verification.isIntact, isTrue);
    expect(verification.entryCount, 3);
  });

  test('inscrit chaque entrée au journal de synchronisation', () async {
    await recordThree();
    final outbox = await db.select(db.syncOutbox).get();
    expect(outbox.where((e) => e.entityTable == 'audit_entries'), hasLength(3));
  });

  test('SQLite refuse la modification et la suppression', () async {
    await recordThree();
    await expectLater(
      db.customStatement('UPDATE audit_entries SET amount_xaf = 1'),
      throwsA(anything),
    );
    await expectLater(
      db.customStatement('DELETE FROM audit_entries WHERE sequence = 2'),
      throwsA(anything),
    );
    expect(await db.select(db.auditEntries).get(), hasLength(3));
  });

  test('détecte une entrée modifiée en contournant les déclencheurs', () async {
    await recordThree();
    await db.customStatement('DROP TRIGGER trg_audit_entries_no_update');
    await db.customStatement(
      'UPDATE audit_entries SET amount_xaf = 1 WHERE sequence = 2',
    );
    final verification = await log.verify();
    expect(verification.isIntact, isFalse);
    expect(verification.breaks.single.sequence, 2);
    expect(verification.breaks.single.reason, 'contenu modifié');
  });

  test('détecte une entrée supprimée', () async {
    await recordThree();
    await db.customStatement('DROP TRIGGER trg_audit_entries_no_delete');
    await db.customStatement('DELETE FROM audit_entries WHERE sequence = 2');
    final verification = await log.verify();
    expect(verification.breaks.single.sequence, 3);
    expect(verification.breaks.single.reason, contains('manquante'));
  });

  test('une chaîne par appareil', () async {
    await recordThree();
    final other = AuditLog(
      db: db,
      ids: const UuidV7Generator(),
      clock: clock,
      deviceId: 'device-2',
    );
    final row = await other.record(AuditAction.discountGranted, amountXaf: 500);
    expect(row.sequence, 1);
    expect(row.previousHash, genesisHash);
    expect((await log.verify()).isIntact, isTrue);
  });
}
