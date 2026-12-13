import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/ids/id_generator.dart';

/// Identifiant stable de cet appareil, créé au premier lancement.
///
/// Il marque l'origine de chaque ligne (`originDeviceId`) et préfixe les
/// numéros de ticket pour qu'ils restent uniques hors ligne.
class DeviceIdentity {
  const DeviceIdentity(this._db, this._ids);

  static const _key = 'device_id';

  final AppDatabase _db;
  final IdGenerator _ids;

  Future<String> deviceId() async {
    final existing = await (_db.select(
      _db.localSettings,
    )..where((t) => t.key.equals(_key))).getSingleOrNull();
    if (existing != null) return existing.value;

    final id = _ids.newId();
    await _db
        .into(_db.localSettings)
        .insert(LocalSettingsCompanion.insert(key: _key, value: id));
    return id;
  }
}
