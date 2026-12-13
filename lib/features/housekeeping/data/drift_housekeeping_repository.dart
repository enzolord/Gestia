import 'package:drift/drift.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/database/outbox_recorder.dart';
import 'package:gestia/core/database/tables/system_tables.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/audit/data/audit_log.dart';
import 'package:gestia/features/audit/domain/audit_action.dart';
import 'package:gestia/features/hotel/domain/hotel_enums.dart';
import 'package:gestia/features/hotel/domain/stay_period.dart';
import 'package:gestia/features/housekeeping/domain/housekeeping.dart';
import 'package:gestia/features/housekeeping/domain/housekeeping_enums.dart';
import 'package:gestia/features/staff/data/staff_directory.dart';
import 'package:gestia/features/staff/domain/staff_authorization.dart';

class DriftHousekeepingRepository implements HousekeepingRepository {
  DriftHousekeepingRepository({
    required this._db,
    required this._ids,
    required this._clock,
    required this._deviceId,
  });

  final AppDatabase _db;
  final IdGenerator _ids;
  final Clock _clock;
  final String _deviceId;

  OutboxRecorder get _outbox => OutboxRecorder(_db, _clock);

  late final AuditLog _audit = AuditLog(
    db: _db,
    ids: _ids,
    clock: _clock,
    deviceId: _deviceId,
  );

  late final StaffDirectory _staff = StaffDirectory(
    db: _db,
    ids: _ids,
    clock: _clock,
    deviceId: _deviceId,
  );

  // --- Tableau des chambres --------------------------------------------------

  @override
  Stream<List<RoomBoardEntry>> watchBoard(DateTime day) =>
      _board(day).watch().map((rows) => rows.map(_entry).toList());

  Selectable<QueryRow> _board(DateTime day, {String? roomId}) {
    final d = Variable.withDateTime(StayPeriod.day(day));
    const checkedOut = "'checkedOut'";
    const checkedIn = "'checkedIn'";
    const confirmed = "'confirmed'";
    const open = "('pending', 'inProgress')";
    String reservations(String condition) =>
        'SELECT 1 FROM reservations r WHERE r.room_id = rm.id '
        'AND r.deleted_at IS NULL AND $condition';
    return _db.customSelect(
      'SELECT rm.id, rm.number, rm.floor, t.name AS type_name, '
      's.status AS recorded_status, s.updated_at AS recorded_at, '
      's.reason AS recorded_reason, '
      '(SELECT MAX(r.updated_at) FROM reservations r WHERE r.room_id = rm.id '
      ' AND r.deleted_at IS NULL AND r.status = $checkedOut) AS last_checkout, '
      'EXISTS(${reservations('r.status = $checkedIn')}) AS occupied, '
      'EXISTS(${reservations('r.status = $confirmed AND r.arrival_date = ?1')}) '
      ' AS arrival_today, '
      'EXISTS(${reservations('r.status = $checkedIn AND r.departure_date = ?1')}) '
      ' AS departure_today, '
      '(SELECT h.id FROM housekeeping_tasks h WHERE h.room_id = rm.id '
      ' AND h.deleted_at IS NULL AND h.day = ?1 AND h.status IN $open '
      ' ORDER BY h.created_at LIMIT 1) AS open_task, '
      '(SELECT COUNT(*) FROM housekeeping_tasks h WHERE h.room_id = rm.id '
      " AND h.deleted_at IS NULL AND h.day = ?1 AND h.status <> 'cancelled') "
      ' AS tasks_today '
      'FROM rooms rm JOIN room_types t ON t.id = rm.room_type_id '
      'LEFT JOIN room_statuses s ON s.room_id = rm.id AND s.deleted_at IS NULL '
      'WHERE rm.deleted_at IS NULL${roomId == null ? '' : ' AND rm.id = ?2'}',
      variables: [d, if (roomId != null) Variable.withString(roomId)],
      readsFrom: {
        _db.rooms,
        _db.roomTypes,
        _db.roomStatuses,
        _db.reservations,
        _db.housekeepingTasks,
      },
    );
  }

  RoomBoardEntry _entry(QueryRow q) {
    final recorded = q.readNullable<String>('recorded_status');
    final status = effectiveRoomStatus(
      recorded: recorded == null ? null : RoomStatus.values.byName(recorded),
      recordedAt: q.readNullable<DateTime>('recorded_at'),
      lastCheckoutAt: q.readNullable<DateTime>('last_checkout'),
    );
    return RoomBoardEntry(
      roomId: q.read<String>('id'),
      roomNumber: q.read<String>('number'),
      roomTypeName: q.read<String>('type_name'),
      floor: q.readNullable<String>('floor'),
      status: status,
      occupancy: q.read<bool>('occupied')
          ? RoomOccupancy.occupied
          : RoomOccupancy.vacant,
      arrivalToday: q.read<bool>('arrival_today'),
      departureToday: q.read<bool>('departure_today'),
      statusReason: status == RoomStatus.outOfService
          ? q.readNullable<String>('recorded_reason')
          : null,
      openTaskId: q.readNullable<String>('open_task'),
    );
  }

  Future<RoomBoardEntry> _roomEntry(String roomId) async {
    final row = await _board(_clock.now(), roomId: roomId).getSingleOrNull();
    if (row == null) {
      throw const HousekeepingException('Chambre introuvable.');
    }
    return _entry(row);
  }

  // --- État des chambres -----------------------------------------------------

  @override
  Future<void> setStatus(String roomId, RoomStatus status) =>
      _db.transaction(() async {
        final room = await _roomEntry(roomId);
        if (room.status == RoomStatus.outOfService) {
          throw HousekeepingException(
            'La chambre ${room.roomNumber} est hors service : '
            'remettez-la d’abord en service.',
          );
        }
        if (status == RoomStatus.outOfService) {
          throw const HousekeepingException(
            'Mise hors service : indiquez un motif et un responsable.',
          );
        }
        if (!canChangeStatus(room.status, status)) return;
        await _writeStatus(roomId, status);
      });

  @override
  Future<void> setOutOfService(
    String roomId, {
    required String reason,
    required String staffId,
  }) async {
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      throw const HousekeepingException(
        'Indiquez pourquoi la chambre est hors service.',
      );
    }
    await _db.transaction(() async {
      final staff = await _staff.require(
        staffId,
        StaffPermissions.roomOutOfService,
        action: 'Mettre une chambre hors service',
      );
      final room = await _roomEntry(roomId);
      if (room.status == RoomStatus.outOfService) {
        throw HousekeepingException(
          'La chambre ${room.roomNumber} est déjà hors service.',
        );
      }
      await _writeStatus(
        roomId,
        RoomStatus.outOfService,
        reason: cleanReason,
        staffId: staff.id,
      );
      await _audit.record(
        AuditAction.roomOutOfService,
        entityTable: _db.rooms.actualTableName,
        entityId: roomId,
        staffId: staff.id,
        reason: cleanReason,
        details: {
          'room': room.roomNumber,
          'previousStatus': room.status.name,
          'occupied': room.occupancy == RoomOccupancy.occupied,
        },
      );
    });
  }

  @override
  Future<void> returnToService(
    String roomId, {
    required String staffId,
    required DateTime day,
  }) => _db.transaction(() async {
    final staff = await _staff.require(
      staffId,
      StaffPermissions.roomOutOfService,
      action: 'Remettre une chambre en service',
    );
    final room = await _roomEntry(roomId);
    if (room.status != RoomStatus.outOfService) {
      throw HousekeepingException(
        'La chambre ${room.roomNumber} n’est pas hors service.',
      );
    }
    final since = await _statusRow(roomId);
    await _writeStatus(roomId, RoomStatus.dirty, staffId: staff.id);
    await _insertTask(roomId, day: day, kind: HousekeepingTaskKind.deepClean);
    await _audit.record(
      AuditAction.roomBackInService,
      entityTable: _db.rooms.actualTableName,
      entityId: roomId,
      staffId: staff.id,
      reason: since?.reason,
      details: {
        'room': room.roomNumber,
        if (since != null)
          'outOfServiceSince': since.updatedAt.toIso8601String(),
      },
    );
  });

  Future<RoomStatusRow?> _statusRow(String roomId) => (_db.select(
    _db.roomStatuses,
  )..where((s) => s.roomId.equals(roomId))).getSingleOrNull();

  Future<void> _writeStatus(
    String roomId,
    RoomStatus status, {
    String? reason,
    String? staffId,
  }) async {
    final now = _clock.now();
    final existing = await _statusRow(roomId);
    final RoomStatusRow row;
    if (existing == null) {
      // Identifiant = celui de la chambre : deux appareils hors ligne
      // écrivent la même ligne, la plus récente gagne.
      row = await _db
          .into(_db.roomStatuses)
          .insertReturning(
            RoomStatusesCompanion.insert(
              id: roomId,
              roomId: roomId,
              status: status,
              reason: Value(reason),
              changedByStaffId: Value(staffId),
              createdAt: now,
              updatedAt: now,
              originDeviceId: _deviceId,
            ),
          );
    } else {
      row = existing.copyWith(
        status: status,
        reason: Value(reason),
        changedByStaffId: Value(staffId),
        updatedAt: now,
        deletedAt: const Value(null),
      );
      await _db.update(_db.roomStatuses).replace(row);
    }
    await _record(_db.roomStatuses, row.id, row.toJson());
  }

  // --- Tâches ---------------------------------------------------------------

  @override
  Future<int> planDay(DateTime day) => _db.transaction(() async {
    final rooms = await _board(day)
        .get()
        .then((rows) => [for (final q in rows) (_entry(q), q)]);
    var created = 0;
    for (final (room, q) in rooms) {
      if (room.status == RoomStatus.outOfService) continue;
      if (q.read<int>('tasks_today') > 0) continue;
      final HousekeepingTaskKind kind;
      if (room.status == RoomStatus.dirty || room.departureToday) {
        kind = HousekeepingTaskKind.departure;
      } else if (room.occupancy == RoomOccupancy.occupied) {
        kind = HousekeepingTaskKind.stayOver;
      } else {
        continue;
      }
      await _insertTask(room.roomId, day: day, kind: kind);
      created++;
    }
    return created;
  });

  @override
  Future<HousekeepingTask> createTask(
    String roomId, {
    required DateTime day,
    required HousekeepingTaskKind kind,
    String? assignedStaffId,
    String? notes,
  }) => _db.transaction(() async {
    final room = await _roomEntry(roomId);
    if (room.status == RoomStatus.outOfService &&
        kind != HousekeepingTaskKind.deepClean) {
      throw HousekeepingException(
        'La chambre ${room.roomNumber} est hors service.',
      );
    }
    if (assignedStaffId != null) await _requireHousekeeper(assignedStaffId);
    final row = await _insertTask(
      roomId,
      day: day,
      kind: kind,
      assignedStaffId: assignedStaffId,
      notes: _blankToNull(notes),
    );
    return (await _task(row.id))!;
  });

  @override
  Future<void> assignTask(String taskId, String? staffId) =>
      _db.transaction(() async {
        final row = await _openTaskRow(taskId);
        if (staffId != null) await _requireHousekeeper(staffId);
        await _updateTask(row.copyWith(assignedStaffId: Value(staffId)));
      });

  @override
  Future<void> startTask(String taskId, {String? staffId}) =>
      _db.transaction(() async {
        final row = await _openTaskRow(taskId);
        if (row.status != HousekeepingTaskStatus.pending) {
          throw const HousekeepingException('Cette tâche est déjà en cours.');
        }
        final room = await _roomEntry(row.roomId);
        if (room.status == RoomStatus.outOfService &&
            row.kind != HousekeepingTaskKind.deepClean) {
          throw HousekeepingException(
            'La chambre ${room.roomNumber} est hors service.',
          );
        }
        if (staffId != null) await _requireHousekeeper(staffId);
        await _updateTask(
          row.copyWith(
            status: HousekeepingTaskStatus.inProgress,
            startedAt: Value(_clock.now()),
            assignedStaffId: Value(row.assignedStaffId ?? staffId),
          ),
        );
        if (room.status != RoomStatus.outOfService) {
          await _writeStatus(row.roomId, RoomStatus.cleaning, staffId: staffId);
        }
      });

  @override
  Future<void> finishTask(String taskId, {String? notes}) =>
      _db.transaction(() async {
        final row = await _openTaskRow(taskId);
        final now = _clock.now();
        final remark = _blankToNull(notes);
        await _updateTask(
          row.copyWith(
            status: HousekeepingTaskStatus.done,
            startedAt: Value(row.startedAt ?? now),
            finishedAt: Value(now),
            notes: Value(
              [row.notes, remark].whereType<String>().join('\n').ifEmpty,
            ),
          ),
        );
        final room = await _roomEntry(row.roomId);
        if (room.status != RoomStatus.outOfService) {
          await _writeStatus(
            row.roomId,
            RoomStatus.ready,
            staffId: row.assignedStaffId,
          );
        }
      });

  @override
  Future<void> cancelTask(String taskId) => _db.transaction(() async {
    final row = await _openTaskRow(taskId);
    await _updateTask(row.copyWith(status: HousekeepingTaskStatus.cancelled));
    final room = await _roomEntry(row.roomId);
    if (room.status == RoomStatus.cleaning) {
      await _writeStatus(row.roomId, RoomStatus.dirty);
    }
  });

  @override
  Stream<List<HousekeepingTask>> watchTasks(DateTime day, {String? staffId}) {
    final d = Variable.withDateTime(StayPeriod.day(day));
    return _db
        .customSelect(
          'SELECT h.*, rm.number AS room_number, rm.floor AS room_floor, '
          's.display_name AS staff_name, '
          'EXISTS(SELECT 1 FROM reservations r WHERE r.room_id = h.room_id '
          ' AND r.deleted_at IS NULL '
          " AND r.status = '${ReservationStatus.confirmed.name}' "
          ' AND r.arrival_date = ?1) AS arrival_today '
          'FROM housekeeping_tasks h JOIN rooms rm ON rm.id = h.room_id '
          'LEFT JOIN staff_members s ON s.id = h.assigned_staff_id '
          'WHERE h.deleted_at IS NULL AND h.day = ?1'
          '${staffId == null ? '' : ' AND (h.assigned_staff_id = ?2 OR h.assigned_staff_id IS NULL)'}',
          variables: [d, if (staffId != null) Variable.withString(staffId)],
          readsFrom: {
            _db.housekeepingTasks,
            _db.rooms,
            _db.staffMembers,
            _db.reservations,
          },
        )
        .watch()
        .map((rows) => rows.map(_fromRow).toList()..sort(compareTasks));
  }

  HousekeepingTask _fromRow(QueryRow q) {
    final h = _db.housekeepingTasks.map(q.data);
    return HousekeepingTask(
      id: h.id,
      roomId: h.roomId,
      roomNumber: q.read<String>('room_number'),
      floor: q.readNullable<String>('room_floor'),
      day: h.day,
      kind: h.kind,
      status: h.status,
      assignedStaffId: h.assignedStaffId,
      assignedStaffName: q.readNullable<String>('staff_name'),
      notes: h.notes,
      startedAt: h.startedAt,
      finishedAt: h.finishedAt,
      arrivalToday: q.read<bool>('arrival_today'),
    );
  }

  Future<HousekeepingTask?> _task(String id) async {
    final row = await (_db.select(
      _db.housekeepingTasks,
    )..where((h) => h.id.equals(id))).getSingleOrNull();
    if (row == null) return null;
    final tasks = await watchTasks(row.day).first;
    return tasks.where((t) => t.id == id).firstOrNull;
  }

  Future<HousekeepingTaskRow> _insertTask(
    String roomId, {
    required DateTime day,
    required HousekeepingTaskKind kind,
    String? assignedStaffId,
    String? notes,
  }) async {
    final now = _clock.now();
    final row = await _db
        .into(_db.housekeepingTasks)
        .insertReturning(
          HousekeepingTasksCompanion.insert(
            id: _ids.newId(),
            roomId: roomId,
            day: StayPeriod.day(day),
            kind: kind,
            status: HousekeepingTaskStatus.pending,
            assignedStaffId: Value(assignedStaffId),
            notes: Value(notes),
            createdAt: now,
            updatedAt: now,
            originDeviceId: _deviceId,
          ),
        );
    await _record(_db.housekeepingTasks, row.id, row.toJson());
    return row;
  }

  Future<void> _updateTask(HousekeepingTaskRow row) async {
    final updated = row.copyWith(updatedAt: _clock.now());
    await _db.update(_db.housekeepingTasks).replace(updated);
    await _record(_db.housekeepingTasks, updated.id, updated.toJson());
  }

  Future<HousekeepingTaskRow> _openTaskRow(String id) async {
    final row = await (_db.select(
      _db.housekeepingTasks,
    )..where((h) => h.id.equals(id) & h.deletedAt.isNull())).getSingleOrNull();
    if (row == null) throw const HousekeepingException('Tâche introuvable.');
    if (!row.status.isOpen) {
      throw HousekeepingException(
        'Tâche déjà ${row.status.label.toLowerCase()}.',
      );
    }
    return row;
  }

  Future<void> _requireHousekeeper(String staffId) async {
    try {
      await _staff.require(
        staffId,
        StaffPermissions.housekeeping,
        action: 'Tâche de ménage',
      );
    } on AuthorizationException catch (e) {
      throw HousekeepingException(e.message);
    }
  }

  Future<void> _record(
    TableInfo<Table, Object?> table,
    String id,
    Map<String, Object?> payload,
  ) => _outbox.record(
    table: table.actualTableName,
    entityId: id,
    operation: SyncOperation.upsert,
    payload: payload,
  );

  static String? _blankToNull(String? s) {
    final t = s?.trim();
    return t == null || t.isEmpty ? null : t;
  }
}

extension on String {
  String? get ifEmpty => isEmpty ? null : this;
}
