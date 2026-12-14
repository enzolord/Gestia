import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/core/providers.dart';
import 'package:gestia/features/menu/data/demo_menu_seeder.dart';
import 'package:gestia/features/pos/data/drift_pos_repository.dart';
import 'package:gestia/features/pos/domain/pos_order.dart';
import 'package:gestia/features/pos/domain/pos_repository.dart';
import 'package:gestia/features/staff/presentation/staff_session.dart';

final posRepositoryProvider = FutureProvider<PosRepository>((ref) async {
  return DriftPosRepository(
    db: ref.watch(databaseProvider),
    ids: ref.watch(idGeneratorProvider),
    clock: ref.watch(clockProvider),
    deviceId: await ref.watch(deviceIdProvider.future),
    signedInStaffId: () => ref.read(currentStaffProvider)?.id,
  );
});

final demoMenuSeederProvider = FutureProvider<DemoMenuSeeder>((ref) async {
  return DemoMenuSeeder(
    db: ref.watch(databaseProvider),
    ids: ref.watch(idGeneratorProvider),
    clock: ref.watch(clockProvider),
    deviceId: await ref.watch(deviceIdProvider.future),
  );
});

final posMenuProvider = StreamProvider<PosMenu>((ref) async* {
  final repository = await ref.watch(posRepositoryProvider.future);
  yield* repository.watchMenu();
});

final activeOrdersProvider = StreamProvider<List<PosOrder>>((ref) async* {
  final repository = await ref.watch(posRepositoryProvider.future);
  yield* repository.watchActiveOrders();
});

/// Ticket affiché à droite de la caisse (`null` : aucun ticket ouvert).
final currentOrderIdProvider = NotifierProvider<CurrentOrderId, String?>(
  CurrentOrderId.new,
);

class CurrentOrderId extends Notifier<String?> {
  @override
  String? build() => null;

  // Lecture via `ref.watch(currentOrderIdProvider)`, pas de getter.
  // ignore: avoid_setters_without_getters
  set current(String? orderId) => state = orderId;
}

final currentOrderProvider = StreamProvider<PosOrder?>((ref) async* {
  final id = ref.watch(currentOrderIdProvider);
  if (id == null) {
    yield null;
    return;
  }
  final repository = await ref.watch(posRepositoryProvider.future);
  yield* repository.watchOrder(id);
});

/// Catégorie filtrée dans la grille (`null` : toutes).
final selectedSectionProvider = NotifierProvider<SelectedSection, String?>(
  SelectedSection.new,
);

class SelectedSection extends Notifier<String?> {
  @override
  String? build() => null;

  // Lecture via `ref.watch(selectedSectionProvider)`, pas de getter.
  // ignore: avoid_setters_without_getters
  set current(String? sectionId) => state = sectionId;
}
