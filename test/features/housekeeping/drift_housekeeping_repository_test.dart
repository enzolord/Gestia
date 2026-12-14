import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/sync/sync_applier.dart';
import 'package:gestia/core/sync/sync_message.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/audit/data/audit_log.dart';
import 'package:gestia/features/audit/domain/audit_action.dart';
import 'package:gestia/features/hotel/data/drift_hotel_repository.dart';
import 'package:gestia/features/hotel/domain/hotel.dart';
import 'package:gestia/features/hotel/domain/hotel_enums.dart';
import 'package:gestia/features/hotel/domain/stay_period.dart';
import 'package:gestia/features/housekeeping/data/drift_housekeeping_repository.dart';
import 'package:gestia/features/housekeeping/domain/housekeeping.dart';
import 'package:gestia/features/housekeeping/domain/housekeeping_enums.dart';
import 'package:gestia/features/staff/data/staff_directory.dart';
import 'package:gestia/features/staff/domain/staff_authorization.dart';
import 'package:gestia/features/staff/domain/staff_role.dart';

import '../../helpers/test_database.dart';

class _Clock implements Clock {
  DateTime value = DateTime.utc(2026, 12, 13, 8);

  @override
  DateTime now() => value;

  void advance([Duration by = const Duration(minutes: 10)]) =>
      value = value.add(by);
}

void main() {
  late AppDatabase db;
  late _Clock clock;
  late DriftHotelRepository hotel;
  late DriftHousekeepingRepository hk;
  late StaffDirectory staff;
  late Room r101;
  late Room r102;
  late StaffMemberRow owner;
  late StaffMemberRow marie;
  final today = DateTime.utc(2026, 12, 13);

  DriftHousekeepingRepository repo(String device) =>
      DriftHousekeepingRepository(
        db: db,
        ids: const UuidV7Generator(),
        clock: clock,
        deviceId: device,
      );

  Future<RoomBoardEntry> entry(Room room) async =>
      (await hk.watchBoard(today).first).singleWhere(
        (e) => e.roomId == room.id,
      );

  Future<List<HousekeepingTask>> tasks({String? staffId}) =>
      hk.watchTasks(today, staffId: staffId).first;

  Future<Reservation> book(Room room, {int from = 13, int to = 15}) =>
      hotel.createReservation(
        ReservationDraft(
          roomId: room.id,
          guestName: 'Awa Ngono',
          stay: StayPeriod(
            DateTime.utc(2026, 12, from),
            DateTime.utc(2026, 12, to),
          ),
        ),
      );

  /// En attendant le module « arrivée et départ » : changement de statut
  /// direct, comme le ferait la réception.
  Future<void> setReservationStatus(String id, ReservationStatus status) async {
    clock.advance();
    await (db.update(db.reservations)..where((r) => r.id.equals(id))).write(
      ReservationsCompanion(
        status: Value(status),
        updatedAt: Value(clock.now()),
      ),
    );
  }

  setUp(() async {
    db = createTestDatabase();
    clock = _Clock();
    hotel = DriftHotelRepository(
      db: db,
      ids: const UuidV7Generator(),
      clock: clock,
      deviceId: 'caisse-1',
    );
    hk = repo('caisse-1');
    staff = StaffDirectory(
      db: db,
      ids: const UuidV7Generator(),
      clock: clock,
      deviceId: 'caisse-1',
    );
    final type = await hotel.saveRoomType(
      name: 'Standard',
      nightlyRateXaf: 15000,
      capacity: 2,
    );
    r101 = await hotel.saveRoom(number: '101', roomTypeId: type.id);
    r102 = await hotel.saveRoom(number: '102', roomTypeId: type.id);
    owner = await staff.createOwner('Paul');
    marie = await staff.createMember('Marie', StaffRole.housekeeper);
  });

  tearDown(() => db.close());

  test('sans historique, une chambre vide est libre et prête', () async {
    final e = await entry(r101);
    expect(e.status, RoomStatus.ready);
    expect(e.occupancy, RoomOccupancy.vacant);
    expect(e.isAvailable, isTrue);
    expect(e.label, 'Libre');
  });

  test('un départ rend la chambre sale, même saisi ailleurs', () async {
    final res = await book(r101);
    await setReservationStatus(res.id, ReservationStatus.checkedIn);
    var e = await entry(r101);
    expect(e.occupancy, RoomOccupancy.occupied);
    expect(e.isAvailable, isFalse);

    await setReservationStatus(res.id, ReservationStatus.checkedOut);
    e = await entry(r101);
    expect(e.status, RoomStatus.dirty);
    expect(e.occupancy, RoomOccupancy.vacant);

    // Nettoyée après le départ : prête.
    clock.advance();
    await hk.setStatus(r101.id, RoomStatus.ready);
    expect((await entry(r101)).status, RoomStatus.ready);
  });

  test('préparer la journée : départ, recouche, sans doublon', () async {
    final staying = await book(r101, from: 12, to: 16);
    await setReservationStatus(staying.id, ReservationStatus.checkedIn);
    final leaving = await book(r102, from: 11, to: 13);
    await setReservationStatus(leaving.id, ReservationStatus.checkedIn);

    expect(await hk.planDay(today), 2);
    final list = await tasks();
    expect(
      {for (final t in list) t.roomNumber: t.kind},
      {
        '101': HousekeepingTaskKind.stayOver,
        '102': HousekeepingTaskKind.departure,
      },
    );
    // Relancer ne recrée rien.
    expect(await hk.planDay(today), 0);
  });

  test('commencer puis terminer : en nettoyage puis prête', () async {
    await hk.setStatus(r101.id, RoomStatus.dirty);
    final task = await hk.createTask(
      r101.id,
      day: today,
      kind: HousekeepingTaskKind.departure,
    );
    expect(task.assignedStaffId, isNull);

    clock.advance();
    await hk.startTask(task.id, staffId: marie.id);
    expect((await entry(r101)).status, RoomStatus.cleaning);
    var mine = await tasks(staffId: marie.id);
    expect(mine.single.status, HousekeepingTaskStatus.inProgress);
    expect(mine.single.assignedStaffName, 'Marie');

    clock.advance();
    await hk.finishTask(task.id, notes: 'Chargeur oublié');
    expect((await entry(r101)).status, RoomStatus.ready);
    mine = await tasks(staffId: marie.id);
    expect(mine.single.status, HousekeepingTaskStatus.done);
    expect(mine.single.notes, 'Chargeur oublié');
    expect(mine.single.finishedAt, isNotNull);
    await expectLater(
      hk.finishTask(task.id),
      throwsA(isA<HousekeepingException>()),
    );
  });

  test('annuler une tâche en cours remet la chambre sale', () async {
    final task = await hk.createTask(
      r101.id,
      day: today,
      kind: HousekeepingTaskKind.departure,
    );
    await hk.startTask(task.id);
    await hk.cancelTask(task.id);
    expect((await entry(r101)).status, RoomStatus.dirty);
  });

  test(
    'les tâches d’une autre personne ne sont pas dans « mes tâches »',
    () async {
      final paul = await staff.createMember('Jean', StaffRole.housekeeper);
      await hk.createTask(
        r101.id,
        day: today,
        kind: HousekeepingTaskKind.departure,
        assignedStaffId: paul.id,
      );
      await hk.createTask(
        r102.id,
        day: today,
        kind: HousekeepingTaskKind.stayOver,
      );
      final mine = await tasks(staffId: marie.id);
      expect(mine.map((t) => t.roomNumber), ['102']);
      await expectLater(
        hk.assignTask(mine.single.id, owner.id),
        throwsA(isA<HousekeepingException>()),
      );
    },
  );

  test('hors service : motif, responsable et journal d’audit', () async {
    await expectLater(
      hk.setOutOfService(r101.id, reason: ' ', staffId: owner.id),
      throwsA(isA<HousekeepingException>()),
    );
    await expectLater(
      hk.setOutOfService(r101.id, reason: 'Fuite', staffId: marie.id),
      throwsA(isA<AuthorizationException>()),
    );
    await hk.setOutOfService(r101.id, reason: 'Fuite', staffId: owner.id);
    final e = await entry(r101);
    expect(e.status, RoomStatus.outOfService);
    expect(e.statusReason, 'Fuite');
    expect(e.label, 'Hors service');

    // Ni changement d'état ni tâche ordinaire tant qu'elle est hors service.
    await expectLater(
      hk.setStatus(r101.id, RoomStatus.ready),
      throwsA(isA<HousekeepingException>()),
    );
    expect(await hk.planDay(today), 0);

    clock.advance();
    await hk.returnToService(r101.id, staffId: owner.id, day: today);
    expect((await entry(r101)).status, RoomStatus.dirty);
    expect((await tasks()).single.kind, HousekeepingTaskKind.deepClean);

    final audit = [
      for (final a in await (db.select(
        db.auditEntries,
      )..orderBy([(a) => OrderingTerm.asc(a.sequence)])).get())
        if (a.action != AuditAction.staffCreated) a,
    ];
    expect(audit.map((a) => a.action), [
      AuditAction.roomOutOfService,
      AuditAction.roomBackInService,
    ]);
    expect(audit.first.reason, 'Fuite');
    expect(audit.first.staffId, owner.id);
    final verification = await AuditLog(
      db: db,
      ids: const UuidV7Generator(),
      clock: clock,
      deviceId: 'caisse-1',
    ).verify();
    expect(verification.isIntact, isTrue);
  });

  test(
    'synchro : l’état et les tâches passent par le journal d’envoi',
    () async {
      final task = await hk.createTask(
        r101.id,
        day: today,
        kind: HousekeepingTaskKind.departure,
      );
      await hk.startTask(task.id, staffId: marie.id);
      final outbox = await db.select(db.syncOutbox).get();
      expect(
        outbox.map((o) => o.entityTable).toSet(),
        containsAll(['room_statuses', 'housekeeping_tasks']),
      );

      // Le téléphone de la femme de chambre termine la tâche ; la caisse
      // serveur applique la modification reçue.
      final row = await (db.select(
        db.housekeepingTasks,
      )..where((h) => h.id.equals(task.id))).getSingle();
      clock.advance();
      final done = row.copyWith(
        status: HousekeepingTaskStatus.done,
        finishedAt: Value(clock.now()),
        updatedAt: clock.now(),
      );
      await db.delete(db.syncOutbox).go();
      final result = await SyncApplier(db, clock, authority: true).apply(
        SyncChange(
          seq: 1,
          table: 'housekeeping_tasks',
          entityId: task.id,
          operation: 'upsert',
          data: done.toJson(),
        ),
        originDeviceId: 'telephone-menage',
      );
      expect(result.status, ApplyStatus.applied);
      expect((await tasks()).single.status, HousekeepingTaskStatus.done);
    },
  );
}
