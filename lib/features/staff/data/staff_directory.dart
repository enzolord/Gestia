import 'package:drift/drift.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/database/outbox_recorder.dart';
import 'package:gestia/core/database/tables/system_tables.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/audit/data/audit_log.dart';
import 'package:gestia/features/audit/domain/audit_action.dart';
import 'package:gestia/features/staff/domain/pin_hasher.dart';
import 'package:gestia/features/staff/domain/pin_lockout.dart';
import 'package:gestia/features/staff/domain/staff_authorization.dart';
import 'package:gestia/features/staff/domain/staff_role.dart';
import 'package:meta/meta.dart';

/// Code PIN refusé : erroné ou compte verrouillé. Le message s'affiche tel
/// quel.
@immutable
class PinRejectedException extends AuthorizationException {
  const PinRejectedException(super.message, {this.lockedUntil});

  /// Fin du verrouillage, si le compte est verrouillé.
  final DateTime? lockedUntil;
}

/// Personnel : comptes, rôles, codes PIN et contrôle des droits.
///
/// Chaque modification passe par un membre connecté autorisé (`actorId`),
/// est synchronisée avec les autres appareils et inscrite au journal
/// d'audit. Le PIN est haché (voir [PinHasher]) ; le compteur d'échecs reste
/// propre à l'appareil.
class StaffDirectory {
  StaffDirectory({
    required this._db,
    required this._ids,
    required this._clock,
    required this._deviceId,
    this._hasher = const PinHasher(),
  });

  final AppDatabase _db;
  final IdGenerator _ids;
  final Clock _clock;
  final String _deviceId;
  final PinHasher _hasher;

  static const _lockoutKeyPrefix = 'staff_pin_lockout:';

  late final _audit = AuditLog(
    db: _db,
    ids: _ids,
    clock: _clock,
    deviceId: _deviceId,
  );

  OutboxRecorder get _outbox => OutboxRecorder(_db, _clock);

  // --- Lecture -------------------------------------------------------------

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

  /// Tout le personnel, comptes désactivés compris.
  Stream<List<StaffMemberRow>> watchAll() =>
      (_db.select(_db.staffMembers)
            ..where((s) => s.deletedAt.isNull())
            ..orderBy([
              (s) => OrderingTerm.desc(s.isActive),
              (s) => OrderingTerm.asc(s.displayName),
            ]))
          .watch();

  /// Comptes actifs qui peuvent se connecter (PIN défini).
  Stream<List<StaffMemberRow>> watchSignInAccounts() =>
      _signInAccounts().watch();

  SimpleSelectStatement<$StaffMembersTable, StaffMemberRow> _signInAccounts() =>
      _db.select(_db.staffMembers)
        ..where(
          (s) => s.deletedAt.isNull() & s.isActive & s.pinHash.like('pbkdf2-%'),
        )
        ..orderBy([(s) => OrderingTerm.asc(s.displayName)]);

  Future<StaffMemberRow?> find(String staffId) =>
      (_db.select(_db.staffMembers)
            ..where((s) => s.id.equals(staffId) & s.deletedAt.isNull()))
          .getSingleOrNull();

  /// Membre actif ayant l'un des [roles], sinon [AuthorizationException].
  Future<StaffMemberRow> require(
    String staffId,
    Set<StaffRole> roles, {
    required String action,
  }) async {
    final staff = await find(staffId);
    if (staff == null || !staff.isActive || !roles.contains(staff.role)) {
      final allowed = [for (final r in roles) r.label].join(', ');
      throw AuthorizationException('$action : réservé à $allowed.');
    }
    return staff;
  }

  // --- Premier lancement ---------------------------------------------------

  /// Crée le compte du propriétaire avec son PIN au premier lancement, ou
  /// donne un PIN au propriétaire créé avant le module Personnel. Refusé dès
  /// qu'un compte peut déjà se connecter.
  Future<StaffMemberRow> setupOwner(String displayName, String pin) async {
    _checkPin(pin);
    return await _db.transaction(() async {
      final accounts = await _signInAccounts().get();
      if (accounts.isNotEmpty) {
        throw const AuthorizationException(
          'Le compte du propriétaire existe déjà : connectez-vous.',
        );
      }
      final existing = await _activeOwners();
      if (existing.isEmpty) {
        final owner = await _insert(
          displayName,
          StaffRole.owner,
          _hasher.hash(pin),
        );
        await _audit.record(
          AuditAction.staffCreated,
          entityTable: _db.staffMembers.actualTableName,
          entityId: owner.id,
          staffId: owner.id,
          details: {'name': owner.displayName, 'role': 'owner', 'pin': true},
        );
        return owner;
      }
      final owner = existing.first;
      final name = displayName.trim();
      final updated = await _write(
        owner,
        StaffMembersCompanion(
          displayName: name.isEmpty ? const Value.absent() : Value(name),
          pinHash: Value(_hasher.hash(pin)),
        ),
      );
      await _audit.record(
        AuditAction.staffPinChanged,
        entityTable: _db.staffMembers.actualTableName,
        entityId: owner.id,
        staffId: owner.id,
        details: {'name': updated.displayName},
      );
      return updated;
    });
  }

  // --- Création et modification -------------------------------------------

  /// Crée le compte du propriétaire. Refusé si un propriétaire actif existe
  /// déjà.
  Future<StaffMemberRow> createOwner(String displayName, {String? pin}) =>
      createMember(displayName, StaffRole.owner, pin: pin);

  /// Ajoute un membre du personnel, avec ou sans PIN (une femme de chambre
  /// n'a pas besoin de se connecter). Le nom est unique parmi les comptes
  /// actifs du même rôle. Avec [actorId], vérifie que ce membre peut gérer
  /// ce rôle.
  Future<StaffMemberRow> createMember(
    String displayName,
    StaffRole role, {
    String? pin,
    String? actorId,
  }) async {
    final name = _checkName(displayName);
    if (pin != null) _checkPin(pin);
    return await _db.transaction(() async {
      if (actorId != null) await _requireManager(actorId, role);
      if (role == StaffRole.owner && (await _activeOwners()).isNotEmpty) {
        throw const AuthorizationException('Un propriétaire existe déjà.');
      }
      await _checkUniqueName(name, role);
      final row = await _insert(
        name,
        role,
        pin == null ? PinHasher.noPin : _hasher.hash(pin),
      );
      await _audit.record(
        AuditAction.staffCreated,
        entityTable: _db.staffMembers.actualTableName,
        entityId: row.id,
        staffId: actorId,
        details: {'name': name, 'role': role.name, 'pin': pin != null},
      );
      return row;
    });
  }

  /// Renomme un membre ou change son rôle. On ne change pas son propre rôle,
  /// et le propriétaire reste unique.
  Future<StaffMemberRow> updateMember(
    String staffId, {
    required String actorId,
    String? displayName,
    StaffRole? role,
  }) async {
    return await _db.transaction(() async {
      final target = await _requireTarget(staffId);
      final newName = displayName == null
          ? target.displayName
          : _checkName(displayName);
      final newRole = role ?? target.role;
      final actor = await _requireManager(actorId, target.role);
      if (newRole != target.role) {
        if (actor.id == target.id) {
          throw const AuthorizationException(
            'Vous ne pouvez pas changer votre propre rôle.',
          );
        }
        await _requireManager(actorId, newRole);
        if (newRole == StaffRole.owner && (await _activeOwners()).isNotEmpty) {
          throw const AuthorizationException('Un propriétaire existe déjà.');
        }
      }
      if (newName == target.displayName && newRole == target.role) {
        return target;
      }
      if (target.isActive) {
        await _checkUniqueName(newName, newRole, exceptId: target.id);
      }
      final updated = await _write(
        target,
        StaffMembersCompanion(
          displayName: Value(newName),
          role: Value(newRole),
        ),
      );
      await _audit.record(
        AuditAction.staffUpdated,
        entityTable: _db.staffMembers.actualTableName,
        entityId: target.id,
        staffId: actorId,
        details: {
          'before': {'name': target.displayName, 'role': target.role.name},
          'after': {'name': newName, 'role': newRole.name},
        },
      );
      return updated;
    });
  }

  /// Définit ou réinitialise le PIN de [staffId]. Chacun peut changer le
  /// sien ; un responsable peut réinitialiser celui des rôles qu'il gère.
  /// Le verrouillage éventuel est levé.
  Future<StaffMemberRow> setPin(
    String staffId,
    String pin, {
    required String actorId,
  }) async {
    _checkPin(pin);
    return await _db.transaction(() async {
      final target = await _requireTarget(staffId);
      if (actorId != staffId) await _requireManager(actorId, target.role);
      final updated = await _write(
        target,
        StaffMembersCompanion(pinHash: Value(_hasher.hash(pin))),
      );
      await _saveLockout(staffId, const PinLockout());
      await _audit.record(
        AuditAction.staffPinChanged,
        entityTable: _db.staffMembers.actualTableName,
        entityId: staffId,
        staffId: actorId,
        details: {'name': target.displayName, 'self': actorId == staffId},
      );
      return updated;
    });
  }

  /// Désactive ou réactive un compte. Un compte désactivé ne peut plus se
  /// connecter ni autoriser d'action, mais son historique est conservé.
  Future<StaffMemberRow> setActive(
    String staffId, {
    required bool active,
    required String actorId,
  }) {
    return _db.transaction(() async {
      final target = await _requireTarget(staffId);
      await _requireManager(actorId, target.role);
      if (target.isActive == active) return target;
      if (!active && actorId == staffId) {
        throw const AuthorizationException(
          'Vous ne pouvez pas désactiver votre propre compte.',
        );
      }
      if (!active && target.role == StaffRole.owner) {
        throw const AuthorizationException(
          'Le compte du propriétaire ne peut pas être désactivé.',
        );
      }
      if (active) {
        if (target.role == StaffRole.owner &&
            (await _activeOwners()).isNotEmpty) {
          throw const AuthorizationException('Un propriétaire existe déjà.');
        }
        await _checkUniqueName(target.displayName, target.role);
      }
      final updated = await _write(
        target,
        StaffMembersCompanion(isActive: Value(active)),
      );
      await _audit.record(
        active ? AuditAction.staffReactivated : AuditAction.staffDeactivated,
        entityTable: _db.staffMembers.actualTableName,
        entityId: staffId,
        staffId: actorId,
        details: {'name': target.displayName, 'role': target.role.name},
      );
      return updated;
    });
  }

  // --- Code PIN ------------------------------------------------------------

  /// Vérifie le PIN de [staffId] et renvoie le membre. En cas d'échec, lève
  /// [PinRejectedException] (essais restants ou fin du verrouillage).
  ///
  /// [signIn] inscrit la connexion au journal d'audit ; une simple
  /// validation d'action ne l'est pas (l'action porte déjà son auteur).
  Future<StaffMemberRow> verifyPin(
    String staffId,
    String pin, {
    bool signIn = false,
  }) async {
    // Le compteur d'échecs doit être enregistré : l'erreur est levée hors de
    // la transaction pour ne pas l'annuler.
    final (staff, error) = await _db.transaction(() async {
      final staff = await find(staffId);
      if (staff == null ||
          !staff.isActive ||
          !PinHasher.hasPin(staff.pinHash)) {
        return (
          null,
          const PinRejectedException('Ce compte ne peut pas se connecter.'),
        );
      }
      final now = _clock.now();
      final lockout = await lockoutOf(staffId);
      if (lockout.isLocked(now)) {
        return (
          null,
          PinRejectedException(
            _lockedMessage(lockout.lockedUntil!, now),
            lockedUntil: lockout.lockedUntil,
          ),
        );
      }
      if (!_hasher.verify(pin, staff.pinHash)) {
        final next = lockout.registerFailure(now);
        await _saveLockout(staffId, next);
        if (next.isLocked(now)) {
          await _audit.record(
            AuditAction.staffPinLocked,
            entityTable: _db.staffMembers.actualTableName,
            entityId: staffId,
            staffId: staffId,
            details: {
              'failures': next.failures,
              'lockedUntil': next.lockedUntil!.toUtc().toIso8601String(),
            },
          );
          return (
            null,
            PinRejectedException(
              'Code PIN erroné. ${_lockedMessage(next.lockedUntil!, now)}',
              lockedUntil: next.lockedUntil,
            ),
          );
        }
        final left = next.remainingAttempts;
        return (
          null,
          PinRejectedException(
            'Code PIN erroné. $left essai${left > 1 ? 's' : ''} avant '
            'verrouillage.',
          ),
        );
      }
      if (lockout.failures > 0) {
        await _saveLockout(staffId, const PinLockout());
      }
      if (signIn) {
        await _audit.record(
          AuditAction.staffSignedIn,
          entityTable: _db.staffMembers.actualTableName,
          entityId: staffId,
          staffId: staffId,
        );
      }
      return (staff, null);
    });
    if (error != null) throw error;
    return staff!;
  }

  /// État du compteur d'échecs de [staffId] sur cet appareil.
  Future<PinLockout> lockoutOf(String staffId) async {
    final row =
        await (_db.select(_db.localSettings)
              ..where((s) => s.key.equals('$_lockoutKeyPrefix$staffId')))
            .getSingleOrNull();
    return row == null ? const PinLockout() : PinLockout.fromJson(row.value);
  }

  // --- Interne -------------------------------------------------------------

  String _lockedMessage(DateTime until, DateTime now) {
    final minutes = (until.difference(now).inSeconds / 60).ceil();
    return 'Compte verrouillé pendant $minutes min. Un responsable peut '
        'réinitialiser le code.';
  }

  Future<void> _saveLockout(String staffId, PinLockout lockout) => _db
      .into(_db.localSettings)
      .insertOnConflictUpdate(
        LocalSettingsCompanion.insert(
          key: '$_lockoutKeyPrefix$staffId',
          value: lockout.toJson(),
        ),
      );

  String _checkName(String displayName) {
    final name = displayName.trim();
    if (name.isEmpty) throw const AuthorizationException('Indiquez le nom.');
    if (name.length > 80) {
      throw const AuthorizationException('Nom trop long (80 caractères).');
    }
    return name;
  }

  void _checkPin(String pin) {
    final error = PinPolicy.validate(pin);
    if (error != null) throw AuthorizationException(error);
  }

  Future<List<StaffMemberRow>> _activeOwners() =>
      (_db.select(_db.staffMembers)..where(
            (s) =>
                s.deletedAt.isNull() &
                s.isActive &
                s.role.equals(StaffRole.owner.name),
          ))
          .get();

  Future<void> _checkUniqueName(
    String name,
    StaffRole role, {
    String? exceptId,
  }) async {
    final existing =
        await (_db.select(_db.staffMembers)..where(
              (s) =>
                  s.deletedAt.isNull() &
                  s.isActive &
                  s.role.equals(role.name) &
                  s.displayName.equals(name),
            ))
            .get();
    if (existing.any((s) => s.id != exceptId)) {
      throw AuthorizationException('$name existe déjà.');
    }
  }

  Future<StaffMemberRow> _requireTarget(String staffId) async {
    final target = await find(staffId);
    if (target == null) {
      throw const AuthorizationException('Membre introuvable.');
    }
    return target;
  }

  /// [actorId] doit être un responsable actif qui gère [role].
  Future<StaffMemberRow> _requireManager(String actorId, StaffRole role) async {
    final actor = await require(
      actorId,
      StaffPermissions.manageStaff,
      action: 'Gestion du personnel',
    );
    if (!StaffPermissions.manageableBy(actor.role).contains(role)) {
      throw AuthorizationException(
        'Seul le propriétaire gère les comptes « ${role.label} ».',
      );
    }
    return actor;
  }

  Future<StaffMemberRow> _insert(
    String name,
    StaffRole role,
    String pinHash,
  ) async {
    final now = _clock.now();
    final row = await _db
        .into(_db.staffMembers)
        .insertReturning(
          StaffMembersCompanion.insert(
            id: _ids.newId(),
            displayName: name.trim(),
            role: role,
            pinHash: pinHash,
            createdAt: now,
            updatedAt: now,
            originDeviceId: _deviceId,
          ),
        );
    await _record(row);
    return row;
  }

  Future<StaffMemberRow> _write(
    StaffMemberRow target,
    StaffMembersCompanion changes,
  ) async {
    final rows =
        await (_db.update(_db.staffMembers)
              ..where((s) => s.id.equals(target.id)))
            .writeReturning(changes.copyWith(updatedAt: Value(_clock.now())));
    await _record(rows.single);
    return rows.single;
  }

  Future<void> _record(StaffMemberRow row) => _outbox.record(
    table: _db.staffMembers.actualTableName,
    entityId: row.id,
    operation: SyncOperation.upsert,
    payload: row.toJson(),
  );
}
