import 'dart:io';

import 'package:gestia/core/time/clock.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

/// Sauvegarde et restauration du fichier SQLite (plateformes natives).
///
/// Une sauvegarde est faite automatiquement avant toute migration de
/// schéma. Le « retour arrière » d'une migration consiste à restaurer
/// cette sauvegarde : plus fiable que des scripts `down` en SQLite.
class DatabaseBackupService {
  DatabaseBackupService({
    required this.backupDirectory,
    this.keep = 10,
    this._clock = const SystemClock(),
  });

  final Directory backupDirectory;

  /// Nombre de sauvegardes conservées ; les plus anciennes sont supprimées.
  final int keep;
  final Clock _clock;

  /// Version du schéma stockée dans le fichier, ou `null` s'il n'existe pas.
  int? readSchemaVersion(File database) {
    if (!database.existsSync()) return null;
    final db = sqlite3.open(database.path, mode: OpenMode.readOnly);
    try {
      return db.userVersion;
    } finally {
      db.close();
    }
  }

  /// Sauvegarde la base si elle va être migrée vers [targetVersion].
  File? backupIfMigrationPending(File database, int targetVersion) {
    final current = readSchemaVersion(database);
    if (current == null || current == 0 || current >= targetVersion) {
      return null;
    }
    return backup(database, label: 'v$current-avant-v$targetVersion');
  }

  /// Copie cohérente de la base via `VACUUM INTO` (inclut le contenu WAL).
  File backup(File database, {required String label}) {
    backupDirectory.createSync(recursive: true);
    final stamp = _clock.now().toIso8601String().replaceAll(
      RegExp('[:.]'),
      '-',
    );
    final target = File(
      p.join(backupDirectory.path, 'gestia_${stamp}_$label.sqlite'),
    );
    final db = sqlite3.open(database.path);
    try {
      db.execute('VACUUM INTO ?', [target.path]);
    } finally {
      db.close();
    }
    _prune();
    return target;
  }

  /// Remplace la base par [backup]. La base doit être fermée.
  void restore(File backup, File database) {
    for (final suffix in ['-wal', '-shm']) {
      final f = File('${database.path}$suffix');
      if (f.existsSync()) f.deleteSync();
    }
    backup.copySync(database.path);
  }

  /// Sauvegardes disponibles, de la plus récente à la plus ancienne.
  List<File> listBackups() {
    if (!backupDirectory.existsSync()) return const [];
    final files =
        backupDirectory
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.sqlite'))
            .toList()
          ..sort((a, b) => b.path.compareTo(a.path));
    return files;
  }

  void _prune() {
    for (final old in listBackups().skip(keep)) {
      old.deleteSync();
    }
  }
}
