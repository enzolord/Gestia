import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:gestia/core/providers.dart';
import 'package:gestia/features/inventory/data/drift_inventory_repository.dart';
import 'package:gestia/features/inventory/domain/inventory.dart';
import 'package:gestia/features/inventory/domain/inventory_repository.dart';

final inventoryRepositoryProvider = FutureProvider<InventoryRepository>((
  ref,
) async {
  return DriftInventoryRepository(
    db: ref.watch(databaseProvider),
    ids: ref.watch(idGeneratorProvider),
    clock: ref.watch(clockProvider),
    deviceId: await ref.watch(deviceIdProvider.future),
  );
});

final stockLevelsProvider = StreamProvider<List<StockLevel>>((ref) async* {
  final repository = await ref.watch(inventoryRepositoryProvider.future);
  yield* repository.watchStock();
});

final recipesProvider = StreamProvider<List<MenuRecipe>>((ref) async* {
  final repository = await ref.watch(inventoryRepositoryProvider.future);
  yield* repository.watchRecipes();
});

final inventoryCountsProvider = StreamProvider<List<InventoryCountSummary>>((
  ref,
) async* {
  final repository = await ref.watch(inventoryRepositoryProvider.future);
  yield* repository.watchCounts();
});

/// Ingrédients à commander (rupture ou sous le seuil d'alerte).
final restockAlertCountProvider = Provider<int>(
  (ref) =>
      ref
          .watch(stockLevelsProvider)
          .value
          ?.where((s) => s.needsRestock)
          .length ??
      0,
);

final FutureProviderFamily<InventoryReport, String> inventoryReportProvider =
    FutureProvider.family<InventoryReport, String>((ref, countId) async {
      final repository = await ref.watch(inventoryRepositoryProvider.future);
      return await repository.report(countId);
    });
