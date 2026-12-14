import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/database/backup/database_backup_service.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Ouvre la base locale (Android, Windows, Linux, macOS).
///
/// Sauvegarde le fichier avant une éventuelle migration, puis l'ouvre dans
/// un isolate dédié pour ne jamais bloquer l'interface de caisse.
QueryExecutor openGestiaConnection({String name = 'gestia'}) {
  return LazyDatabase(() async {
    final dir = await getApplicationSupportDirectory();
    final file = File(p.join(dir.path, '$name.sqlite'));
    DatabaseBackupService(
      backupDirectory: Directory(
        p.join(dir.path, name == 'gestia' ? 'backups' : 'backups_$name'),
      ),
    ).backupIfMigrationPending(file, AppDatabase.latestSchemaVersion);
    return NativeDatabase.createInBackground(
      file,
      setup: (db) => db.execute('PRAGMA journal_mode = WAL'),
    );
  });
}
