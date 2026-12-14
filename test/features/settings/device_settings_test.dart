import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/audit/domain/audit_action.dart';
import 'package:gestia/features/menu/data/demo_menu_seeder.dart';
import 'package:gestia/features/pos/data/drift_pos_repository.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:gestia/features/settings/data/device_settings.dart';
import 'package:gestia/features/staff/data/staff_directory.dart';
import 'package:gestia/features/staff/domain/pin_hasher.dart';
import 'package:gestia/features/staff/domain/staff_authorization.dart';
import 'package:gestia/features/staff/domain/staff_role.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late DeviceSettings settings;
  late StaffDirectory staff;
  late StaffMemberRow owner;
  late StaffMemberRow cashier;
  final clock = FixedClock(DateTime.utc(2026, 12, 14, 8));
  const ids = UuidV7Generator();
  const device = 'device-1';

  setUp(() async {
    db = createTestDatabase();
    settings = DeviceSettings(db: db, ids: ids, clock: clock, deviceId: device);
    staff = StaffDirectory(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: device,
      hasher: const PinHasher(iterations: 10),
    );
    owner = await staff.setupOwner('Mme Ngo', '2580');
    cashier = await staff.createMember(
      'Awa',
      StaffRole.cashier,
      pin: '4826',
      actorId: owner.id,
    );
  });

  tearDown(() => db.close());

  test('préfixe C1 par défaut, validé et mis en majuscules', () async {
    expect(await settings.ticketPrefix(), 'C1');
    expect(DeviceSettings.validatePrefix('c2'), isNull);
    expect(DeviceSettings.validatePrefix('BAR'), isNull);
    expect(DeviceSettings.validatePrefix('2C'), isNotNull);
    expect(DeviceSettings.validatePrefix('C-1'), isNotNull);
    expect(DeviceSettings.validatePrefix('ABCDE'), isNotNull);

    expect(await settings.setTicketPrefix(' c2 ', actorId: owner.id), 'C2');
    expect(await settings.ticketPrefix(), 'C2');
    final entry = (await db.select(db.auditEntries).get()).last;
    expect(entry.action, AuditAction.deviceSettingChanged);
    expect(entry.details, contains('"before":"C1"'));
  });

  test('les nouveaux tickets prennent le nouveau préfixe', () async {
    await DemoMenuSeeder(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: device,
    ).seedIfEmpty();
    final pos = DriftPosRepository(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: device,
      signedInStaffId: () => cashier.id,
    );
    await settings.setTicketPrefix('T2', actorId: owner.id);
    final orderId = await pos.openOrder(type: OrderType.takeaway);
    final order = await (db.select(
      db.orders,
    )..where((o) => o.id.equals(orderId))).getSingle();
    expect(order.ticketNumber, 'T2-0001');
    expect(order.staffId, cashier.id);
  });

  test('réservé aux responsables', () async {
    await expectLater(
      settings.setTicketPrefix('C2', actorId: cashier.id),
      throwsA(isA<AuthorizationException>()),
    );
    await expectLater(
      settings.setAutoLockMinutes(5, actorId: cashier.id),
      throwsA(isA<AuthorizationException>()),
    );
  });

  test('refuse un préfixe déjà utilisé par un autre appareil', () async {
    final other = DriftPosRepository(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: 'device-2',
    );
    await other.openOrder(type: OrderType.takeaway);
    await expectLater(
      settings.setTicketPrefix('C1', actorId: owner.id),
      completion('C1'),
    );
    await expectLater(
      settings.setTicketPrefix('c1 ', actorId: owner.id),
      completion('C1'),
    );
    await settings.setTicketPrefix('C3', actorId: owner.id);
    await expectLater(
      settings.setTicketPrefix('C1', actorId: owner.id),
      throwsA(isA<AuthorizationException>()),
    );
  });

  test(
    'verrouillage automatique : jamais par défaut, délais proposés',
    () async {
      expect(await settings.autoLockMinutes(), 0);
      await settings.setAutoLockMinutes(5, actorId: owner.id);
      expect(await settings.autoLockMinutes(), 5);
      await expectLater(
        settings.setAutoLockMinutes(7, actorId: owner.id),
        throwsA(isA<AuthorizationException>()),
      );
    },
  );
}
