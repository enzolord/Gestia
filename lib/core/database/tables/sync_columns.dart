import 'package:drift/drift.dart';

/// Colonnes communes à toute entité synchronisée entre appareils.
///
/// - `id` : UUID v7 généré sur l'appareil.
/// - `updatedAt` : sert à résoudre les conflits (dernier écrit gagne en V1).
/// - `deletedAt` : suppression logique, pour propager les suppressions.
/// - `originDeviceId` : appareil qui a créé la ligne (traçabilité, audit).
mixin SyncColumns on Table {
  TextColumn get id => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originDeviceId => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
