import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/features/housekeeping/domain/housekeeping.dart';
import 'package:gestia/features/housekeeping/domain/housekeeping_enums.dart';

void main() {
  final t0 = DateTime.utc(2026, 12, 13, 8);
  final t1 = DateTime.utc(2026, 12, 13, 9);

  group('effectiveRoomStatus', () {
    test('sans rien : prête', () {
      expect(
        effectiveRoomStatus(
          recorded: null,
          recordedAt: null,
          lastCheckoutAt: null,
        ),
        RoomStatus.ready,
      );
    });

    test('départ après le dernier état : sale', () {
      expect(
        effectiveRoomStatus(
          recorded: RoomStatus.ready,
          recordedAt: t0,
          lastCheckoutAt: t1,
        ),
        RoomStatus.dirty,
      );
      expect(
        effectiveRoomStatus(
          recorded: null,
          recordedAt: null,
          lastCheckoutAt: t0,
        ),
        RoomStatus.dirty,
      );
    });

    test('nettoyée après le départ : état enregistré', () {
      expect(
        effectiveRoomStatus(
          recorded: RoomStatus.ready,
          recordedAt: t1,
          lastCheckoutAt: t0,
        ),
        RoomStatus.ready,
      );
    });

    test('hors service le reste malgré un départ', () {
      expect(
        effectiveRoomStatus(
          recorded: RoomStatus.outOfService,
          recordedAt: t0,
          lastCheckoutAt: t1,
        ),
        RoomStatus.outOfService,
      );
    });
  });

  test('changements manuels : jamais vers ou depuis hors service', () {
    expect(canChangeStatus(RoomStatus.dirty, RoomStatus.ready), isTrue);
    expect(canChangeStatus(RoomStatus.ready, RoomStatus.ready), isFalse);
    expect(canChangeStatus(RoomStatus.ready, RoomStatus.outOfService), isFalse);
    expect(canChangeStatus(RoomStatus.outOfService, RoomStatus.ready), isFalse);
  });

  test('ordre de travail : en cours, arrivées, départs, recouches', () {
    HousekeepingTask task(
      String room,
      HousekeepingTaskKind kind, {
      HousekeepingTaskStatus status = HousekeepingTaskStatus.pending,
      bool arrival = false,
    }) => HousekeepingTask(
      id: room,
      roomId: room,
      roomNumber: room,
      day: DateTime.utc(2026, 12, 13),
      kind: kind,
      status: status,
      arrivalToday: arrival,
    );
    final list = [
      task('10', HousekeepingTaskKind.stayOver),
      task('2', HousekeepingTaskKind.departure),
      task(
        '3',
        HousekeepingTaskKind.stayOver,
        status: HousekeepingTaskStatus.done,
      ),
      task('9', HousekeepingTaskKind.departure, arrival: true),
      task(
        '11',
        HousekeepingTaskKind.departure,
        status: HousekeepingTaskStatus.inProgress,
      ),
    ]..sort(compareTasks);
    expect(list.map((t) => t.roomNumber), ['11', '9', '2', '10', '3']);
  });

  test('une chambre vide et prête s’affiche « Libre »', () {
    const entry = RoomBoardEntry(
      roomId: 'r',
      roomNumber: '101',
      roomTypeName: 'Standard',
      status: RoomStatus.ready,
      occupancy: RoomOccupancy.vacant,
    );
    expect(entry.label, 'Libre');
    const occupied = RoomBoardEntry(
      roomId: 'r',
      roomNumber: '101',
      roomTypeName: 'Standard',
      status: RoomStatus.ready,
      occupancy: RoomOccupancy.occupied,
    );
    expect(occupied.label, 'Prête');
  });
}
