import 'package:drift/drift.dart';
import 'package:gestia/core/database/tables/sync_columns.dart';
import 'package:gestia/features/audit/domain/audit_action.dart';

/// Journal d'audit des actions sensibles (v7), en ajout seul.
///
/// Une chaîne d'empreintes SHA-256 par appareil (`sequence` continue,
/// `previousHash` = empreinte de l'entrée précédente). Des déclencheurs
/// SQLite refusent toute modification ou suppression.
@DataClassName('AuditEntryRow')
class AuditEntries extends Table with SyncColumns {
  IntColumn get sequence => integer()();
  TextColumn get action => textEnum<AuditAction>()();
  TextColumn get entityTable => text().nullable()();
  TextColumn get entityId => text().nullable()();
  TextColumn get staffId => text().nullable()();
  IntColumn get amountXaf => integer().nullable()();
  TextColumn get reason => text().nullable()();

  /// Détails en JSON (ex. numéro de ticket, nombre de points).
  TextColumn get details => text().withDefault(const Constant('{}'))();
  TextColumn get previousHash => text()();
  TextColumn get hash => text()();
}
