import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/audit/data/audit_log.dart';
import 'package:gestia/features/audit/domain/audit_action.dart';
import 'package:gestia/features/staff/data/staff_directory.dart';
import 'package:gestia/features/staff/domain/pin_hasher.dart';
import 'package:gestia/features/staff/domain/staff_authorization.dart';
import 'package:gestia/features/staff/domain/staff_role.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late StaffDirectory staff;
  late AuditLog audit;
  const ids = UuidV7Generator();
  const device = 'device-1';

  setUp(() {
    db = createTestDatabase();
    clock = FixedClock(DateTime.utc(2026, 12, 14, 8));
    staff = StaffDirectory(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: device,
      hasher: const PinHasher(iterations: 10),
    );
    audit = AuditLog(db: db, ids: ids, clock: clock, deviceId: device);
  });

  tearDown(() => db.close());

  Future<List<AuditAction>> actions() async => [
    for (final e in await db.select(db.auditEntries).get()) e.action,
  ];

  group('premier lancement', () {
    test('crée le propriétaire avec son PIN, une seule fois', () async {
      final owner = await staff.setupOwner('Mme Ngo', '2580');
      expect(owner.role, StaffRole.owner);
      expect(PinHasher.hasPin(owner.pinHash), isTrue);
      expect(await staff.watchSignInAccounts().first, hasLength(1));
      await expectLater(
        staff.setupOwner('Intrus', '7391'),
        throwsA(isA<AuthorizationException>()),
      );
      expect(await actions(), [AuditAction.staffCreated]);
    });

    test('donne un PIN au propriétaire créé avant le module', () async {
      final legacy = await staff.createOwner('Mme Ngo');
      expect(PinHasher.hasPin(legacy.pinHash), isFalse);
      final owner = await staff.setupOwner('', '2580');
      expect(owner.id, legacy.id);
      expect(owner.displayName, 'Mme Ngo');
      expect(PinHasher.hasPin(owner.pinHash), isTrue);
    });

    test('refuse un PIN trop simple', () async {
      await expectLater(
        staff.setupOwner('Mme Ngo', '1111'),
        throwsA(isA<AuthorizationException>()),
      );
    });
  });

  group('gestion des comptes', () {
    late StaffMemberRow owner;
    late StaffMemberRow manager;

    setUp(() async {
      owner = await staff.setupOwner('Mme Ngo', '2580');
      manager = await staff.createMember(
        'Paul',
        StaffRole.manager,
        pin: '3691',
        actorId: owner.id,
      );
    });

    test('le gérant gère les équipes mais pas les gérants', () async {
      final cashier = await staff.createMember(
        'Awa',
        StaffRole.cashier,
        pin: '4826',
        actorId: manager.id,
      );
      expect(cashier.role, StaffRole.cashier);
      await expectLater(
        staff.createMember('Jean', StaffRole.manager, actorId: manager.id),
        throwsA(isA<AuthorizationException>()),
      );
      await expectLater(
        staff.updateMember(
          cashier.id,
          actorId: manager.id,
          role: StaffRole.manager,
        ),
        throwsA(isA<AuthorizationException>()),
      );
      await expectLater(
        staff.setPin(owner.id, '9517', actorId: manager.id),
        throwsA(isA<AuthorizationException>()),
      );
    });

    test('un caissier ne gère personne', () async {
      final cashier = await staff.createMember(
        'Awa',
        StaffRole.cashier,
        pin: '4826',
        actorId: owner.id,
      );
      await expectLater(
        staff.createMember('Léa', StaffRole.waiter, actorId: cashier.id),
        throwsA(isA<AuthorizationException>()),
      );
    });

    test('nom unique par rôle et propriétaire unique', () async {
      await expectLater(
        staff.createMember('Paul', StaffRole.manager, actorId: owner.id),
        throwsA(isA<AuthorizationException>()),
      );
      await expectLater(
        staff.createMember('Autre', StaffRole.owner, actorId: owner.id),
        throwsA(isA<AuthorizationException>()),
      );
    });

    test('renomme et change le rôle, tracé avant/après', () async {
      final updated = await staff.updateMember(
        manager.id,
        actorId: owner.id,
        displayName: 'Paul Etoga',
        role: StaffRole.cashier,
      );
      expect(updated.displayName, 'Paul Etoga');
      expect(updated.role, StaffRole.cashier);
      final entry = (await db.select(db.auditEntries).get()).last;
      expect(entry.action, AuditAction.staffUpdated);
      expect(entry.staffId, owner.id);
      expect(entry.details, contains('"before"'));
      final outbox = await db.select(db.syncOutbox).get();
      expect(outbox.where((o) => o.entityId == manager.id), hasLength(2));
    });

    test('on ne change pas son propre rôle', () async {
      await expectLater(
        staff.updateMember(
          manager.id,
          actorId: manager.id,
          role: StaffRole.cashier,
        ),
        throwsA(isA<AuthorizationException>()),
      );
    });

    test('désactive puis réactive ; propriétaire et soi exclus', () async {
      final off = await staff.setActive(
        manager.id,
        active: false,
        actorId: owner.id,
      );
      expect(off.isActive, isFalse);
      expect(await staff.watchSignInAccounts().first, hasLength(1));
      await expectLater(
        staff.verifyPin(manager.id, '3691'),
        throwsA(isA<PinRejectedException>()),
      );
      final on = await staff.setActive(
        manager.id,
        active: true,
        actorId: owner.id,
      );
      expect(on.isActive, isTrue);
      await expectLater(
        staff.setActive(owner.id, active: false, actorId: owner.id),
        throwsA(isA<AuthorizationException>()),
      );
      expect(
        await actions(),
        containsAllInOrder([
          AuditAction.staffDeactivated,
          AuditAction.staffReactivated,
        ]),
      );
    });

    test('chacun change son PIN ; le responsable réinitialise', () async {
      await staff.setPin(manager.id, '7315', actorId: manager.id);
      expect((await staff.verifyPin(manager.id, '7315')).id, manager.id);
      await staff.setPin(manager.id, '8462', actorId: owner.id);
      expect((await staff.verifyPin(manager.id, '8462')).id, manager.id);
      expect(
        (await actions()).where((a) => a == AuditAction.staffPinChanged),
        hasLength(2),
      );
    });
  });

  group('connexion par PIN', () {
    late StaffMemberRow owner;

    setUp(() async => owner = await staff.setupOwner('Mme Ngo', '2580'));

    test('connexion tracée au journal', () async {
      final row = await staff.verifyPin(owner.id, '2580', signIn: true);
      expect(row.id, owner.id);
      expect((await actions()).last, AuditAction.staffSignedIn);
    });

    test('verrouille après 5 échecs, même avec le bon PIN', () async {
      for (var i = 1; i <= 4; i++) {
        await expectLater(
          staff.verifyPin(owner.id, '0000'),
          throwsA(
            isA<PinRejectedException>().having(
              (e) => e.message,
              'message',
              contains('${5 - i} essai'),
            ),
          ),
        );
      }
      await expectLater(
        staff.verifyPin(owner.id, '0000'),
        throwsA(
          isA<PinRejectedException>().having(
            (e) => e.lockedUntil,
            'lockedUntil',
            clock.current.add(const Duration(minutes: 1)),
          ),
        ),
      );
      await expectLater(
        staff.verifyPin(owner.id, '2580'),
        throwsA(isA<PinRejectedException>()),
      );
      expect((await actions()).last, AuditAction.staffPinLocked);

      clock.current = clock.current.add(const Duration(minutes: 2));
      expect((await staff.verifyPin(owner.id, '2580')).id, owner.id);
      expect((await staff.lockoutOf(owner.id)).failures, 0);
      expect((await audit.verify()).isIntact, isTrue);
    });

    test('un nouveau PIN lève le verrouillage', () async {
      final cashier = await staff.createMember(
        'Awa',
        StaffRole.cashier,
        pin: '4826',
        actorId: owner.id,
      );
      for (var i = 0; i < 5; i++) {
        await expectLater(
          staff.verifyPin(cashier.id, '0000'),
          throwsA(isA<PinRejectedException>()),
        );
      }
      await staff.setPin(cashier.id, '5937', actorId: owner.id);
      expect((await staff.verifyPin(cashier.id, '5937')).id, cashier.id);
    });

    test('compte sans PIN : connexion impossible', () async {
      final maid = await staff.createMember('Marie', StaffRole.housekeeper);
      await expectLater(
        staff.verifyPin(maid.id, '2580'),
        throwsA(isA<PinRejectedException>()),
      );
    });
  });
}
