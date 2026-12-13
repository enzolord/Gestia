import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/database/backup/database_backup_service.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

void main() {
  late Directory tmp;
  late File dbFile;
  late FixedClock clock;
  late DatabaseBackupService service;

  void createDatabase({required int version, required String marker}) {
    sqlite3.open(dbFile.path)
      ..execute('CREATE TABLE IF NOT EXISTS t (v TEXT)')
      ..execute('DELETE FROM t')
      ..execute('INSERT INTO t VALUES (?)', [marker])
      ..userVersion = version
      ..close();
  }

  String readMarker() {
    final db = sqlite3.open(dbFile.path);
    try {
      return db.select('SELECT v FROM t').single['v'] as String;
    } finally {
      db.close();
    }
  }

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('gestia_backup_');
    dbFile = File(p.join(tmp.path, 'gestia.sqlite'));
    clock = FixedClock(DateTime.utc(2026, 12, 13, 9));
    service = DatabaseBackupService(
      backupDirectory: Directory(p.join(tmp.path, 'backups')),
      keep: 2,
      clock: clock,
    );
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  test('ne sauvegarde pas une base inexistante (premier lancement)', () {
    expect(service.backupIfMigrationPending(dbFile, 2), isNull);
  });

  test('ne sauvegarde pas une base déjà à jour', () {
    createDatabase(version: 2, marker: 'a');
    expect(service.backupIfMigrationPending(dbFile, 2), isNull);
  });

  test('sauvegarde avant migration puis restaure (retour arrière)', () {
    createDatabase(version: 1, marker: 'avant');

    final backup = service.backupIfMigrationPending(dbFile, 2);
    expect(backup, isNotNull);
    expect(backup!.path, contains('v1-avant-v2'));

    // Simule une migration ratée qui a abîmé les données.
    createDatabase(version: 2, marker: 'corrompu');
    service.restore(backup, dbFile);

    expect(readMarker(), 'avant');
    expect(service.readSchemaVersion(dbFile), 1);
  });

  test('ne conserve que les N sauvegardes les plus récentes', () {
    createDatabase(version: 1, marker: 'x');
    for (var i = 0; i < 4; i++) {
      clock.current = clock.current.add(const Duration(minutes: 1));
      service.backup(dbFile, label: 'manuel');
    }
    final backups = service.listBackups();
    expect(backups, hasLength(2));
    expect(backups.first.path, contains('09-04'));
  });
}
