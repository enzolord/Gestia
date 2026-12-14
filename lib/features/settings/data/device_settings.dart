import 'package:drift/drift.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/audit/data/audit_log.dart';
import 'package:gestia/features/audit/domain/audit_action.dart';
import 'package:gestia/features/pos/data/drift_pos_repository.dart';
import 'package:gestia/features/staff/data/staff_directory.dart';
import 'package:gestia/features/staff/domain/staff_authorization.dart';

/// Réglages propres à cet appareil (non synchronisés) : préfixe des tickets
/// et verrouillage automatique de la session.
///
/// Chaque modification est réservée aux responsables et inscrite au journal
/// d'audit.
class DeviceSettings {
  DeviceSettings({
    required this._db,
    required this._ids,
    required this._clock,
    required this._deviceId,
  });

  final AppDatabase _db;
  final IdGenerator _ids;
  final Clock _clock;
  final String _deviceId;

  static const autoLockKey = 'staff_auto_lock_minutes';

  /// Délais proposés pour le verrouillage automatique (0 : jamais).
  static const autoLockChoices = [0, 1, 2, 5, 10, 15, 30];

  late final _staff = StaffDirectory(
    db: _db,
    ids: _ids,
    clock: _clock,
    deviceId: _deviceId,
  );

  late final _audit = AuditLog(
    db: _db,
    ids: _ids,
    clock: _clock,
    deviceId: _deviceId,
  );

  /// Préfixe des tickets de cet appareil (`C1` par défaut). Il préfixe aussi
  /// les séries de factures (`F`), d'avoirs (`A`), de Z (`Z`) et de
  /// réservations (`R`).
  Future<String> ticketPrefix() async =>
      await _get(DriftPosRepository.ticketPrefixKey) ??
      DriftPosRepository.defaultTicketPrefix;

  /// Message d'erreur pour [prefix], ou `null` s'il est valable : une
  /// lettre puis jusqu'à 3 lettres ou chiffres (`C1`, `BAR`, `T2`).
  static String? validatePrefix(String prefix) {
    final p = prefix.trim().toUpperCase();
    if (p.isEmpty) return 'Indiquez un préfixe.';
    if (!RegExp(r'^[A-Z][A-Z0-9]{0,3}$').hasMatch(p)) {
      return 'Une lettre puis 3 lettres ou chiffres au plus (ex. C2, BAR).';
    }
    return null;
  }

  /// Change le préfixe des tickets. Refusé si un autre appareil l'utilise
  /// déjà : les numéros doivent rester uniques hors ligne. La numérotation
  /// continue ; les nouvelles factures, avoirs et Z démarrent une nouvelle
  /// série, les anciennes restent intactes.
  Future<String> setTicketPrefix(
    String prefix, {
    required String actorId,
  }) async {
    final error = validatePrefix(prefix);
    if (error != null) throw AuthorizationException(error);
    final value = prefix.trim().toUpperCase();
    return await _db.transaction(() async {
      await _staff.require(
        actorId,
        StaffPermissions.settings,
        action: 'Réglages de l’appareil',
      );
      final before = await ticketPrefix();
      if (before == value) return value;
      final usedElsewhere =
          await (_db.select(_db.orders)
                ..where(
                  (o) =>
                      o.ticketNumber.like('$value-%') &
                      o.originDeviceId.equals(_deviceId).not(),
                )
                ..limit(1))
              .getSingleOrNull();
      if (usedElsewhere != null) {
        throw AuthorizationException(
          'Le préfixe $value est déjà utilisé par un autre appareil.',
        );
      }
      await _set(DriftPosRepository.ticketPrefixKey, value);
      await _audit.record(
        AuditAction.deviceSettingChanged,
        staffId: actorId,
        details: {'setting': 'ticketPrefix', 'before': before, 'after': value},
      );
      return value;
    });
  }

  /// Minutes d'inactivité avant verrouillage (0 : jamais, par défaut).
  Future<int> autoLockMinutes() async =>
      int.tryParse(await _get(autoLockKey) ?? '') ?? 0;

  Future<void> setAutoLockMinutes(
    int minutes, {
    required String actorId,
  }) async {
    if (!autoLockChoices.contains(minutes)) {
      throw const AuthorizationException('Délai non proposé.');
    }
    await _db.transaction(() async {
      await _staff.require(
        actorId,
        StaffPermissions.settings,
        action: 'Réglages de l’appareil',
      );
      final before = await autoLockMinutes();
      if (before == minutes) return;
      await _set(autoLockKey, '$minutes');
      await _audit.record(
        AuditAction.deviceSettingChanged,
        staffId: actorId,
        details: {'setting': 'autoLock', 'before': before, 'after': minutes},
      );
    });
  }

  Future<String?> _get(String key) async => (await (_db.select(
    _db.localSettings,
  )..where((s) => s.key.equals(key))).getSingleOrNull())?.value;

  Future<void> _set(String key, String value) => _db
      .into(_db.localSettings)
      .insertOnConflictUpdate(
        LocalSettingsCompanion.insert(key: key, value: value),
      );
}
