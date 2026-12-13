import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/providers.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/housekeeping/domain/housekeeping.dart';
import 'package:gestia/features/housekeeping/domain/housekeeping_enums.dart';
import 'package:gestia/features/housekeeping/presentation/housekeeping_providers.dart';
import 'package:gestia/features/housekeeping/presentation/housekeeping_tab.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final day = DateTime.utc(2026, 12, 13);
  final tasks = [
    HousekeepingTask(
      id: 't1',
      roomId: 'r1',
      roomNumber: '101',
      day: day,
      kind: HousekeepingTaskKind.departure,
      status: HousekeepingTaskStatus.pending,
      arrivalToday: true,
    ),
    HousekeepingTask(
      id: 't2',
      roomId: 'r2',
      roomNumber: '102',
      day: day,
      kind: HousekeepingTaskKind.stayOver,
      status: HousekeepingTaskStatus.inProgress,
      assignedStaffName: 'Marie',
    ),
  ];
  const board = [
    RoomBoardEntry(
      roomId: 'r1',
      roomNumber: '101',
      roomTypeName: 'Standard',
      status: RoomStatus.dirty,
      occupancy: RoomOccupancy.vacant,
      arrivalToday: true,
    ),
    RoomBoardEntry(
      roomId: 'r3',
      roomNumber: '103',
      roomTypeName: 'Standard',
      status: RoomStatus.ready,
      occupancy: RoomOccupancy.vacant,
    ),
    RoomBoardEntry(
      roomId: 'r4',
      roomNumber: '104',
      roomTypeName: 'Suite',
      status: RoomStatus.outOfService,
      occupancy: RoomOccupancy.vacant,
      statusReason: 'Fuite',
    ),
  ];

  Widget page() => ProviderScope(
    overrides: [
      clockProvider.overrideWithValue(
        FixedClock(DateTime.utc(2026, 12, 13, 9)),
      ),
      housekeepersProvider.overrideWith((ref) => Stream.value(const [])),
      housekeepingTasksProvider.overrideWith((ref, _) => Stream.value(tasks)),
      roomBoardProvider.overrideWith((ref) => Stream.value(board)),
    ],
    child: const MaterialApp(home: Scaffold(body: HousekeepingTab())),
  );

  testWidgets('téléphone : liste des chambres à faire', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    expect(find.text('2 chambres à faire'), findsOneWidget);
    expect(
      find.text('Arrivée aujourd’hui : à faire en premier'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('hk-start-101')), findsOneWidget);
    expect(find.byKey(const Key('hk-finish-102')), findsOneWidget);
  });

  testWidgets('tableau : états et compteurs', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chambres'));
    await tester.pumpAndSettle();
    expect(find.text('Libres : 1'), findsOneWidget);
    expect(find.text('Sales : 1'), findsOneWidget);
    expect(find.text('Hors service : 1'), findsOneWidget);
    expect(find.text('Libre'), findsOneWidget);
    await tester.tap(find.byKey(const Key('hk-room-104')));
    await tester.pumpAndSettle();
    expect(find.text('Remettre en service'), findsOneWidget);
    expect(find.textContaining('Fuite'), findsOneWidget);
  });
}
