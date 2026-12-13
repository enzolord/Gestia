import 'package:drift/drift.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/database/outbox_recorder.dart';
import 'package:gestia/core/database/tables/system_tables.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/staff/domain/staff_authorization.dart';
import 'package:gestia/features/staff/domain/staff_role.dart';

/// Lecture du personnel et contrôle des droits sur les actions sensibles.
///
/// En attendant la connexion par code PIN (module Personnel), l'auteur
/// d'une action sensible est choisi parmi les comptes actifs autorisés.
class StaffDirectory {
  StaffDirectory({
    required this._db,
    required this._ids,
    required this._clock,
    required this._deviceId,
  });

  final AppDatabase _db;
  final IdGenerator _ids;
  final Clock _clock;
  final String _deviceId;

  /// Comptes actifs ayant l'un des [roles].
  Stream<List<StaffMemberRow>> watchWithRoles(Set<StaffRole> roles) =>
      (_db.select(_db.staffMembers)
            ..where(
              (s) =>
                  s.deletedAt.isNull() &
                  s.isActive &
                  s.role.isIn([for (final r in roles) r.name]),
            )
            ..orderBy([(s) => OrderingTerm.asc(s.displayName)]))
          .watch();

  /// Membre actif ayant l'un des [roles], sinon [AuthorizationException].
  Future<StaffMemberRow> require(
    String staffId,
    Set<StaffRole> roles, {
    required String action,
  }) async {
    final staff =
        await (_db.select(_db.staffMembers)..where(
              (s) => s.id.equals(staffId) & s.deletedAt.isNull() & s.isActive,
            ))
            .getSingleOrNull();
    if (staff == null || !roles.contains(staff.role)) {
      final allowed = [for (final r in roles) r.label].join(', ');
      throw AuthorizationException('$action : réservé à $allowed.');
    }
    return staff;
  }

  /// Crée le compte du propriétaire (sans PIN tant que le module Personnel
  /// n'existe pas). Refusé si un propriétaire actif existe déjà.
  Future<StaffMemberRow> createOwner(String displayName) {
    final name = displayName.trim();
    if (name.isEmpty) {
      throw const AuthorizationException('Indiquez le nom du propriétaire.');
    }
    return _db.transaction(() async {
      final existing =
          await (_db.select(_db.staffMembers)..where(
                (s) =>
                    s.deletedAt.isNull() &
                    s.isActive &
                    s.role.equals(StaffRole.owner.name),
              ))
              .get();
      if (existing.isNotEmpty) {
        throw const AuthorizationException('Un propriétaire existe déjà.');
      }
      final now = _clock.now();
      final row = await _db
          .into(_db.staffMembers)
          .insertReturning(
            StaffMembersCompanion.insert(
              id: _ids.newId(),
              displayName: name,
              role: StaffRole.owner,
              pinHash: '!',
              createdAt: now,
              updatedAt: now,
              originDeviceId: _deviceId,
            ),
          );
      await OutboxRecorder(_db, _clock).record(
        table: _db.staffMembers.actualTableName,
        entityId: row.id,
        operation: SyncOperation.upsert,
        payload: row.toJson(),
      );
      return row;
    });
  }

  /// Ajoute un membre du personnel sans PIN (femme de chambre, valet...)
  /// tant que le module Personnel n'existe pas. Le nom doit être unique
  /// parmi les comptes actifs de ce rôle.
  Future<StaffMemberRow> createMember(String displayName, StaffRole role) {
    final name = displayName.trim();
    if (name.isEmpty) {
      throw const AuthorizationException('Indiquez le nom.');
    }
    if (role == StaffRole.owner) return createOwner(name);
    return _db.transaction(() async {
      final existing =
          await (_db.select(_db.staffMembers)..where(
                (s) =>
                    s.deletedAt.isNull() &
                    s.isActive &
                    s.role.equals(role.name) &
                    s.displayName.equals(name),
              ))
              .get();
      if (existing.isNotEmpty) {
        throw AuthorizationException('$name existe déjà.');
      }
      final now = _clock.now();
      final row = await _db
          .into(_db.staffMembers)
          .insertReturning(
            StaffMembersCompanion.insert(
              id: _ids.newId(),
              displayName: name,
              role: role,
              pinHash: '!',
              createdAt: now,
              updatedAt: now,
              originDeviceId: _deviceId,
            ),
          );
      await OutboxRecorder(_db, _clock).record(
        table: _db.staffMembers.actualTableName,
        entityId: row.id,
        operation: SyncOperation.upsert,
        payload: row.toJson(),
      );
      return row;
    });
  }
}
