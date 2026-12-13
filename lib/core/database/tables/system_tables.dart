import 'package:drift/drift.dart';
import 'package:gestia/core/database/tables/sync_columns.dart';

/// Rôle d'un appareil sur le réseau local du restaurant.
enum DeviceRole { posServer, pos, kitchen, mobile }

/// Opération enregistrée dans le journal de synchronisation.
enum SyncOperation { upsert, delete }

/// Réglages locaux à l'appareil (jamais synchronisés), ex. `device_id`.
@DataClassName('LocalSetting')
class LocalSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

/// Appareils connus du restaurant (caisse serveur, caisses, écrans cuisine).
class Devices extends Table with SyncColumns {
  TextColumn get name => text().withLength(min: 1, max: 80)();
  TextColumn get role => textEnum<DeviceRole>()();
  DateTimeColumn get lastSeenAt => dateTime().nullable()();
}

/// Journal des modifications locales à envoyer aux autres appareils.
///
/// Écrit dans la même transaction que la modification métier (pattern
/// « transactional outbox ») : aucune vente ne peut être perdue entre
/// l'écriture locale et la synchro.
@DataClassName('OutboxEntry')
class SyncOutbox extends Table {
  IntColumn get seq => integer().autoIncrement()();
  TextColumn get entityTable => text()();
  TextColumn get entityId => text()();
  TextColumn get operation => textEnum<SyncOperation>()();
  TextColumn get payload => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get syncedAt => dateTime().nullable()();
}
