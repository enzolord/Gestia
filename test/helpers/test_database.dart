import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:gestia/core/database/app_database.dart';

/// Base SQLite en mémoire, schéma complet, pour les tests.
AppDatabase createTestDatabase() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  return AppDatabase(NativeDatabase.memory());
}
